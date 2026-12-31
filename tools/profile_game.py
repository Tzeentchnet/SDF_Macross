#!/usr/bin/env python3
"""Profile a fixed first-mission route in an isolated copy of the built port."""

from __future__ import annotations

import argparse
import json
import math
import os
import re
import shutil
import statistics
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
BUDGET = 1001 / 60
# Presented frames, inclusive. Avoid transitions. VU start counts cover 300 each.
SCENES = {
    "briefing": (3001, 3900),
    "carrier": (4201, 4800),
    "launch": (4801, 5400),
    "flight": (6001, 6600),
}
VBLANKS = 6602  # two vblanks with the display off
PRESS = ",".join(f"{'Start' if n < 1600 else 'Circle'}@{n}" for n in range(150, VBLANKS, 60))
HOST = "work EE+rest RB VU0 VU1 VIF GIF IPU MIX IOP PRESENT EVENTS DISC CARD GST GPU pace".split()
DEVICE = "gpu slots max dropped fence read screen gst ts".split()


def parse_row(line: str) -> tuple[int, dict[str, float]]:
    # GPU is a host section. Lowercase gpu is elapsed time on the Vulkan queue.
    fields = line.replace("wait fence", "fence").split()
    names, values = fields[3::2], fields[4::2]
    if names not in (HOST, HOST + DEVICE) or len(names) != len(values):
        raise ValueError(f"Malformed profile at {line[:40]}")
    row = dict(zip(names, map(float, values)))
    if not all(map(math.isfinite, row.values())) or row.get("dropped", 0):
        raise ValueError(f"Invalid timing or dropped timestamps at frame {fields[2]}")
    return int(fields[2]), row


def summarize(rows: list[dict[str, float]]) -> dict:
    work = sorted(r["work"] for r in rows)
    result = {
        "frames": len(rows),
        "work_median": statistics.median(work),
        "work_p95": work[math.ceil(0.95 * len(work)) - 1],
        "work_max": work[-1],
        "over_budget": sum(w > BUDGET for w in work),
        "mean_ms": {key: round(statistics.mean(r[key] for r in rows), 3) for key in HOST},
    }
    if "gpu" in rows[0]:
        slots = sum(r["slots"] for r in rows)
        if slots < len(rows):
            raise ValueError("Incomplete GPU measurements")
        result["slots"] = int(slots)
        for key in ("gpu", "fence", "read", "screen"):
            result["mean_ms"][key] = round(statistics.mean(r[key] for r in rows), 3)
    return result


def report(log: str) -> dict:
    rows, starts, ticks, records = {}, {}, {}, []
    device = scale = None
    timed = None
    for line in log.splitlines():
        if line.startswith("vulkan: "):
            device = line.removeprefix("vulkan: ")
        elif match := re.fullmatch(r"gs: GPU renderer, scale (\d+)", line):
            if scale is not None:
                raise ValueError("More than one renderer")
            scale = int(match[1])
        elif line.startswith("stats: self "):
            frame, row = parse_row(line)
            if timed is None:
                timed = "gpu" in row
            if frame in rows or ("gpu" in row) != timed:
                raise ValueError(f"Duplicate or inconsistent profile at frame {frame}")
            rows[frame] = row
        elif match := re.fullmatch(r"vu1 starts to f(\d+): (\d+) compiled, (\d+) interpreted", line):
            frame, compiled, interpreted = map(int, match.groups())
            if frame in starts:
                raise ValueError(f"Duplicate VU1 counts at frame {frame}")
            starts[frame] = (compiled, interpreted)
        elif match := re.fullmatch(r"vu1 program (\d+) ticks (\d+)", line):
            ticks[match[1]] = int(match[2])
        elif line.startswith("compat: "):
            records.append(json.loads(line[8:]))
    if not device or not scale or len(records) != 1 or "headless skip of shown-buffer draws on" in log:
        raise ValueError("Expected one completed full-draw Vulkan run")
    record = records[0]
    if (record.get("result") != "frames" or record.get("frames") != VBLANKS
            or record.get("shown") != VBLANKS - 2 or record.get("fallback") is not False
            or record.get("system") != "ps2" or not record.get("build")
            or record.get("fatal") != "" or record.get("unimplemented") != []):
        raise ValueError("Unexpected route length, fallback or compatibility failure")
    if rows.keys() != set(range(3, VBLANKS - 1)):
        raise ValueError("Missing frame data. Rebuild with the frame profile patch.")
    scenes = {}
    for name, (first, last) in SCENES.items():
        # The compat readback at vblank 300k happens after stats at frame
        # 300k-2. Drop its host interval and two more to refill the 3-slot ring.
        frames = range(first, last + 1)
        scene = summarize([rows[i] for i in frames if i % 300 not in (299, 0, 1)])
        scene["raw_over_budget"] = sum(rows[i]["work"] > BUDGET for i in frames)
        windows = range(first + 299, last + 1, 300)
        if not all(i in starts for i in windows):
            raise ValueError(f"Missing VU1 counts in {name}")
        scene["vu1_compiled"], scene["vu1_interpreted"] = (
            sum(starts[i][j] for i in windows) for j in (0, 1)
        )
        scenes[name] = scene
    if not (scenes["flight"]["vu1_compiled"] or scenes["flight"]["vu1_interpreted"]):
        raise ValueError("No VU1 activity in flight. Check the route.")
    result = {"device": device, "scale": scale, "build": record["build"], "scenes": scenes}
    if any(ticks.values()):
        total = sum(ticks.values())
        result["vu1_dispatch_percent"] = {
            key: round(100 * n / total, 2)
            for key, n in sorted(ticks.items(), key=lambda item: -item[1])
        }
    passes = [s for s in log.splitlines() if s.startswith("gpu_ts frames ")]
    if passes:
        if any(" dropped 0 " not in line for line in passes):
            raise ValueError("Incomplete Vulkan pass trace")
        result["pass_trace"] = passes
    return result


