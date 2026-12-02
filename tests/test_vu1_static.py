from __future__ import annotations

import struct
import sys
import tempfile
import unittest
from pathlib import Path

if not __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tools"))

from vu1_static import MICRO_SIZE, VuStaticError, capture  # noqa: E402

BASE = 0x100000


def mpg(pairs: int, addr: int) -> bytes:
    return struct.pack("<I", 0x4A << 24 | (pairs & 0xFF) << 16 | addr // 8)


def pair(lower: int, upper: int = 0) -> bytes:
    return struct.pack("<II", lower, upper)


def make_elf(blob: bytes, symbols: dict[str, int]) -> bytes:
    """An ELF with one loaded section at BASE holding blob, and symbols."""
    shstr = b"\x00.shstrtab\x00main\x00.symtab\x00.strtab\x00"
    strtab = bytearray(b"\x00")
    symtab = bytearray(16)
    for name, value in symbols.items():
        symtab += struct.pack("<IIIBBH", len(strtab), value, 0, 0, 0, 2)
        strtab += name.encode() + b"\x00"
    body = bytearray()
    offsets = {}
    for key, data in (("blob", blob), ("shstr", shstr), ("symtab", symtab), ("strtab", strtab)):
        while (52 + len(body)) % 16:
            body.append(0)
        offsets[key] = 52 + len(body)
        body += data
    section_offset = 52 + len(body)
    sections = [
        bytes(40),
        struct.pack("<10I", 1, 3, 0, 0, offsets["shstr"], len(shstr), 0, 0, 1, 0),
        struct.pack("<10I", 11, 1, 6, BASE, offsets["blob"], len(blob), 0, 0, 16, 0),
        struct.pack("<10I", 16, 2, 0, 0, offsets["symtab"], len(symtab), 4, 1, 4, 16),
        struct.pack("<10I", 24, 3, 0, 0, offsets["strtab"], len(strtab), 0, 0, 1, 0),
    ]
    header = b"\x7fELF\x01\x01\x01" + bytes(9) + struct.pack(
        "<HHIIIIIHHHHHH", 2, 8, 1, BASE, 0, section_offset, 0, 52, 32, 0, 40, len(sections), 1
    )
    return header + bytes(body) + b"".join(sections)


def read_capture(data: bytes) -> list[tuple[bytes, list[int]]]:
    images: list[tuple[bytes, list[int]]] = []
    keys: dict[bytes, int] = {}
    pos = 0
    while pos < len(data):
        kind, key = data[pos : pos + 1], data[pos + 1 : pos + 9]
        if kind == b"I":
            keys[key] = len(images)
            images.append((data[pos + 9 : pos + 9 + MICRO_SIZE], []))
            pos += 9 + MICRO_SIZE
        elif kind == b"E":
            images[keys[key]][1].append(struct.unpack_from("<I", data, pos + 9)[0])
            pos += 13
        else:
            raise AssertionError(f"bad record at {pos}")
    return images


B_PLUS_1 = 0x20 << 25 | 1  # B to pc + 16
IADDIU_1 = 0x08 << 25 | 1  # IADDIU vi0, vi0, 1: pc 8 as a JR target
E_BIT = 1 << 30


class Vu1StaticTests(unittest.TestCase):
    def blob(self) -> bytes:
        return (
            b"\x00" * 4 + mpg(2, 0) + pair(B_PLUS_1) + pair(0, E_BIT)  # resident set
            + b"\x00" * 4 + mpg(1, 0x10) + pair(IADDIU_1)  # continues it
            + b"\x00" * 4 + mpg(1, 0) + pair(0, 0x12345678)  # an overlay set
            + struct.pack("<I", 0x4A010000) + pair(0x4A010000)  # no symbol: ignored
        )

    def test_images_and_entries(self) -> None:
        elf = make_elf(self.blob(), {".vu.1": BASE + 8, "_$overlay": BASE + 0x30})
        data, images, entries = capture(elf)
        parsed = read_capture(data)
        self.assertEqual((images, entries), (2, 5))
        resident, overlay = parsed
        self.assertEqual(resident[0][:24], pair(B_PLUS_1) + pair(0, E_BIT) + pair(IADDIU_1))
        self.assertEqual(resident[0][24:], bytes(MICRO_SIZE - 24))
        self.assertEqual(resident[1], [0, 8, 0x10])
        self.assertEqual(overlay[0][:8], pair(0, 0x12345678))
        self.assertEqual(overlay[0][8:24], resident[0][8:24])
        self.assertEqual(overlay[1], [0, 8])

    def test_no_vu_symbols_is_an_error(self) -> None:
        with self.assertRaises(VuStaticError):
            capture(make_elf(self.blob(), {"main": BASE}))

    def test_not_an_elf_is_an_error(self) -> None:
        with self.assertRaises(VuStaticError):
            capture(b"not an elf")

    def test_main_appends_another_capture(self) -> None:
        import vu1_static

        elf = make_elf(self.blob(), {".vu.1": BASE + 8})
        played = b"E" + bytes(8) + struct.pack("<I", 0)
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            (root / "played.bin").write_bytes(played)
            original = vu1_static.IsoImage.open

            class FakeImage:
                def find(self, path: str) -> str:
                    self.path = path
                    return path

                def read_entry(self, entry: str) -> bytes:
                    return elf

            class FakeStream:
                def close(self) -> None:
                    pass

            vu1_static.IsoImage.open = staticmethod(lambda path: (FakeStream(), FakeImage()))
            try:
                code = vu1_static.main(
                    ["--image", "disc.iso", "--out", str(root / "out.bin"), "--append", str(root / "played.bin")]
                )
            finally:
                vu1_static.IsoImage.open = original
            self.assertEqual(code, 0)
            out = (root / "out.bin").read_bytes()
            self.assertEqual(out, capture(elf)[0] + played)


if __name__ == "__main__":
    unittest.main()
