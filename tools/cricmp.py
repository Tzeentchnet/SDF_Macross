#!/usr/bin/env python3
"""Unpack CRICMP files, and pack changed contents back into one.

setup.ps1 redraws the menu pictures on the player's PC, where there is no C
compiler for the external CRICMP program. This needs only Python.

A stream is a run of 16-bit big-endian tokens in blocks of 16, each block after
a 16-bit mask whose bit N is set if token N is a literal:

    literal  the next two bytes
    0nnn     the last byte again, nnn + 3 times
    looo     l + 2 bytes from ooo bytes back (l is never 0)

After the whole blocks come the bytes to drop from the end, the number of
tokens left, and a last, shorter block with those.
"""

from __future__ import annotations

import struct

MAGIC = b"CRICMP\0\0"
HEADER_SIZE = 0x20
BLOCK_TOKENS = 16
WINDOW = 0xFFF
LONGEST_COPY = 0xF + 2
LONGEST_REPEAT = 0xFFF + 3


class CricmpError(ValueError):
    pass


def unpack(packed: bytes) -> bytes:
    if len(packed) < HEADER_SIZE + 8 or packed[:8] != MAGIC:
        raise CricmpError("not a CRICMP file")
    _, size, start = struct.unpack_from("<III", packed, 0x10)
    if start < HEADER_SIZE or start + 8 > len(packed):
        raise CricmpError("the CRICMP stream starts outside the file")
    block_tokens, = struct.unpack_from("<H", packed, start)
    blocks, = struct.unpack_from(">I", packed, start + 2)
    if block_tokens != BLOCK_TOKENS:
        raise CricmpError(f"unsupported CRICMP block of {block_tokens} tokens")
    tail = start + 6 + blocks * (2 + 2 * BLOCK_TOKENS)
    if tail + 2 > len(packed):
        raise CricmpError("the CRICMP blocks run past the end of the file")
    dropped, left = packed[tail], packed[tail + 1]
    if left >= BLOCK_TOKENS or left and tail + 4 + 2 * left > len(packed):
        raise CricmpError("the last CRICMP block is malformed")

    data = bytearray()
    offset = start + 6
    for block in range(blocks + (left > 0)):
        count = BLOCK_TOKENS
        if block == blocks:
            offset += 2
            count = left
        mask, *codes = struct.unpack_from(f">{1 + count}H", packed, offset)
        offset += 2 + 2 * count
        for code in codes:
            if mask & 1:
                data += code.to_bytes(2, "big")
            elif code <= WINDOW:
                if not data:
                    raise CricmpError("CRICMP repeats a byte before the first one")
                data += data[-1:] * (code + 3)
            else:
                length, back = (code >> 12) + 2, code & WINDOW
                if not 0 < back <= len(data):
                    raise CricmpError("CRICMP copies from outside its data")
                copied = data[-back:][:length]
                while len(copied) < length:
                    copied += copied[:length - len(copied)]
                data += copied
            mask >>= 1
    if len(data) - dropped != size:
        raise CricmpError(f"CRICMP holds {len(data) - dropped} bytes, not {size}")
    return bytes(data[:size])


def longest_copy(data: bytes, position: int) -> tuple[int, int]:
    """Return the length of the longest copy and how far back it is, or (2, 0)."""
    first = max(0, position - WINDOW)
    limit = min(LONGEST_COPY, len(data) - position)
    length, back = 2, 0
    while length < limit:
        # One byte longer than the best so far; a copy may run into its own output.
        wanted = data[position:position + length + 1]
        found = data.rfind(wanted, first, position + length)
        if found < 0:
            break
        length += 1
        while length < limit and data[found + length] == data[position + length]:
            length += 1
        back = position - found
    return length, back


def repack(original: bytes, data: bytes) -> bytes:
    """Pack data under the header of original, a file with contents of the same size.

    All tokens take the same room, so the longest one is always the best.
    """
    _, size, start = struct.unpack_from("<III", original, 0x10)
    if len(data) != size:
        raise CricmpError(f"the contents must stay {size} bytes, not {len(data)}")
    codes, literals = [], []
    position = 0
    while position < size:
        repeat = 0
        if position and data[position] == data[position - 1]:
            run = data[position:position + LONGEST_REPEAT]
            repeat = len(run) - len(run.lstrip(run[:1]))
        length, back = longest_copy(data, position) if repeat < LONGEST_COPY else (0, 0)
        if repeat >= 3 and repeat >= length:
            codes.append(repeat - 3)
            literals.append(0)
            position += repeat
        elif back:
            codes.append((length - 2) << 12 | back)
            literals.append(0)
            position += length
        else:
            codes.append(int.from_bytes(data[position:position + 2].ljust(2, b"\0"), "big"))
            literals.append(1)
            position += 2

    blocks, left = divmod(len(codes), BLOCK_TOKENS)
    output = bytearray(original[:start])
    output += struct.pack("<H", BLOCK_TOKENS) + struct.pack(">I", blocks)
    for block in range(blocks + (left > 0)):
        first = block * BLOCK_TOKENS
        if block == blocks:
            output += bytes((position - size, left))
        tokens = codes[first:first + BLOCK_TOKENS]
        mask = sum(bit << at for at, bit in enumerate(literals[first:first + BLOCK_TOKENS]))
        output += struct.pack(f">{1 + len(tokens)}H", mask, *tokens)
    if not left:
        output += bytes((position - size, 0))
    packed = bytes(output)
    if unpack(packed) != data:
        raise CricmpError("the packed file does not unpack to the same contents")
    return packed
