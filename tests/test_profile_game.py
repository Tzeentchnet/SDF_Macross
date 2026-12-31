"""Synthetic checks for the per-frame Vulkan profile reader."""

import json
import os
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

from tools.profile_game import HOST, VBLANKS, capture, parse_row, report, summarize


def row(n, gpu=True):
    host = " ".join(f"{key} {2 if key == 'GPU' else 1}" for key in HOST)
    device = (" gpu 6.5 slots 1 max 6.5 dropped 0 wait fence 1.9 read 0 screen 0 gst 1 ts 9"
              if gpu else "")
    return f"stats: self {n} {host}{device}"


class ProfileTests(unittest.TestCase):
    def test_capture_isolates_player_files_and_overrides(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            image = root / "game.iso"
            image.touch()
            (root / "local.tsv").write_text(f"image\t{image}\ndata\tplayer\n", encoding="utf-8")
            (root / "port").mkdir()
            for name in ("SDL2.dll", "game.exe"):
                (root / "port" / name).touch()

            def check_child(command, *, cwd, env, **kwargs):
                self.assertEqual(Path(command[0]).parent, cwd)
                self.assertNotEqual(cwd, root / "port")
                data = cwd.parent / "data"
                self.assertTrue(data.is_dir())
                self.assertIn(f"data\t{data}\n", (cwd.parent / "local.tsv").read_text(encoding="utf-8"))
                self.assertNotIn("MACROSS_SW", env)
                self.assertEqual(env["MACROSS_STATS"], "4")
                self.assertEqual(env["MACROSS_GPU_TS"], "-2")
                self.assertEqual(env["MACROSS_SCALE"], "2")
                self.assertEqual(env["VK_DRIVER_FILES"], "test")

            with patch("tools.profile_game.ROOT", root), patch.dict(
                os.environ, MACROSS_SW="1", VK_DRIVER_FILES="test"
            ), patch("tools.profile_game.subprocess.run", side_effect=check_child) as run:
                self.assertTrue(capture(2, -2, root / "port" / "game.exe").is_file())
                run.assert_called_once()
            self.assertFalse((root / "player").exists())

    def test_wait_and_device_are_distinct(self):
        _, values = parse_row(row(3))
        means = summarize([values])["mean_ms"]
        self.assertEqual(means["GPU"], 2)
        self.assertEqual(means["gpu"], 6.5)
        self.assertEqual(means["fence"], 1.9)
        self.assertEqual(means["work"], 1)

    def test_control_and_budget(self):
        _, values = parse_row(row(3, gpu=False))
        result = summarize([dict(values, work=t) for t in [16.68] * 19 + [16.69]])
        self.assertNotIn("gpu", result["mean_ms"])
        self.assertEqual(result["work_p95"], 16.68)
        self.assertEqual(result["over_budget"], 1)

    def test_reject_incomplete_timing(self):
        for line in (row(3)[:-4], row(3).replace("dropped 0", "dropped 1"),
                     row(3).replace("work 1", "work nan")):
            with self.assertRaises(ValueError):
                parse_row(line)

    def test_scene_windows_and_compat(self):
        record = dict(system="ps2", result="frames", frames=VBLANKS, shown=6600,
                      fatal="", fallback=False, unimplemented=[], build="test")
        lines = ["vulkan: test GPU", "gs: GPU renderer, scale 1", "stats: f 3 work 999"]
        for i in range(3, 6601):
            line = row(i)
            if i == 6299:
                line = line.replace("work 1", "work 42")
            lines.append(line)
            if i % 300 == 0:
                lines.append(f"vu1 starts to f{i}: 10 compiled, 2 interpreted")
        lines.extend(["vu1 program 1 ticks 40", "vu1 program 2 ticks 60"])
        log = "\n".join(lines) + "\ncompat: " + json.dumps(record)
        result = report(log)
        self.assertEqual(result["vu1_dispatch_percent"]["1"], 40)
        flight = result["scenes"]["flight"]
        self.assertEqual(flight["frames"], 594)
        self.assertEqual(flight["raw_over_budget"], 1)
        self.assertEqual(flight["over_budget"], 0)
        self.assertEqual(flight["vu1_interpreted"], 4)
        for invalid in (log.replace("false", "true"), log.replace(row(6100), ""), log + "\n" + row(3)):
            with self.assertRaises(ValueError):
                report(invalid)
