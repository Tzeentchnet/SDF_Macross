#!/usr/bin/env python3
"""Export and render language-specific Macross indexed textures.

Inputs and outputs contain publisher-derived art and must stay in ignored local
storage. The tool handles the game's pre-swizzled indexed TIM2 layouts and the
verified 512x128 SBTTL title layout. A user-supplied local CRICMP executable
performs decompression and recompression; it is never downloaded.

A UI pack (languages/<tag>/ui.bin, from pack-ui) is the exception: it holds only
the drawn words, no publisher art, so releases include it. setup.ps1 runs
install-ui, which paints the packs over the pictures of the player's own disc.
That command needs neither Pillow, nor a font, nor the CRICMP executable.
"""

from __future__ import annotations

import argparse
import csv
import functools
import hashlib
import json
import os
import struct
import subprocess
import tempfile
import zlib
from pathlib import Path
from typing import Callable

import cricmp
import disc_image
import loc_csv
import mrg


LOCALES = ("en", "es-MX", "pt-BR", "pt-PT", "zh-Hans", "fr", "de", "hu", "uk")
WIDTH = 512
HEIGHT = 128
# The game draws rows 0-60 as the title and rows 61-107 as the stage label.
TITLE_HEIGHT = 60
# The original titles sit in a soft blue glow that fades out within nine pixels.
TITLE_GLOW_COLOR = (0, 127, 252)
TITLE_GLOW_BLUR = 4
TITLE_GLOW_GAIN = 1.15
TITLE_GLOW_LIMIT = 0.45
TITLE_GLOW_MARGIN = 9
IMAGE_SIZE = WIDTH * HEIGHT // 2
PALETTE_COLORS = 16
PSMT4 = 4
PSMT8 = 5
UI_PACK_MAGIC = b"MCUIPK1\0"
# What decides how a region's text is drawn, besides the text, font and box size.
UI_DRAWING_FIELDS = ("max_size", "min_size", "padding", "wrap", "max_lines", "align", "valign", "title")
# In the mod's folder: the files that install-ui made there.
UI_RECORD = "ui-files.json"

PSMT8_BLOCKS = (
    0, 1, 4, 5, 16, 17, 20, 21,
    2, 3, 6, 7, 18, 19, 22, 23,
    8, 9, 12, 13, 24, 25, 28, 29,
    10, 11, 14, 15, 26, 27, 30, 31,
)
PSMT8_COLUMN_WORDS = (
    (
        0, 1, 4, 5, 8, 9, 12, 13, 0, 1, 4, 5, 8, 9, 12, 13,
        2, 3, 6, 7, 10, 11, 14, 15, 2, 3, 6, 7, 10, 11, 14, 15,
        8, 9, 12, 13, 0, 1, 4, 5, 8, 9, 12, 13, 0, 1, 4, 5,
        10, 11, 14, 15, 2, 3, 6, 7, 10, 11, 14, 15, 2, 3, 6, 7,
    ),
    (
        8, 9, 12, 13, 0, 1, 4, 5, 8, 9, 12, 13, 0, 1, 4, 5,
        10, 11, 14, 15, 2, 3, 6, 7, 10, 11, 14, 15, 2, 3, 6, 7,
        0, 1, 4, 5, 8, 9, 12, 13, 0, 1, 4, 5, 8, 9, 12, 13,
        2, 3, 6, 7, 10, 11, 14, 15, 2, 3, 6, 7, 10, 11, 14, 15,
    ),
)
PSMT8_COLUMN_BYTES = (
    (0,) * 8 + (2,) * 8 + (0,) * 8 + (2,) * 8
    + (1,) * 8 + (3,) * 8 + (1,) * 8 + (3,) * 8
)


def bit(value: int, index: int) -> int:
    return (value >> index) & 1


def block32(x: int, y: int) -> int:
    return (
        bit(x, 0)
        | bit(y, 0) << 1
        | bit(x, 1) << 2
        | bit(y, 1) << 3
        | bit(x, 2) << 4
    )


def column32(x: int, y: int) -> int:
    return (
        bit(x, 0)
        | bit(y, 0) << 1
        | bit(x, 1) << 2
        | bit(x, 2) << 3
        | bit(y, 1) << 4
        | bit(y, 2) << 5
    )


def block16(x: int, y: int) -> int:
    return (
        bit(y, 0)
        | bit(x, 0) << 1
        | bit(y, 1) << 2
        | bit(x, 1) << 3
        | bit(y, 2) << 4
    )


def column4(x: int, y: int) -> int:
    return (
        bit(y, 1)
        | bit(x, 3) << 1
        | bit(x, 4) << 2
        | bit(x, 0) << 3
        | bit(y, 0) << 4
        | bit(x, 1) << 5
        | (bit(x, 2) ^ bit(y, 1) ^ bit(y, 2)) << 6
        | bit(y, 2) << 7
        | bit(y, 3) << 8
    )


def psmct32_word_address(x: int, y: int, buffer_width: int) -> int:
    block = ((y >> 5) * buffer_width + (x >> 6)) * 32 + block32(x >> 3, y >> 3)
    return (block << 6) + column32(x, y)


def psmt4_nibble_address(x: int, y: int, buffer_width: int) -> int:
    block = (
        (y >> 7) * (buffer_width >> 1) + (x >> 7)
    ) * 32 + block16(x >> 5, y >> 4)
    return (block << 9) + column4(x, y)


def psmt8_byte_address(x: int, y: int, buffer_width: int) -> int:
    page = ((y >> 6) * (buffer_width >> 1) + (x >> 7)) * 8192
    block_index = ((y >> 4) & 3) * 8 + ((x >> 4) & 7)
    block = PSMT8_BLOCKS[block_index] * 256
    column = (y >> 2) & 3
    within = (y & 3) * 16 + (x & 15)
    word = PSMT8_COLUMN_WORDS[column & 1][within] * 4
    return page + block + column * 64 + word + PSMT8_COLUMN_BYTES[within]


def indexed_image_size(width: int, height: int, image_type: int) -> int:
    if image_type == PSMT4:
        return width * height // 2
    if image_type == PSMT8:
        return width * height
    raise ValueError(f"unsupported indexed TIM2 image type {image_type}")


def indexed_upload_dimensions(width: int, height: int, image_type: int) -> tuple[int, int]:
    if image_type == PSMT4:
        return width // 2, height // 4
    if image_type == PSMT8:
        return width // 2, height // 2
    raise ValueError(f"unsupported indexed TIM2 image type {image_type}")


