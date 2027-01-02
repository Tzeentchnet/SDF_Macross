"""Synthetic tests for the CRICMP unpacker and packer."""

from __future__ import annotations

import random
import struct
import sys
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools"))

import cricmp  # noqa: E402


def make_cricmp(size: int, tokens: list[tuple[int, int]], dropped: int = 0) -> bytes:
    """Build a file from (is a literal, code) tokens, as the disc's are laid out."""
    blocks, left = divmod(len(tokens), 16)
    output = bytearray(b"CRICMP\0\0" b"2.10\0\0\0\0")
    output += struct.pack("<4I", 0x20, size, 0x20, 0)
    output += struct.pack("<H", 16) + struct.pack(">I", blocks)
    for first in range(0, len(tokens), 16):
        if first == blocks * 16:
            output += bytes((dropped, left))
        block = tokens[first:first + 16]
        mask = sum(literal << bit for bit, (literal, _) in enumerate(block))
        output += struct.pack(f">{1 + len(block)}H", mask, *(code for _, code in block))
    if not left:
        output += bytes((dropped, 0))
    return bytes(output)


def literal_cricmp(data: bytes) -> bytes:
    """Pack data as literals alone."""
    padded = data + bytes(len(data) % 2)
    tokens = [(1, code) for code in struct.unpack(f">{len(padded) // 2}H", padded)]
    return make_cricmp(len(data), tokens, len(data) % 2)


class CricmpTests(unittest.TestCase):
    def test_literals_repeats_and_copies(self):
        packed = make_cricmp(16, [
            (1, 0x6162),  # ab
            (0, 0x0001),  # the b four more times
            (1, 0x6364),  # cd
            (0, 0x4002),  # six bytes from two back: a copy of its own output
            (1, 0x6500),  # e, and a byte too many
            (0, 0x1001),  # three times the byte before, which was that one
        ], dropped=3)
        self.assertEqual(cricmp.unpack(packed), b"abbbbbcdcdcdcde\0")

    def test_contents_survive_packing(self):
        generator = random.Random(1)
        words = [generator.randbytes(generator.randrange(3, 40)) for _ in range(50)]
        text = b"".join(generator.choice(words) for _ in range(3000))
        for data in (b"a", b"aaaa", b"abcabcabcabcX", bytes(5000), text, text + b"!",
                     generator.randbytes(5001), bytes(4095) + b"abc" + bytes(4098) + b"abc"):
            with self.subTest(size=len(data)):
                original = literal_cricmp(bytes(len(data)))
                packed = cricmp.repack(original, data)
                self.assertEqual(cricmp.unpack(packed), data)
                self.assertEqual(packed[:0x22], original[:0x22])
                self.assertLessEqual(len(packed), len(literal_cricmp(data)))

    def test_packing_uses_repeats_and_copies(self):
        expected = make_cricmp(15, [
            (1, 0x6162),  # ab
            (0, 0x0001),  # the b four more times
            (1, 0x6364),  # cd
            (0, 0x4002),  # cdcdcd
            (1, 0x6500),  # e, and a byte too many
        ], dropped=1)
        packed = cricmp.repack(literal_cricmp(bytes(15)), b"abbbbbcdcdcdcde")
        self.assertEqual(packed, expected)
        self.assertLess(len(cricmp.repack(literal_cricmp(bytes(50000)), bytes(50000))), 80)

    def test_malformed_files_are_rejected(self):
        good = literal_cricmp(bytes(range(64)))
        cases = (
            (b"NOTCMP" + good[6:], "not a CRICMP file"),
            (good[:20], "not a CRICMP file"),
            (good[:0x22] + b"\x7f" + good[0x23:], "run past the end"),
            (good[:0x20] + b"\x08" + good[0x21:], "block of 8 tokens"),
            (good[:0x14] + b"\x41" + good[0x15:], "holds 64 bytes, not 65"),
            (make_cricmp(3, [(0, 0)]), "before the first one"),
            (make_cricmp(5, [(1, 0), (0, 0x1003)]), "outside its data"),
        )
        for data, message in cases:
            with self.subTest(message=message):
                with self.assertRaisesRegex(cricmp.CricmpError, message):
                    cricmp.unpack(data)
        with self.assertRaisesRegex(cricmp.CricmpError, "must stay 64 bytes"):
            cricmp.repack(good, bytes(63))


if __name__ == "__main__":
    unittest.main()
