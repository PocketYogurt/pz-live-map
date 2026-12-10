#!/usr/bin/env python3
"""Sanity-check an exported zmap data set without a browser.

Verifies the things that would otherwise show up only as a black or broken map:

  * the atlas is small enough for a single GL TEXTURE_2D_ARRAY to allocate
  * every cell file carries the expected magic
  * every sprite id a cell references exists in the atlas

Cell format, from build/export.py encode_layers():
  "ZMC2"                        magic
  <5i                           cell x, y, cellSize, minLayer, maxLayer
  per layer: <I length> then that many token bytes
  token: uint8 stack length; 0 introduces <I run of empty squares;
         otherwise followed by that many uint16 sprite ids

Usage: check_export.py <export-dir> [cells-to-check, default 300]
"""
import gzip
import json
import os
import struct
import sys

out = sys.argv[1]
LIMIT = int(sys.argv[2]) if len(sys.argv) > 2 else 300

MAGIC = b"ZMC2"
atlas = json.load(open(os.path.join(out, "atlas.json")))
meta = json.load(open(os.path.join(out, "meta.json")))

rects = atlas["rects"]
pages = atlas["pages"]
pw, ph = atlas["pageWidth"], atlas["pageHeight"]
vram = pages * pw * ph * 4 / (1024 * 1024)

print("pages            :", pages, "(%dx%d %s)" % (pw, ph, atlas.get("format")))
print("sprites in atlas :", len(rects))
print("texture array    : %.0f MB" % vram)
if vram > 512:
    print("  WARNING: a single TEXTURE_2D_ARRAY this large may fail to allocate;")
    print("           sprites then draw black while the overview still renders.")
elif vram > 300:
    print("  note: above upstream's documented 272 MB for the whole world")
else:
    print("  within the budget zmap is designed around")

print("\nmeta: scale %s grid %sx%s layerHeight %s cellSize %s layers %s..%s"
      % (meta.get("scale"), meta.get("gridWidth"), meta.get("gridHeight"),
         meta.get("layerHeight"), meta.get("cellSize"),
         meta.get("minLayer"), meta.get("maxLayer")))
print("cells declared   :", len(meta["cells"]))

cells_dir = os.path.join(out, "cells")
names = sorted(os.listdir(cells_dir))
print("cell files       :", len(names))

bad_magic = 0
bad_ids = 0
ids_seen = 0
checked = 0

for name in names[:LIMIT]:
    raw = gzip.open(os.path.join(cells_dir, name), "rb").read()
    if raw[:4] != MAGIC:
        bad_magic += 1
        continue
    x, y, cell_size, min_layer, max_layer = struct.unpack_from("<5i", raw, 4)
    pos = 4 + 20
    for _layer in range(min_layer, max_layer):
        (length,) = struct.unpack_from("<I", raw, pos)
        pos += 4
        end = pos + length
        while pos < end:
            n = raw[pos]
            pos += 1
            if n == 0:
                pos += 4
                continue
            for _ in range(n):
                (sid,) = struct.unpack_from("<H", raw, pos)
                pos += 2
                ids_seen += 1
                if sid >= len(rects):
                    bad_ids += 1
    checked += 1

print("\ncell files checked:", checked)
print("bad magic         :", bad_magic)
print("sprite ids examined:", ids_seen)
print("ids outside atlas :", bad_ids,
      "(0 = every referenced sprite exists)" if bad_ids == 0 else "  <-- MISMATCH")
