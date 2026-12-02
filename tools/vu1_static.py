#!/usr/bin/env python3
"""Write a VU1 capture of the microcode stored in the game's executable.

The game does not keep its VU1 microprograms in a .vutext section: the EE
uploads them at run time from VIF MPG packets in its data. Until the
recompiler is given them in a capture file (ps2/vu/capture.odin), every one
runs in the interpreter, which costs missions most of their frame rate.

This tool finds those packets in SLPM_654.05 without running the game, so
setup can compile them ahead of time:

* Packets: a VIF MPG code whose data starts at a VU assembler symbol
  (".vu.N" or "_$label", which the executable's symbol table keeps), and the
  MPG packets that directly follow one (only NOP or FLUSH codes between).
* Upload sets: the packets in file order, a new set starting at each packet
  that loads micro address 0.
* Micro images: the set loading the most code as the base, alone, with each
  other set loaded over it, and with each ordered pair of other sets loaded
  over it: the game swaps effect microcode over the resident renderer.
* Entries: the start of every loaded run, every VU symbol, every branch
  target, the pair after each program end (E bit) and each JR/JALR, B or BAL
  delay slot, and every IADDIU constant that names a loaded pair (JR targets
  are built that way).

The runtime picks a compiled program only where its code matches micro
memory pair for pair, so an entry that the game never uses only costs code
size. Records are keyed by an 8-byte BLAKE2b of the image: the recompiler
uses the key only to join entries to images.

Usage: vu1_static.py --image <disc.iso> --out <capture> [--append <capture>]
  --append copies another capture's records after these (one capture file is
  what the recompiler reads); a missing file there is skipped.
"""

from __future__ import annotations

import argparse
import hashlib
import struct
import sys
from dataclasses import dataclass
from itertools import permutations
from pathlib import Path

from disc_image import DiscFormatError, IsoImage
from elf32 import Elf32, ElfFormatError

MICRO_SIZE = 16 * 1024  # VU1 micro memory
VIF_MPG = 0x4A
VIF_PASS = {0x00, 0x10, 0x11, 0x13}  # NOP, FLUSHE, FLUSH, FLUSHA
SHF_ALLOC = 0x2
SHT_PROGBITS = 1


class VuStaticError(ValueError):
    pass


@dataclass(frozen=True)
class Packet:
    header: int  # virtual address of the MPG code
    addr: int  # micro address, bytes
    data: bytes


def _is_vu_symbol(name: str) -> bool:
    return name.startswith(".vu.") or name.startswith("_$")


class _Memory:
    """The executable's loaded sections, read by virtual address."""

    def __init__(self, elf: Elf32) -> None:
        self.data = elf.data
        self.ranges = [
            (s.address, s.address + s.size, s.offset)
            for s in elf.sections
            if s.type == SHT_PROGBITS and s.flags & SHF_ALLOC and s.size
        ]

    def word(self, va: int) -> int | None:
        raw = self.read(va, 4)
        return None if raw is None else struct.unpack("<I", raw)[0]

    def read(self, va: int, size: int) -> bytes | None:
        for lo, hi, offset in self.ranges:
            if lo <= va and va + size <= hi:
                at = offset + va - lo
                if at + size > len(self.data):
                    return None
                return self.data[at : at + size]
        return None


def _mpg(memory: _Memory, va: int) -> Packet | None:
    code = memory.word(va)
    if code is None or (code >> 24) & 0x7F != VIF_MPG or (va + 4) % 8:
        return None
    pairs = (code >> 16) & 0xFF or 256
    addr = (code & 0xFFFF) * 8
    if addr + pairs * 8 > MICRO_SIZE:
        return None
    data = memory.read(va + 4, pairs * 8)
    return None if data is None else Packet(va, addr, data)


def find_packets(elf: Elf32) -> tuple[list[Packet], set[int]]:
    """The MPG packets in file order, and the VU symbols' addresses."""
    memory = _Memory(elf)
    symbols = {s.value for s in elf.symbols() if s.value and _is_vu_symbol(s.name)}
    packets: list[Packet] = []
    seen: set[int] = set()
    for head in sorted(symbols):
        packet = _mpg(memory, head - 4)
        if packet is None or packet.header in seen:
            continue
        # Follow the chain this packet starts.
        while packet is not None and packet.header not in seen:
            seen.add(packet.header)
            packets.append(packet)
            va = packet.header + 4 + len(packet.data)
            nxt = None
            for _ in range(4):
                code = memory.word(va)
                if code is None:
                    break
                if (code >> 24) & 0x7F == VIF_MPG:
                    nxt = _mpg(memory, va)
                    break
                if (code >> 24) & 0x7F not in VIF_PASS:
                    break
                va += 4
            packet = nxt
    packets.sort(key=lambda p: p.header)
    return packets, symbols


