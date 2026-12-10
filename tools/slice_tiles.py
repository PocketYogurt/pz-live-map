#!/usr/bin/env python3
"""Slice worldmap.png into a Leaflet {z}/{x}/{y} tile pyramid.

PZ ships the rendered world map as media/maps/<Map>/worldmap.png, so there is no
need to render lotpacks. This cuts that one image into JPEG tiles.

Two details that matter:

* The image has no uniform margin - its content fills it edge to edge - so the
  projection is a plain scale from world squares to image pixels.
* World squares per pixel differ slightly between the axes (the source image is
  not scaled isotropically), so both are recorded separately.

Tile overhang past the image edge is filled with a colour sampled from the map
itself rather than black, so zooming out never shows a black box.
"""
import argparse
import json
import math
import os

from PIL import Image

TILE = 256


def edge_colour(img):
    """Average of the image border, used to pad tiles that overhang the edge."""
    w, h = img.size
    pts = []
    step = max(1, w // 64)
    for x in range(0, w, step):
        pts.append(img.getpixel((x, 0)))
        pts.append(img.getpixel((x, h - 1)))
    step = max(1, h // 64)
    for y in range(0, h, step):
        pts.append(img.getpixel((0, y)))
        pts.append(img.getpixel((w - 1, y)))
    n = len(pts)
    return tuple(sum(p[i] for p in pts) // n for i in range(3))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--src", required=True)
    ap.add_argument("--out", required=True)
    ap.add_argument("--maxzoom", type=int, default=6)
    ap.add_argument("--quality", type=int, default=82)
    ap.add_argument("--world-cells-x", type=int, default=78)
    ap.add_argument("--world-cells-y", type=int, default=63)
    ap.add_argument("--cell-size", type=int, default=256)
    args = ap.parse_args()

    img = Image.open(args.src).convert("RGB")
    w, h = img.size
    zmax = args.maxzoom
    pad = edge_colour(img)
    print("source %dx%d  edge colour %s" % (w, h, pad), flush=True)

    total = 0
    for z in range(0, zmax + 1):
        factor = 1 << (zmax - z)
        tw = max(1, math.ceil(w / factor))
        th = max(1, math.ceil(h / factor))
        layer = img if factor == 1 else img.resize((tw, th), Image.LANCZOS)

        cols = math.ceil(tw / TILE)
        rows = math.ceil(th / TILE)
        for cx in range(cols):
            for cy in range(rows):
                box = (cx * TILE, cy * TILE,
                       min((cx + 1) * TILE, tw), min((cy + 1) * TILE, th))
                piece = layer.crop(box)
                if piece.size != (TILE, TILE):
                    canvas = Image.new("RGB", (TILE, TILE), pad)
                    canvas.paste(piece, (0, 0))
                    piece = canvas
                d = os.path.join(args.out, str(z), str(cx))
                os.makedirs(d, exist_ok=True)
                piece.save(os.path.join(d, "%d.jpg" % cy),
                           "JPEG", quality=args.quality, optimize=True)
                total += 1
        print("  z%d: %dx%d tiles" % (z, cols, rows), flush=True)

    world_w = args.world_cells_x * args.cell_size
    world_h = args.world_cells_y * args.cell_size
    meta = {
        "imageWidth": w,
        "imageHeight": h,
        "maxZoom": zmax,
        "tileSize": TILE,
        "ext": "jpg",
        # separate per-axis scales: the source is not isotropic
        "squaresPerPxX": world_w / w,
        "squaresPerPxY": world_h / h,
        "offsetX": 0.0,
        "offsetY": 0.0,
        "paddingColor": "rgb(%d,%d,%d)" % pad,
        "worldCellsX": args.world_cells_x,
        "worldCellsY": args.world_cells_y,
        "cellSize": args.cell_size,
        "worldWidthSquares": world_w,
        "worldHeightSquares": world_h,
    }
    os.makedirs(args.out, exist_ok=True)
    with open(os.path.join(args.out, "meta.json"), "w") as f:
        json.dump(meta, f, indent=2)
    print("wrote %d tiles + meta.json" % total, flush=True)
    print("squares/px  x=%.4f y=%.4f" % (meta["squaresPerPxX"], meta["squaresPerPxY"]))


if __name__ == "__main__":
    main()
