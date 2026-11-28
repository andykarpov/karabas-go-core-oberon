#!/usr/bin/env python3
"""The disk image of the Oberon core for the SD card (/oberon/oberon.dsk, docs/PLAN.md decision 5).

The core maps card block 0x80002 (the FSoffset of Kernel.Mod + 2) to block 0 of the file, as the compact
images of oberon-risc-emu (the file starts with the directory root, magic 9B1EA38D). The firmware does
not grow a file, and Oberon may allocate any sector of its 64 MB file system (mapsize 10000H sectors of
1 KB), so the file is padded with zeros to 64 MB.

usage: mkimg.py in out
  in: a compact image (magic at 0, e.g. oberon-risc-emu DiskImage/*.dsk) or a raw card image
      (magic at block 0x80002, e.g. RISC.img of projectoberon.net RISCimg.zip)
"""
import sys

MAGIC = bytes.fromhex('8da31e9b')     # 9B1EA38D little endian
OFS = 0x80002 * 512
SIZE = 64 * 1024 * 1024

src, dst = sys.argv[1], sys.argv[2]
data = open(src, 'rb').read()
if data[:4] == MAGIC:
    fs = data
elif len(data) > OFS + 4 and data[OFS:OFS + 4] == MAGIC:
    fs = data[OFS:]
else:
    sys.exit('%s: no Oberon file system (magic 9B1EA38D) at block 0 or 0x80002' % src)
if len(fs) > SIZE:
    if any(fs[SIZE:]):
        sys.exit('%s: data past 64 MB' % src)
    fs = fs[:SIZE]
with open(dst, 'wb') as f:
    f.write(fs)
    f.write(bytes(SIZE - len(fs)))
print('%s: %d bytes of the file system, padded to %d' % (dst, len(fs), SIZE))