def upload_sets(packets: list[Packet]) -> list[list[Packet]]:
    sets: list[list[Packet]] = []
    for packet in packets:
        if not sets or packet.addr == 0:
            sets.append([])
        sets[-1].append(packet)
    return sets


def _load(layers: list[list[Packet]]) -> tuple[bytes, dict[int, int]]:
    """The micro image of layers loaded in order, and each loaded pair's
    source address."""
    micro = bytearray(MICRO_SIZE)
    source: dict[int, int] = {}
    for layer in layers:
        for packet in layer:
            micro[packet.addr : packet.addr + len(packet.data)] = packet.data
            for k in range(0, len(packet.data), 8):
                source[packet.addr + k] = packet.header + 4 + k
    return bytes(micro), source


def entries(micro: bytes, source: dict[int, int], symbols: set[int]) -> list[int]:
    """The pcs a program may start at in micro, of those loaded."""
    found: set[int] = set()
    for pc in sorted(source):
        if pc - 8 not in source:
            found.add(pc)
        if source[pc] in symbols:
            found.add(pc)
        lower, upper = struct.unpack_from("<II", micro, pc)
        if upper >> 30 & 1:  # E bit: the program ends after the delay slot
            found.add((pc + 16) % MICRO_SIZE)
        if upper >> 31:  # I bit: the lower word is a float immediate
            continue
        op = lower >> 25
        if op in (0x20, 0x21, 0x24, 0x25):  # B, BAL, JR, JALR
            found.add((pc + 16) % MICRO_SIZE)
        if 0x20 <= op <= 0x2F and op not in (0x24, 0x25):
            imm = lower & 0x7FF
            if imm & 0x400:
                imm -= 0x800
            found.add((pc + 8 + imm * 8) % MICRO_SIZE)
        if op == 0x08:  # IADDIU: a constant, often a JR target / 8
            imm = (lower >> 10) & 0x7800 | lower & 0x7FF
            found.add(imm * 8 % MICRO_SIZE)
    return sorted(pc for pc in found if pc in source)


def capture(elf_data: bytes) -> tuple[bytes, int, int]:
    """The capture's bytes, its image count and its entry count."""
    try:
        elf = Elf32(elf_data)
    except ElfFormatError as error:
        raise VuStaticError(f"SLPM_654.05: {error}") from error
    packets, symbols = find_packets(elf)
    sets = upload_sets(packets)
    if not sets:
        raise VuStaticError("no VU1 microcode packets found (no VU symbols?)")
    base = max(sets, key=lambda s: sum(len(p.data) for p in s))
    others = [s for s in sets if s is not base]
    stacks = [[base]] + [[base, o] for o in others]
    stacks += [[base, a, b] for a, b in permutations(others, 2)]
    out = bytearray()
    done: set[bytes] = set()
    total = 0
    for layers in stacks:
        micro, source = _load(layers)
        key = hashlib.blake2b(micro, digest_size=8).digest()
        if key in done:
            continue
        done.add(key)
        out += b"I" + key + micro
        for pc in entries(micro, source, symbols):
            out += b"E" + key + struct.pack("<I", pc)
            total += 1
    return bytes(out), len(done), total


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--image", required=True, type=Path)
    parser.add_argument("--out", required=True, type=Path)
    parser.add_argument("--append", type=Path)
    args = parser.parse_args(argv)
    try:
        stream, image = IsoImage.open(args.image)
        try:
            elf_data = image.read_entry(image.find("SLPM_654.05"))
        finally:
            stream.close()
        data, images, count = capture(elf_data)
    except (OSError, KeyError, DiscFormatError, VuStaticError) as error:
        print(f"vu1_static: {error}", file=sys.stderr)
        return 1
    extra = b""
    if args.append is not None and args.append.is_file():
        extra = args.append.read_bytes()
    args.out.parent.mkdir(parents=True, exist_ok=True)
    args.out.write_bytes(data + extra)
    note = f", then {len(extra)} bytes of {args.append}" if extra else ""
    print(f"VU1 microcode from the executable: {images} images, {count} entries{note}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