def capture(scale: int, timestamps: int | None, exe: Path) -> Path:
    # local_read resolves local.tsv above the executable. Keep the player's
    # settings, memory cards, learned code and mods out of the replay.
    settings = (ROOT / "local.tsv").read_text(encoding="utf-8-sig")
    image = next((line[6:] for line in settings.splitlines() if line.startswith("image\t")), "")
    if not Path(image).is_file():
        raise ValueError("Disc image in local.tsv not found")
    base = ROOT / ".build" / "profiles"
    base.mkdir(parents=True, exist_ok=True)
    env = {k: v for k, v in os.environ.items() if not k.upper().startswith("MACROSS_")}
    env.update(MACROSS_HEADLESS="1", MACROSS_COMPAT="1", MACROSS_FRAMES=str(VBLANKS),
               MACROSS_SCALE=str(scale), MACROSS_UPSCALER="linear", MACROSS_STATS="4",
               MACROSS_VU1_STATS="1", MACROSS_GST_STATS="1", MACROSS_PRESS=PRESS)
    if timestamps is not None:
        env["MACROSS_GPU_TS"] = str(timestamps)
    with tempfile.TemporaryDirectory(dir=base) as tmp:
        root = Path(tmp)
        port = root / "port"
        port.mkdir()
        (root / "data").mkdir()
        (root / "local.tsv").write_text(f"image\t{image}\ndata\t{root / 'data'}\n", encoding="utf-8")
        binary = port / "macross-recomp.exe"
        shutil.copyfile(exe, binary)
        shutil.copyfile(ROOT / "port" / "SDL2.dll", port / "SDL2.dll")
        with tempfile.NamedTemporaryFile(dir=base, prefix=f"{scale}x-", suffix=".log", delete=False) as out:
            print(f"Writing {out.name}", file=sys.stderr, flush=True)
            subprocess.run([str(binary), "--play"], env=env, cwd=port, timeout=600,
                           stdout=out, stderr=subprocess.STDOUT, check=True)
            return Path(out.name)


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--read", type=Path, help="Summarize an existing log without running the game")
    parser.add_argument("--scale", type=int, choices=(1, 2, 3), default=1)
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--no-timestamps", action="store_true", help="Control run without GPU queries")
    mode.add_argument("--passes", type=int, help="Trace three submissions starting at this GS frame")
    parser.add_argument("--exe", type=Path, default=ROOT / "port" / "macross-recomp.exe")
    args = parser.parse_args()
    if args.passes is not None and not 1 <= args.passes <= VBLANKS - 6:
        parser.error("Pass trace must fit within the route")
    try:
        timestamps = None if args.no_timestamps else (args.passes or -2)
        path = args.read or capture(args.scale, timestamps, args.exe)
        data = report(path.read_text(encoding="utf-8", errors="replace"))
        if not args.read and data["scale"] != args.scale:
            raise ValueError("Unexpected renderer scale")
        if not args.read and args.passes and "pass_trace" not in data:
            raise ValueError("No Vulkan pass trace recorded")
    except (OSError, ValueError, subprocess.SubprocessError) as error:
        parser.exit(1, f"Profile failed: {error}\n")
    print(json.dumps(data, indent=2))
    if "pass_trace" not in data and "gpu" not in data["scenes"]["flight"]["mean_ms"]:
        print("Host timings only. No Vulkan timestamps recorded.", file=sys.stderr)


if __name__ == "__main__":
    main()