@functools.lru_cache(maxsize=None)
def indexed_pixel_addresses(width: int, height: int, image_type: int) -> tuple[int, ...]:
    """Return where the payload holds each pixel: its byte, or its nibble for PSMT4.

    The game uploads the payload as a PSMCT32 image, then reads it as an indexed one.
    """
    upload_width, upload_height = indexed_upload_dimensions(width, height, image_type)
    if upload_width % 64:
        raise ValueError("indexed TIM2 upload width must be a multiple of 64 pixels")
    words = [0] * (upload_width * upload_height)
    for y in range(upload_height):
        for x in range(upload_width):
            words[psmct32_word_address(x, y, upload_width // 64)] = y * upload_width + x
    address, per_word = (
        (psmt4_nibble_address, 8) if image_type == PSMT4 else (psmt8_byte_address, 4)
    )
    output = []
    for y in range(height):
        for x in range(width):
            word, rest = divmod(address(x, y, width // 64), per_word)
            output.append(words[word] * per_word + rest)
    return tuple(output)


def decode_indexed_payload(
    payload: bytes,
    width: int,
    height: int,
    image_type: int,
    low_nibble_first: bool = True,
) -> bytes:
    expected = indexed_image_size(width, height, image_type)
    if len(payload) != expected:
        raise ValueError(f"indexed image payload must be {expected} bytes")
    addresses = indexed_pixel_addresses(width, height, image_type)
    if image_type == PSMT8:
        return bytes(payload[address] for address in addresses)
    flip = 0 if low_nibble_first else 1
    return bytes(
        payload[address >> 1] >> ((address & 1 ^ flip) * 4) & 0x0F for address in addresses
    )


def encode_indexed_payload(
    indices: bytes,
    width: int,
    height: int,
    image_type: int,
    low_nibble_first: bool = True,
) -> bytes:
    colors = 16 if image_type == PSMT4 else 256 if image_type == PSMT8 else 0
    if len(indices) != width * height or not colors or max(indices) >= colors:
        raise ValueError(
            f"indexed pixels must be {width}x{height} values in the range 0..{colors - 1}"
        )
    output = bytearray(indexed_image_size(width, height, image_type))
    addresses = indexed_pixel_addresses(width, height, image_type)
    if image_type == PSMT8:
        for address, value in zip(addresses, indices):
            output[address] = value
    else:
        flip = 0 if low_nibble_first else 1
        for address, value in zip(addresses, indices):
            output[address >> 1] |= value << ((address & 1 ^ flip) * 4)
    return bytes(output)


def parse_indexed_tim2(data: bytes, source: object = "<TIM2>") -> dict:
    if len(data) < 0x40 or data[:4] != b"TIM2":
        raise ValueError(f"{source}: not a TIM2 texture")
    if struct.unpack_from("<H", data, 6)[0] != 1:
        raise ValueError(f"{source}: expected exactly one TIM2 picture")
    alignment = data[5]
    if alignment not in (0, 1):
        raise ValueError(f"{source}: unsupported TIM2 alignment mode {alignment}")
    picture = 0x80 if alignment == 1 else 0x10
    if len(data) < picture + 0x30:
        raise ValueError(f"{source}: truncated TIM2 picture header")
    total, clut_size, image_size, header_size, colors = struct.unpack_from("<IIIHH", data, picture)
    mipmaps = data[picture + 0x11]
    image_type = data[picture + 0x13]
    width, height = struct.unpack_from("<HH", data, picture + 0x14)
    expected_colors = 16 if image_type == PSMT4 else 256 if image_type == PSMT8 else 0
    image_offset = picture + header_size
    palette_offset = image_offset + image_size
    logical_end = picture + total
    if (
        not expected_colors
        or not width
        or not height
        or width % 128
        or height % (128 if image_type == PSMT4 else 64)
        or image_size != indexed_image_size(width, height, image_type)
        or colors != expected_colors
        or mipmaps != 1
        or header_size < 0x30
        or clut_size < expected_colors * 4
        or total != header_size + image_size + clut_size
        or logical_end > len(data)
    ):
        raise ValueError(f"{source}: unsupported indexed TIM2 layout")
    return {
        "picture_offset": picture,
        "image_offset": image_offset,
        "image_size": image_size,
        "palette_offset": palette_offset,
        "palette_colors": colors,
        "image_type": image_type,
        "width": width,
        "height": height,
        "logical_end": logical_end,
    }


def indexed_palette(data: bytes, layout: dict) -> list[tuple[int, int, int, int]]:
    offset = layout["palette_offset"]
    colors = []
    for index in range(layout["palette_colors"]):
        stored = (
            (index & 0xE7) | ((index & 0x08) << 1) | ((index & 0x10) >> 1)
            if layout["palette_colors"] == 256 else index
        )
        red, green, blue, alpha = data[offset + stored * 4:offset + stored * 4 + 4]
        colors.append((red, green, blue, min(255, alpha * 2)))
    return colors


def replace_indexed_image(
    data: bytes,
    indices: bytes,
    low_nibble_first: bool = True,
) -> bytes:
    layout = parse_indexed_tim2(data)
    payload = encode_indexed_payload(
        indices,
        layout["width"],
        layout["height"],
        layout["image_type"],
        low_nibble_first,
    )
    output = bytearray(data)
    start = layout["image_offset"]
    output[start:start + layout["image_size"]] = payload
    return bytes(output)


def parse_title_tim2(data: bytes, source: object = "<TIM2>") -> dict:
    try:
        layout = parse_indexed_tim2(data, source)
    except ValueError as exc:
        raise ValueError(f"{source}: unsupported stage-title TIM2 layout") from exc
    if (
        layout["width"] != WIDTH
        or layout["height"] != HEIGHT
        or layout["image_size"] != IMAGE_SIZE
        or layout["palette_colors"] != PALETTE_COLORS
        or layout["image_type"] != PSMT4
    ):
        raise ValueError(f"{source}: unsupported stage-title TIM2 layout")
    return layout


def decode_indices(payload: bytes, low_nibble_first: bool = True) -> bytes:
    return decode_indexed_payload(payload, WIDTH, HEIGHT, PSMT4, low_nibble_first)


def encode_indices(indices: bytes, low_nibble_first: bool = True) -> bytes:
    return encode_indexed_payload(indices, WIDTH, HEIGHT, PSMT4, low_nibble_first)


def title_palette(data: bytes, layout: dict) -> list[tuple[int, int, int, int]]:
    return indexed_palette(data, layout)


def require_pillow():
    try:
        from PIL import Image, ImageDraw, ImageFont
    except ImportError as exc:
        raise SystemExit("stage-title processing requires Pillow installed locally") from exc
    return Image, ImageDraw, ImageFont


def reference_image(data: bytes, low_nibble_first: bool = True):
    Image, _, _ = require_pillow()
    layout = parse_title_tim2(data)
    payload = data[layout["image_offset"]:layout["image_offset"] + layout["image_size"]]
    indices = decode_indices(payload, low_nibble_first)
    palette = title_palette(data, layout)
    rgba = bytearray()
    for index in indices:
        rgba.extend(palette[index])
    return Image.frombytes("RGBA", (WIDTH, HEIGHT), bytes(rgba))


def fit_title_font(
    text: str,
    font_path: Path,
    face_index: int,
    maximum: int,
    minimum: int,
    stroke: int,
    variation: str | None = None,
    available_width: int = WIDTH - 32,
    available_height: int = TITLE_HEIGHT - 2 * TITLE_GLOW_MARGIN,
):
    Image, ImageDraw, ImageFont = require_pillow()
    probe = Image.new("L", (WIDTH, HEIGHT), 0)
    draw = ImageDraw.Draw(probe)
    for size in range(maximum, minimum - 1, -1):
        font = ImageFont.truetype(str(font_path), size, index=face_index)
        loc_csv.select_font_variation(font, variation)
        spacing = max(2, size // 8)
        bounds = draw.multiline_textbbox(
            (0, 0), text, font=font, spacing=spacing, align="center", stroke_width=stroke
        )
        width, height = bounds[2] - bounds[0], bounds[3] - bounds[1]
        if width <= available_width and height <= available_height:
            return font, spacing, bounds
    raise ValueError(f"title does not fit at the minimum font size {minimum}")


@functools.lru_cache(maxsize=None)
def title_glow_lut(palette: tuple[tuple[int, int, int, int], ...]) -> bytes:
    """Return the palette entry closest to each value of a title mask."""
    entries = [[channel * alpha / 255 for channel in color] + [alpha] for *color, alpha in palette]
    output = []
    for value in range(256):
        text = (value >> 4) / 15
        glow = (1 - text) * TITLE_GLOW_LIMIT * (value & 15) / 15
        target = [255 * text + channel * glow for channel in TITLE_GLOW_COLOR]
        target.append(255 * (text + glow))
        output.append(min(
            range(len(entries)),
            key=lambda index: sum((have - want) ** 2 for have, want in zip(entries[index], target)),
        ))
    return bytes(output)


def draw_title_mask(
    text: str,
    font_path: Path,
    face_index: int = 0,
    maximum: int = 52,
    minimum: int = 14,
    stroke: int = 0,
    variation: str | None = None,
) -> bytes:
    """Draw white text over its own blue glow, as wide as a card and TITLE_HEIGHT high.

    Each pixel has how far the letters cover it in its high four bits, and how
    strongly it glows in its low ones.
    """
    Image, ImageDraw, _ = require_pillow()
    from PIL import ImageFilter

    text = text.replace("\\n", "\n")
    image = Image.new("L", (WIDTH, TITLE_HEIGHT), 0)
    draw = ImageDraw.Draw(image)
    font, spacing, bounds = fit_title_font(
        text, font_path, face_index, maximum, minimum, stroke, variation
    )
    width, height = bounds[2] - bounds[0], bounds[3] - bounds[1]
    # Pillow loses the top row of the glyphs at a negative half-pixel offset.
    x = (WIDTH - width) // 2 - bounds[0]
    y = (TITLE_HEIGHT - height) // 2 - bounds[1]
    draw.multiline_text(
        (x, y), text, font=font, fill=255, spacing=spacing,
        align="center", stroke_width=stroke, stroke_fill=255,
    )
    spread = image.filter(ImageFilter.GaussianBlur(TITLE_GLOW_BLUR))
    covered = [round(value / 17) << 4 for value in range(256)]
    glow = [
        min(15, round(15 * TITLE_GLOW_GAIN * value / (255 * TITLE_GLOW_LIMIT)))
        for value in range(256)
    ]
    return bytes(
        covered[letter] | (glow[around] if covered[letter] < 0xF0 else 0)
        for letter, around in zip(image.tobytes(), spread.tobytes())
    )


def render_title_indices(
    source: bytes,
    palette: list[tuple[int, int, int, int]],
    mask: bytes,
) -> bytes:
    """Redraw the title cell of the source indices; the stage label below it stays."""
    return mask.translate(title_glow_lut(tuple(palette))) + source[len(mask):]


def replace_title_image(data: bytes, indices: bytes, low_nibble_first: bool = True) -> bytes:
    parse_title_tim2(data)
    return replace_indexed_image(data, indices, low_nibble_first)


def run_cricmp(executable: Path, mode: str, source: Path, destination: Path) -> None:
    if not executable.is_file():
        raise SystemExit(f"{executable}: CRICMP executable does not exist")
    result = subprocess.run(
        [str(executable), mode, str(source), str(destination)],
        capture_output=True, text=True, check=False,
    )
    if result.returncode != 0:
        detail = (result.stderr or result.stdout).strip()
        raise SystemExit(
            f"CRICMP {mode} failed for {source} with exit {result.returncode}"
            + (f": {detail}" if detail else "")
        )
    if not destination.is_file():
        raise SystemExit(f"CRICMP {mode} did not create {destination}")
    if mode == "enc":
        with tempfile.TemporaryDirectory(prefix="macross-cricmp-verify-") as temporary_name:
            decoded = Path(temporary_name) / "decoded.bin"
            verify = subprocess.run(
                [str(executable), "dec", str(destination), str(decoded)],
                capture_output=True, text=True, check=False,
            )
            try:
                matches = (
                    verify.returncode == 0
                    and decoded.is_file()
                    and source.read_bytes() == decoded.read_bytes()
                )
            except OSError as exc:
                destination.unlink(missing_ok=True)
                raise SystemExit(f"cannot verify CRICMP output {destination}: {exc}") from exc
            if not matches:
                detail = (verify.stderr or verify.stdout).strip()
                destination.unlink(missing_ok=True)
                raise SystemExit(
                    f"CRICMP encoder did not round-trip {source}"
                    + (f": {detail}" if detail else "")
                )


def replace_file(destination: Path, data: bytes) -> None:
    """Write a file whole or not at all."""
    staging = destination.with_suffix(destination.suffix + ".tmp")
    try:
        destination.parent.mkdir(parents=True, exist_ok=True)
        staging.write_bytes(data)
        os.replace(staging, destination)
    except OSError as exc:
        staging.unlink(missing_ok=True)
        raise SystemExit(f"{destination}: {exc}") from exc


def stage_files(path: Path) -> list[Path]:
    try:
        files = sorted(
            entry for entry in path.iterdir()
            if entry.is_file() and entry.name.upper().startswith("SBTTL_")
            and entry.suffix.upper() == ".CMP"
        )
    except OSError as exc:
        raise SystemExit(f"{path}: {exc}") from exc
    if not files:
        raise SystemExit(f"{path}: no SBTTL_*.CMP files")
    return files


def write_title_table(path: Path, names: list[str], force: bool) -> None:
    if path.exists() and not force:
        return
    try:
        with path.open("w", encoding="utf-8-sig", newline="") as handle:
            writer = csv.DictWriter(handle, fieldnames=["file", "ja", *LOCALES], delimiter="\t")
            writer.writeheader()
            for name in names:
                writer.writerow({"file": name})
    except (OSError, UnicodeError, csv.Error) as exc:
        raise SystemExit(f"{path}: {exc}") from exc


def cmd_extract(args: argparse.Namespace) -> int:
    files = stage_files(args.input)
    tim2_dir = args.out / "tim2"
    reference_dir = args.out / "reference"
    try:
        tim2_dir.mkdir(parents=True, exist_ok=True)
        reference_dir.mkdir(parents=True, exist_ok=True)
    except OSError as exc:
        raise SystemExit(f"{args.out}: {exc}") from exc
    for source in files:
        tim2 = tim2_dir / (source.name + ".tim2")
        run_cricmp(args.cricmp, "dec", source, tim2)
        try:
            data = tim2.read_bytes()
            parse_title_tim2(data, source)
            image = reference_image(data, not args.high_nibble_first)
            image.save(reference_dir / (source.name + ".png"))
        except (OSError, ValueError) as exc:
            raise SystemExit(str(exc)) from exc
    write_title_table(args.out / "titles.tsv", [path.name for path in files], args.force_titles)
    print(f"{len(files)} title textures and references -> {args.out}")
    return 0


def read_title_table(path: Path) -> tuple[list[str], list[dict[str, str]]]:
    try:
        with path.open(encoding="utf-8-sig", newline="") as handle:
            reader = csv.DictReader(handle, delimiter="\t")
            columns = list(reader.fieldnames or [])
            if "file" not in columns:
                raise SystemExit(f"{path}: title table requires a 'file' column")
            rows = list(reader)
    except (OSError, UnicodeError, csv.Error) as exc:
        raise SystemExit(f"{path}: {exc}") from exc
    seen = set()
    for line, row in enumerate(rows, 2):
        name = row.get("file", "").strip()
        if not name or Path(name).name != name or not name.upper().startswith("SBTTL_") or not name.upper().endswith(".CMP"):
            raise SystemExit(f"{path}:{line}: invalid stage-title file {name!r}")
        if name.casefold() in seen:
            raise SystemExit(f"{path}:{line}: duplicate stage-title file {name!r}")
        seen.add(name.casefold())
        row["file"] = name
    return columns, rows


def assignment(values: list[str], option: str) -> dict[str, str]:
    result = {}
    for value in values:
        key, separator, item = value.partition("=")
        if not separator or key not in (*LOCALES, "all") or not item:
            raise SystemExit(f"{option}: expected LOCALE=VALUE or all=VALUE, got {value!r}")
        if key in result:
            raise SystemExit(f"{option}: duplicate assignment for {key}")
        result[key] = item
    return result


def source_tim2(root: Path, name: str) -> Path:
    candidates = (
        root / "tim2" / (name + ".tim2"),
        root / (name + ".tim2"),
        root / (name + ".bin"),
    )
    for candidate in candidates:
        if candidate.is_file():
            return candidate
    raise SystemExit(f"{root}: no decompressed TIM2 source for {name}")


def read_ui_table(path: Path) -> tuple[list[str], dict[str, dict[str, str]]]:
    try:
        with path.open(encoding="utf-8-sig", newline="") as handle:
            reader = csv.DictReader(handle, delimiter="\t")
            columns = list(reader.fieldnames or [])
            if "id" not in columns:
                raise SystemExit(f"{path}: UI table requires an 'id' column")
            rows = list(reader)
    except (OSError, UnicodeError, csv.Error) as exc:
        raise SystemExit(f"{path}: {exc}") from exc
    by_id = {}
    for line, row in enumerate(rows, 2):
        identifier = row.get("id", "").strip()
        if not identifier or identifier in by_id:
            raise SystemExit(f"{path}:{line}: empty or duplicate UI id {identifier!r}")
        row["id"] = identifier
        by_id[identifier] = row
    return columns, by_id


def apply_ui_overrides(
    translations: dict[str, dict[str, str]],
    paths: list[Path],
) -> None:
    for path in paths:
        _, overrides = read_ui_table(path)
        for identifier, override in overrides.items():
            target = translations.get(identifier)
            if target is None:
                raise SystemExit(f"{path}: unknown UI id {identifier!r}")
            for locale in LOCALES:
                if override.get(locale):
                    target[locale] = override[locale]


def read_ui_manifest(path: Path, titles: bool = False) -> list[dict]:
    """Return the pictures with text regions, and with titles also the stage title cards."""
    try:
        document = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, UnicodeError, json.JSONDecodeError) as exc:
        raise SystemExit(f"{path}: {exc}") from exc
    if not isinstance(document, dict) or document.get("version") != 1:
        raise SystemExit(f"{path}: expected UI manifest version 1")
    assets = document.get("assets")
    if not isinstance(assets, list) or not assets:
        raise SystemExit(f"{path}: UI manifest requires a nonempty assets array")
    for asset_index, asset in enumerate(assets):
        container = asset.get("container", "JPN.CVM") if isinstance(asset, dict) else None
        if (
            not isinstance(asset, dict)
            or not isinstance(asset.get("source"), str)
            or not isinstance(asset.get("output"), str)
            or not isinstance(container, str)
            or not isinstance(asset.get("disc_sha256", ""), str)
            or asset.get("compression", "none") not in ("none", "cricmp")
            or not isinstance(asset.get("regions"), list)
            or not asset["regions"]
        ):
            raise SystemExit(f"{path}: invalid asset {asset_index}")
        if (
            Path(asset["source"]).name != asset["source"]
            or Path(asset["output"]).name != asset["output"]
            or container and Path(container).name != container
        ):
            raise SystemExit(
                f"{path}: asset {asset_index} source, output and container must be names"
            )
        for region_index, region in enumerate(asset["regions"]):
            valid_path = (
                isinstance(region, dict)
                and isinstance(region.get("path"), list)
                and region["path"]
                and all(isinstance(value, int) and value >= 0 for value in region["path"])
            )
            valid_box = (
                isinstance(region.get("box"), list)
                and len(region["box"]) == 4
                and all(isinstance(value, int) for value in region["box"])
                and region["box"][2] > 0
                and region["box"][3] > 0
            )
            clear = region.get("clear")
            valid_clear = (
                isinstance(clear, int)
                and 0 <= clear <= 255
                and "id" not in region
                and "background" not in region
                and "foreground" not in region
            )
            valid_text = (
                clear is None
                and isinstance(region.get("id"), str)
                and isinstance(region.get("background"), int)
                and isinstance(region.get("foreground"), int)
            )
            if (
                not valid_path
                or not valid_box
                or not (valid_clear or valid_text)
            ):
                raise SystemExit(
                    f"{path}: invalid region {region_index} in asset {asset_index}"
                )
    if not titles:
        return assets
    cards = document.get("titles", [])
    if not isinstance(cards, list):
        raise SystemExit(f"{path}: titles must be an array")
    for index, card in enumerate(cards):
        if (
            not isinstance(card, dict)
            or not all(isinstance(card.get(key), str) for key in ("output", "id", "disc_sha256"))
            or Path(card["output"]).name != card["output"]
        ):
            raise SystemExit(f"{path}: invalid title card {index}")
    return assets + [
        {
            "output": card["output"],
            "disc_sha256": card["disc_sha256"],
            "compression": "cricmp",
            "regions": [{
                "path": [], "id": card["id"], "box": [0, 0, WIDTH, TITLE_HEIGHT], "title": True,
            }],
        }
        for card in cards
    ]


def text_width(draw, text: str, font) -> int:
    bounds = draw.textbbox((0, 0), text, font=font)
    return bounds[2] - bounds[0]


def split_long_token(draw, token: str, font, available_width: int) -> list[str]:
    pieces = []
    current = ""
    for ch in token:
        candidate = current + ch
        if current and text_width(draw, candidate, font) > available_width:
            pieces.append(current)
            current = ch
        else:
            current = candidate
    if current:
        pieces.append(current)
    return pieces


def wrap_region_text(draw, text: str, font, available_width: int) -> str:
    output = []
    for paragraph in text.replace("\\n", "\n").split("\n"):
        if not paragraph:
            output.append("")
            continue
        words = paragraph.split()
        if len(words) <= 1:
            tokens = list(paragraph) if text_width(draw, paragraph, font) > available_width else [paragraph]
            separator = ""
        else:
            tokens = []
            for word in words:
                if text_width(draw, word, font) > available_width:
                    tokens.extend(split_long_token(draw, word, font, available_width))
                else:
                    tokens.append(word)
            separator = " "
        current = ""
        for token in tokens:
            candidate = token if not current else current + separator + token
            if current and text_width(draw, candidate, font) > available_width:
                output.append(current)
                current = token
            else:
                current = candidate
        if current:
            output.append(current)
    return "\n".join(output)


def fit_region_text(
    text: str,
    font_path: Path,
    face_index: int,
    variation: str | None,
    width: int,
    height: int,
    maximum: int,
    minimum: int,
    padding: int,
    wrap: bool,
    max_lines: int,
):
    Image, ImageDraw, ImageFont = require_pillow()
    probe = Image.new("L", (width, height), 0)
    draw = ImageDraw.Draw(probe)
    available_width = width - padding * 2
    available_height = height - padding * 2
    if available_width < 1 or available_height < 1:
        raise ValueError("text region padding leaves no drawable area")
    for size in range(maximum, minimum - 1, -1):
        font = ImageFont.truetype(str(font_path), size, index=face_index)
        loc_csv.select_font_variation(font, variation)
        rendered = (
            wrap_region_text(draw, text, font, available_width)
            if wrap else text.replace("\\n", "\n")
        )
        lines = rendered.count("\n") + 1
        if max_lines and lines > max_lines:
            continue
        spacing = max(0, size // 10)
        bounds = draw.multiline_textbbox(
            (0, 0), rendered, font=font, spacing=spacing, align="left"
        )
        rendered_width = bounds[2] - bounds[0]
        rendered_height = bounds[3] - bounds[1]
        if rendered_width <= available_width and rendered_height <= available_height:
            return font, rendered, spacing, bounds
    raise ValueError(
        f"text does not fit {width}x{height} at the minimum font size {minimum}: {text!r}"
    )


@functools.lru_cache(maxsize=None)
def palette_blend_lut(
    palette: tuple[tuple[int, int, int, int], ...],
    background: int,
    foreground: int,
) -> bytes:
    """Return the palette index for each coverage of the background by the letters."""
    if not (0 <= background < len(palette) and 0 <= foreground < len(palette)):
        raise ValueError("text region palette index is outside the TIM2 palette")
    start, end = palette[background], palette[foreground]
    # The background keeps its own index: another one may have the same color.
    output = [background]
    for coverage in range(1, 256):
        target = tuple(
            (start[channel] * (255 - coverage) + end[channel] * coverage + 127) // 255
            for channel in range(4)
        )
        output.append(min(
            range(len(palette)),
            key=lambda index: sum(
                (palette[index][channel] - target[channel]) ** 2
                for channel in range(4)
            ),
        ))
    return bytes(output)


def clear_ui_region(
    indices: bytearray,
    width: int,
    height: int,
    region: dict,
) -> None:
    x, y, region_width, region_height = region["box"]
    if x < 0 or y < 0 or x + region_width > width or y + region_height > height:
        raise ValueError(f"clear box is outside the {width}x{height} texture")
    value = region["clear"]
    for row in range(y, y + region_height):
        start = row * width + x
        indices[start:start + region_width] = bytes((value,)) * region_width


def draw_region_mask(
    region: dict,
    text: str,
    font_path: Path,
    face_index: int,
    variation: str | None,
) -> bytes:
    """Draw a region's text: how far the letters cover each pixel of its box, 0 to 255."""
    if region.get("title"):
        return draw_title_mask(text, font_path, face_index, variation=variation)
    _, _, region_width, region_height = region["box"]
    maximum = region.get("max_size", max(8, region_height - 4))
    minimum = region.get("min_size", min(8, maximum))
    padding = region.get("padding", 1)
    max_lines = region.get("max_lines", 1)
    font, rendered, spacing, bounds = fit_region_text(
        text,
        font_path,
        face_index,
        variation,
        region_width,
        region_height,
        maximum,
        minimum,
        padding,
        bool(region.get("wrap")),
        max_lines,
    )
    Image, ImageDraw, _ = require_pillow()
    mask = Image.new("L", (region_width, region_height), 0)
    draw = ImageDraw.Draw(mask)
    rendered_width = bounds[2] - bounds[0]
    rendered_height = bounds[3] - bounds[1]
    align = region.get("align", "center")
    text_x = padding - bounds[0] if align == "left" else (region_width - rendered_width) / 2 - bounds[0]
    text_y = (
        padding - bounds[1]
        if region.get("valign") == "top"
        # Pillow loses the top row of the glyphs at a negative half-pixel offset.
        else (region_height - rendered_height) // 2 - bounds[1]
    )
    draw.multiline_text(
        (text_x, text_y),
        rendered,
        font=font,
        fill=255,
        spacing=spacing,
        align="left" if align == "left" else "center",
    )
    return mask.tobytes()


def paint_ui_region(
    indices: bytearray,
    width: int,
    height: int,
    palette: list[tuple[int, int, int, int]],
    region: dict,
    mask: bytes,
) -> None:
    """Replace a region of the texture with the letters of its mask."""
    x, y, region_width, region_height = region["box"]
    if x < 0 or y < 0 or x + region_width > width or y + region_height > height:
        raise ValueError(f"{region['id']}: text box is outside the {width}x{height} texture")
    if len(mask) != region_width * region_height:
        raise ValueError(f"{region['id']}: the drawn text does not have the size of its box")
    if region.get("title"):
        lut = title_glow_lut(tuple(palette))
    else:
        lut = palette_blend_lut(tuple(palette), region["background"], region["foreground"])
    painted = mask.translate(lut)
    for row in range(region_height):
        start = (y + row) * width + x
        indices[start:start + region_width] = painted[row * region_width:(row + 1) * region_width]


def render_ui_region(
    indices: bytearray,
    width: int,
    height: int,
    palette: list[tuple[int, int, int, int]],
    region: dict,
    text: str,
    font_path: Path,
    face_index: int,
    variation: str | None,
) -> None:
    mask = draw_region_mask(region, text, font_path, face_index, variation)
    paint_ui_region(indices, width, height, palette, region, mask)


def localize_ui_container(
    container: bytes,
    regions: list[dict],
    mask_of: Callable[[dict], bytes],
    preview: Callable[[tuple[int, ...], bytes], None] | None = None,
) -> bytes:
    """Repaint regions of a texture, or of those in an MRG archive; its size stays the same."""
    grouped = {}
    for region in regions:
        grouped.setdefault(tuple(region["path"]), []).append(region)
    for path, group in grouped.items():
        try:
            leaf = mrg.member_at(container, path)
            layout = parse_indexed_tim2(leaf)
            width, height = layout["width"], layout["height"]
            payload = leaf[layout["image_offset"]:layout["image_offset"] + layout["image_size"]]
            indices = bytearray(
                decode_indexed_payload(payload, width, height, layout["image_type"])
            )
            palette = indexed_palette(leaf, layout)
            for region in group:
                if "clear" in region:
                    clear_ui_region(indices, width, height, region)
                else:
                    paint_ui_region(indices, width, height, palette, region, mask_of(region))
            leaf = replace_indexed_image(leaf, bytes(indices))
            container = mrg.replace_member(container, path, leaf)
            if preview:
                preview(path, leaf)
        except ValueError as exc:
            raise ValueError(f"{path}: {exc}") from exc
    return container


def ui_destination(mod: Path, locale: str, asset: dict) -> Path:
    return mod / "languages" / locale / "files" / asset.get("container", "JPN.CVM") / asset["output"]


def ui_drawing(region: dict) -> dict:
    drawing = {"id": region["id"], "size": region["box"][2:]}
    drawing.update((field, region[field]) for field in UI_DRAWING_FIELDS if field in region)
    return drawing


def ui_drawings(assets: list[dict]) -> list[dict]:
    """List each different drawing the layout needs, once, in the layout's order."""
    drawings = []
    for asset in assets:
        for region in asset["regions"]:
            if "clear" not in region and ui_drawing(region) not in drawings:
                drawings.append(ui_drawing(region))
    return drawings


def build_ui_pack(drawn: list[tuple[dict, str, bytes]]) -> bytes:
    """Pack drawings, each with its text and its mask."""
    listing = json.dumps(
        [{**drawing, "text": text} for drawing, text, _ in drawn],
        ensure_ascii=False, separators=(",", ":"),
    ).encode("utf-8")
    body = struct.pack("<I", len(listing)) + listing + b"".join(mask for _, _, mask in drawn)
    return UI_PACK_MAGIC + zlib.compress(body, 9)


def read_ui_pack(path: Path) -> list[tuple[dict, str, bytes]]:
    try:
        packed = path.read_bytes()
        if not packed.startswith(UI_PACK_MAGIC):
            raise ValueError("not a UI pack")
        body = zlib.decompress(packed[len(UI_PACK_MAGIC):])
        offset = 4 + struct.unpack_from("<I", body)[0]
        drawn = []
        for drawing in json.loads(body[4:offset].decode("utf-8")):
            text = drawing.pop("text")
            width, height = drawing["size"]
            drawn.append((drawing, text, body[offset:offset + width * height]))
            offset += width * height
        if offset != len(body):
            raise ValueError("the drawings do not fill the UI pack")
    except (OSError, ValueError, KeyError, TypeError, AttributeError, struct.error, zlib.error) as exc:
        raise SystemExit(f"{path}: {exc}") from exc
    return drawn


def indexed_reference_image(data: bytes):
    Image, _, _ = require_pillow()
    layout = parse_indexed_tim2(data)
    payload = data[layout["image_offset"]:layout["image_offset"] + layout["image_size"]]
    indices = decode_indexed_payload(
        payload,
        layout["width"],
        layout["height"],
        layout["image_type"],
    )
    palette = indexed_palette(data, layout)
    rgba = bytes(channel for index in indices for channel in palette[index])
    return Image.frombytes("RGBA", (layout["width"], layout["height"]), rgba)


def ui_texts(args: argparse.Namespace, assets: list[dict]) -> tuple[list[str], dict]:
    """Return the locales to draw and the table, which has every text they need."""
    columns, translations = read_ui_table(args.translations)
    apply_ui_overrides(translations, args.override_table)
    locales = args.locales or [locale for locale in LOCALES if locale in columns]
    if not locales:
        raise SystemExit(f"{args.translations}: no requested locale columns")
    for locale in locales:
        if locale not in columns:
            raise SystemExit(f"{args.translations}: no locale column {locale!r}")
    for drawing in ui_drawings(assets):
        identifier = drawing["id"]
        if identifier not in translations:
            raise SystemExit(f"{args.translations}: no row for UI id {identifier!r}")
        for locale in locales:
            if not (translations[identifier].get(locale) or "").strip():
                raise SystemExit(f"{args.translations}: {identifier}: no {locale} UI translation")
    return locales, translations


def ui_fonts(args: argparse.Namespace, locales: list[str]) -> dict[str, tuple[Path, int, str | None]]:
    """Return the font file, face index and variation of each locale."""
    fonts = assignment(args.font, "--font")
    faces = {
        key: nonnegative_int(value)
        for key, value in assignment(args.face_index, "--face-index").items()
    }
    variations = assignment(args.variation, "--variation")
    for locale in locales:
        if locale not in fonts and "all" not in fonts:
            raise SystemExit(f"--font: no font assigned for {locale}")
    return {
        locale: (
            Path(fonts.get(locale, fonts.get("all", ""))),
            faces.get(locale, faces.get("all", 0)),
            variations.get(locale, variations.get("all")),
        )
        for locale in locales
    }


def cmd_render_ui(args: argparse.Namespace) -> int:
    assets = read_ui_manifest(args.manifest)
    locales, translations = ui_texts(args, assets)
    fonts = ui_fonts(args, locales)
    for asset in assets:
        source = args.source / asset["source"]
        if not source.is_file():
            raise SystemExit(f"{source}: UI source file does not exist")

    rendered = 0
    with tempfile.TemporaryDirectory(prefix="macross-ui-") as temporary_name:
        temporary = Path(temporary_name)
        for locale in locales:
            for asset_index, asset in enumerate(assets):
                def mask_of(region: dict) -> bytes:
                    text = translations[region["id"]][locale].strip()
                    return draw_region_mask(region, text, *fonts[locale])

                def save_preview(path: tuple[int, ...], leaf: bytes) -> None:
                    preview = (
                        args.preview_dir / locale
                        / f"{asset_index}-{'-'.join(map(str, path))}.png"
                    )
                    preview.parent.mkdir(parents=True, exist_ok=True)
                    indexed_reference_image(leaf).save(preview)

                try:
                    output_bytes = localize_ui_container(
                        (args.source / asset["source"]).read_bytes(),
                        asset["regions"],
                        mask_of,
                        save_preview if args.preview_dir else None,
                    )
                except (OSError, ValueError) as exc:
                    raise SystemExit(f"{asset['source']} [{locale}] {exc}") from exc

                if asset.get("compression", "none") == "cricmp":
                    unpacked = temporary / f"{locale}-{asset_index}.bin"
                    packed = temporary / f"{locale}-{asset_index}.cmp"
                    try:
                        unpacked.write_bytes(output_bytes)
                    except OSError as exc:
                        raise SystemExit(f"{unpacked}: {exc}") from exc
                    run_cricmp(args.cricmp, "enc", unpacked, packed)
                    try:
                        output_bytes = packed.read_bytes()
                    except OSError as exc:
                        raise SystemExit(f"{packed}: {exc}") from exc
                    if not output_bytes.startswith(b"CRICMP"):
                        raise SystemExit(f"{packed}: compressor output has no CRICMP header")

                replace_file(ui_destination(args.out, locale, asset), output_bytes)
                rendered += len(asset["regions"])
    print(f"{rendered} localized UI regions -> {args.out}")
    return 0


def cmd_pack_ui(args: argparse.Namespace) -> int:
    assets = read_ui_manifest(args.manifest, titles=True)
    locales, translations = ui_texts(args, assets)
    fonts = ui_fonts(args, locales)
    for locale in locales:
        drawn = []
        for drawing in ui_drawings(assets):
            text = translations[drawing["id"]][locale].strip()
            region = {**drawing, "box": [0, 0, *drawing["size"]]}
            try:
                mask = draw_region_mask(region, text, *fonts[locale])
            except (OSError, ValueError) as exc:
                raise SystemExit(f"{drawing['id']} [{locale}]: {exc}") from exc
            drawn.append((drawing, text, mask))
        pack = build_ui_pack(drawn)
        replace_file(args.out / "languages" / locale / "ui.bin", pack)
        print(f"{locale}: {len(drawn)} drawings, {len(pack)} bytes")
    return 0


def read_disc_ui(image: Path, assets: list[dict]) -> list[bytes]:
    """Read each asset's file from the disc, and check that it is the one the layout is for."""
    stream = None
    try:
        stream, outer = disc_image.IsoImage.open(image)
        volumes = {"": outer}
        files = []
        for asset in assets:
            container = asset.get("container", "JPN.CVM")
            if container not in volumes:
                volumes[container] = disc_image.open_embedded_iso(outer, outer.find(container))[1]
            volume = volumes[container]
            data = volume.read_entry(volume.find(asset["output"]))
            if hashlib.sha256(data).hexdigest() != asset.get("disc_sha256"):
                raise SystemExit(
                    f"{container or 'the disc'}: {asset['output']} is not the original release's"
                )
            files.append(data)
        return files
    except (OSError, KeyError, disc_image.DiscFormatError) as exc:
        raise SystemExit(f"cannot read the pictures of the disc: {exc}") from exc
    finally:
        if stream:
            stream.close()


def sectors(*files: bytes) -> int:
    return sum(-(-len(data) // disc_image.SECTOR_SIZE) for data in files)


def cmd_install_ui(args: argparse.Namespace) -> int:
    assets = read_ui_manifest(args.manifest, titles=True)
    drawings = ui_drawings(assets)
    packs = sorted((args.mod / "languages").glob("*/ui.bin"))
    if not packs:
        raise SystemExit(f"{args.mod}: no languages with a ui.bin")
    made_from = hashlib.sha256()
    for path in (Path(__file__), Path(cricmp.__file__), Path(mrg.__file__), args.manifest, *packs):
        made_from.update(hashlib.sha256(path.read_bytes()).digest())
    made_from = made_from.hexdigest()

    record_path = args.mod / UI_RECORD
    try:
        record = json.loads(record_path.read_text(encoding="utf-8"))
        made = dict(record["files"])
        current = record["made_from"] == made_from
    except (OSError, ValueError, KeyError, TypeError):
        made, current = {}, False
    locales = [pack.parent.name for pack in packs]
    if current and all(
        ui_destination(args.mod, locale, asset).is_file()
        for locale in locales for asset in assets
    ):
        print(f"The menu pictures and title cards of {len(locales)} languages are already made")
        return 0

    masks = {}
    for locale, pack in zip(locales, packs):
        drawn = read_ui_pack(pack)
        if [drawing for drawing, _, _ in drawn] != drawings:
            raise SystemExit(f"{pack}: drawn for another UI layout; run pack-ui again")
        masks[locale] = [mask for _, _, mask in drawn]
    sources = read_disc_ui(args.image, assets)
    try:
        contents = [
            cricmp.unpack(data) if asset.get("compression", "none") == "cricmp" else data
            for asset, data in zip(assets, sources)
        ]
    except cricmp.CricmpError as exc:
        raise SystemExit(f"cannot unpack the pictures of the disc: {exc}") from exc

    written = kept = left_out = 0
    for locale in locales:
        files = []
        for asset, source, content in zip(assets, sources, contents):
            try:
                data = localize_ui_container(
                    content,
                    asset["regions"],
                    lambda region: masks[locale][drawings.index(ui_drawing(region))],
                )
                if content is not source:
                    data = cricmp.repack(source, data)
            except ValueError as exc:
                raise SystemExit(f"{asset['output']} [{locale}] {exc}") from exc
            files.append(data)
        # The game does not start if a replacement finds no room on the disc. Title cards
        # may grow, into the sectors that the other pictures and cards leave over.
        for asset, source, data in zip(assets, sources, files):
            if len(data) > len(source) and not asset["regions"][0].get("title"):
                raise SystemExit(f"{asset['output']} [{locale}] is larger than the disc's own file")
        if sectors(*files) > sectors(*sources):
            raise SystemExit(f"[{locale}] the pictures need more room than the disc's own")
        paths = [ui_destination(args.mod, locale, asset) for asset in assets]
        names = [path.relative_to(args.mod).as_posix() for path in paths]
        present = []
        for path in paths:
            try:
                present.append(path.read_bytes())
            except FileNotFoundError:
                present.append(None)
            except OSError as exc:
                raise SystemExit(f"{path}: {exc}") from exc
        own = [
            old is not None and old != data and hashlib.sha256(old).hexdigest() != made.get(name)
            for name, old, data in zip(names, present, files)
        ]
        # A larger file of the player's own may take the room that title cards grow into.
        tight = any(
            mine and sectors(old) > sectors(data) for mine, old, data in zip(own, present, files)
        )
        for path, name, old, mine, source, data in zip(
            paths, names, present, own, sources, files
        ):
            if mine:
                kept += 1
                continue
            if tight and sectors(data) > sectors(source if old is None else old):
                left_out += 1
                continue
            if old != data:
                replace_file(path, data)
                written += 1
            made[name] = hashlib.sha256(data).hexdigest()
    replace_file(
        record_path,
        (json.dumps({"made_from": made_from, "files": made}, indent=2) + "\n").encode("utf-8"),
    )
    print(f"Menu pictures and title cards of {len(locales)} languages: {written} files written")
    if kept:
        print(f"Kept {kept} files that setup did not make. Delete them to get the included ones")
    if left_out:
        print(f"Left out {left_out} title cards: one of those files may take their room on the disc")
    return 0


def cmd_render(args: argparse.Namespace) -> int:
    columns, rows = read_title_table(args.titles)
    locales = args.locales or [locale for locale in LOCALES if locale in columns]
    if not locales:
        raise SystemExit(f"{args.titles}: no requested locale columns")
    for locale in locales:
        if locale not in columns:
            raise SystemExit(f"{args.titles}: no locale column {locale!r}")
    fonts = assignment(args.font, "--font")
    faces = {}
    for key, value in assignment(args.face_index, "--face-index").items():
        try:
            faces[key] = nonnegative_int(value)
        except argparse.ArgumentTypeError as exc:
            raise SystemExit(f"--face-index: {key}={value!r} {exc}") from exc
    variations = assignment(args.variation, "--variation")
    for locale in locales:
        if locale not in fonts and "all" not in fonts:
            raise SystemExit(f"--font: no font assigned for {locale}")
    rendered = 0
    with tempfile.TemporaryDirectory(prefix="macross-title-") as temporary_name:
        temporary = Path(temporary_name)
        for row in rows:
            name = row["file"]
            try:
                original_path = source_tim2(args.source, name)
                original = original_path.read_bytes()
                layout = parse_title_tim2(original, original_path)
            except (OSError, ValueError) as exc:
                raise SystemExit(str(exc)) from exc
            start = layout["image_offset"]
            source = decode_indices(
                original[start:start + layout["image_size"]], not args.high_nibble_first
            )
            palette = title_palette(original, layout)
            for locale in locales:
                text = row.get(locale, "").strip()
                if not text:
                    continue
                font_path = Path(fonts[locale] if locale in fonts else fonts["all"])
                face = faces.get(locale, faces.get("all", 0))
                variation = variations.get(locale, variations.get("all"))
                try:
                    mask = draw_title_mask(
                        text, font_path, face, args.max_size, args.min_size, args.stroke, variation
                    )
                    indices = render_title_indices(source, palette, mask)
                    localized = replace_title_image(original, indices, not args.high_nibble_first)
                except (OSError, ValueError) as exc:
                    raise SystemExit(f"{name} [{locale}]: {exc}") from exc
                unpacked = temporary / f"{locale}-{name}.tim2"
                packed = temporary / f"{locale}-{name}"
                try:
                    unpacked.write_bytes(localized)
                except OSError as exc:
                    raise SystemExit(f"{unpacked}: {exc}") from exc
                run_cricmp(args.cricmp, "enc", unpacked, packed)
                try:
                    compressed = packed.read_bytes()
                except OSError as exc:
                    raise SystemExit(f"{packed}: {exc}") from exc
                if not compressed.startswith(b"CRICMP"):
                    raise SystemExit(f"{packed}: compressor output has no CRICMP header")
                replace_file(
                    args.out / "languages" / locale / "files" / "JPN.CVM" / name, compressed
                )
                rendered += 1
    print(f"{rendered} localized stage-title overlays -> {args.out}")
    return 0


def nonnegative_int(value: str) -> int:
    try:
        result = int(value)
    except ValueError as exc:
        raise argparse.ArgumentTypeError("must be a nonnegative integer") from exc
    if result < 0:
        raise argparse.ArgumentTypeError("must be a nonnegative integer")
    return result


def positive_int(value: str) -> int:
    result = nonnegative_int(value)
    if result < 1:
        raise argparse.ArgumentTypeError("must be a positive integer")
    return result


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = parser.add_subparsers(dest="command", required=True)

    extract = sub.add_parser("extract", help="decompress SBTTL CMP files and export reference PNGs")
    extract.add_argument("input", type=Path, help="directory containing extracted SBTTL_*.CMP files")
    extract.add_argument("-o", "--out", type=Path, required=True, help="ignored local work directory")
    extract.add_argument("--cricmp", type=Path, required=True, help="local CRICMP executable")
    extract.add_argument("--force-titles", action="store_true", help="replace an existing titles.tsv")
    extract.add_argument("--high-nibble-first", action="store_true", help="use alternate 4-bit pixel order")
    extract.set_defaults(func=cmd_extract)

    render = sub.add_parser("render", help="render translated title rows into language overlays")
    render.add_argument("source", type=Path, help="extract output containing decompressed TIM2 files")
    render.add_argument("titles", type=Path, help="local title TSV")
    render.add_argument("-o", "--out", type=Path, required=True, help="localization mod root")
    render.add_argument("--cricmp", type=Path, required=True, help="local CRICMP executable")
    render.add_argument("--locales", nargs="+", choices=LOCALES)
    render.add_argument("--font", action="append", default=[], metavar="LOCALE=PATH",
                        help="font for one locale, or all=PATH (repeatable)")
    render.add_argument("--face-index", action="append", default=[], metavar="LOCALE=INDEX",
                        help="font collection face index (repeatable)")
    render.add_argument("--variation", action="append", default=[], metavar="LOCALE=NAME",
                        help="named variable-font instance, such as all=Regular")
    render.add_argument("--max-size", type=positive_int, default=52)
    render.add_argument("--min-size", type=positive_int, default=14)
    render.add_argument("--stroke", type=nonnegative_int, default=0)
    render.add_argument("--high-nibble-first", action="store_true", help="use alternate 4-bit pixel order")
    render.set_defaults(func=cmd_render)

    ui = sub.add_parser("render-ui", help="render fixed UI regions into language overlays")
    ui.add_argument("source", type=Path, help="directory containing decompressed UI source files")
    pack = sub.add_parser("pack-ui", help="draw the UI texts into the packs that releases include")
    for command in (ui, pack):
        command.add_argument("translations", type=Path, help="UI translation TSV")
        command.add_argument("manifest", type=Path, help="UI texture and text-region JSON manifest")
        command.add_argument("-o", "--out", type=Path, required=True, help="localization mod root")
        command.add_argument("--override-table", type=Path, action="append", default=[],
                             help="replace nonempty locale cells from an id-keyed TSV")
        command.add_argument("--locales", nargs="+", choices=LOCALES)
        command.add_argument("--font", action="append", default=[], metavar="LOCALE=PATH",
                             help="font for one locale, or all=PATH (repeatable)")
        command.add_argument("--face-index", action="append", default=[], metavar="LOCALE=INDEX",
                             help="font collection face index (repeatable)")
        command.add_argument("--variation", action="append", default=[], metavar="LOCALE=NAME",
                             help="named variable-font instance, such as zh-Hans=Regular")
    ui.add_argument("--cricmp", type=Path, required=True, help="local CRICMP executable")
    ui.add_argument("--preview-dir", type=Path, help="optional ignored PNG preview directory")
    ui.set_defaults(func=cmd_render_ui)
    pack.set_defaults(func=cmd_pack_ui)

    install = sub.add_parser("install-ui", help="paint the UI packs over a disc's own pictures")
    install.add_argument("image", type=Path, help="the original disc image")
    install.add_argument("manifest", type=Path, help="UI texture and text-region JSON manifest")
    install.add_argument("mod", type=Path, help="localization mod root with the UI packs")
    install.set_defaults(func=cmd_install_ui)

    args = parser.parse_args(argv)
    if args.command == "render" and args.min_size > args.max_size:
        parser.error("--min-size cannot exceed --max-size")
    return args.func(args)


if __name__ == "__main__":
    raise SystemExit(main())
