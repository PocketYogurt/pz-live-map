# Isometric view

## What we ship

A **true isometric footprint** of the map, generated from the game's own art by
`tools/iso_tiles.py`:

```
isoX = scale * (cos45 * (x - y) + cos45 * H)
isoY = scale * 0.5 * cos45 * (x + y)
```

The map is rotated 45° and squashed vertically by half, so it reads as a
diamond. Markers are projected with the same transform, and the round trip
(world → iso pixel → world) is verified to 0.000 units at both image corners and
at live player coordinates.

**There is no "tilt" mode.** Tilting a flat image with a browser CSS transform
is not an isometric projection, and it puts the pointer geometry out of step
with what is drawn, so markers visibly land in the wrong place. It was removed
rather than papered over.

## Why we do not copy a third party's isometric tiles

Sites like `projectzomboidmap.com` render a lovely true isometric map, and it is
tempting to borrow its tile pyramid. We deliberately do not:

* The map artwork is **The Indie Stone's** — it ships inside the game. A third
  party rendering and hosting it is their arrangement with their own risk.
* Rehosting their derived tiles on our public map would be redistributing
  someone else's work. Free to view is not free to re-host.
* That site itself states it is *"not affiliated with, endorsed by, or
  connected to The Indie Stone."*

We render from the art we own, which sidesteps the question entirely.

## What this cannot do

`worldmap.png` is a **hand-painted top-down map**: no wall heights, no upper
floors. So this view is the true footprint — buildings are **not extruded**, and
floors/basements cannot be switched.

A genuine 3D isometric with building height needs rendering from world data
(`.lotpack` / `.lotheader` + textures). The open-source tool for that is
[`cff29546/pzmap2dzi`](https://github.com/cff29546/pzmap2dzi) (**MIT licensed**,
Python). Its documented requirements:

| Output | RAM | Disk |
|---|---|---|
| Top view only | 8 GB | 2 GB |
| **Isometric base map** | **32 GB** | **500 GB** (1 TB recommended) |

That is beyond most homelab hardware. So a true pre-rendered isometric map is a
hardware problem rather than a code one - which is exactly why this project
exports atlases and draws them in the browser instead.

Options if it becomes a requirement:

1. Rent a 32 GB / 500 GB instance for a few hours, run the render, copy the
   Deep Zoom output back. Cost is a few pounds and needs no permanent hardware.
2. Accept the footprint view.
3. Build our own extruder against the lotpack data — weeks, not hours, and
   re-implements what pzmap2dzi already does.

## Testing the projection without a player

The page accepts a synthetic marker so projection changes can be verified
without anyone being in game:

```
https://map.example.com/?view=iso&px=11416&py=6839
```

`px`/`py` are world squares and the marker is drawn in amber, labelled
`test <x>,<y>`. The top-down calibration overrides `sx`, `sy`, `ox`, `oy` work at
the same time.

## File layout

```
/tiles/<z>/<x>/<y>.jpg        top down
/tiles/iso/<z>/<x>/<y>.jpg    isometric footprint
/tiles/iso/meta.json          projection constants read by the frontend
```

Nesting under the existing `tiles_dir` means the Go server serves both through
its one file server — no code change, no restart.
