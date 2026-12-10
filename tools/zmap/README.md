# zmap integration

We use [`hcbt/zmap`](https://github.com/hcbt/zmap) (AGPL-3.0-or-later) as the
isometric renderer. It is **referenced by pinned commit**, not vendored:

| | |
|---|---|
| Upstream | `https://github.com/hcbt/zmap` |
| Pinned commit | `bf21afc` |
| Licence | AGPL-3.0-or-later |

`tools/zmap/export.sh` clones and checks out that commit on first run, then
exports. `ZMAP_CACHE` overrides the checkout location (default `./.zmap`).

## Why zmap and not pzmap2dzi

zmap does not pre-render giant images. It exports **sprite atlases plus a
per-cell sprite stack**, and the browser draws the isometric map with WebGL2.
That is the whole reason it is viable here:

| | pzmap2dzi | zmap |
|---|---|---|
| Method | pre-rendered PNGs | atlas + cells, drawn in the browser |
| RAM | 32 GB | no such requirement |
| Disk | 500 GB | ~450 MB output |
| Time | hours–days | ~20 min on 4 cores |

No host in this estate has more than 15 GB RAM, so pzmap2dzi was never viable.

## Texture packs — verified requirements

The atlas is built from the game's own sprite packs. `atlaslib.PACK_SETS` lists
two alternative sets:

```python
1: ["JumboTrees1x.pack", "Tiles1x.floor.pack", "Tiles1x.pack", "Overlays1x.pack"]
2: ["JumboTrees2x.pack", "JumboTreesBigs2x.pack", "Tiles2x.floor.pack",
    "Tiles2x.pack", "Overlays2x.floor.pack", "Overlays2x.pack"]
```

**Only the 2x set matters for us.** `Atlas.__init__` calls `_backfill` (the 1x
path) only when `scale == 1`, so at `--scale 2` the 1x packs are never read. The
`1x` names in upstream's README describe the default-scale build, not a
requirement for a 2x export.

Measured on our install at `--scale 2`:

| | |
|---|---|
| Distinct sprite names the world uses | 25,957 |
| Resolvable from the packs we have | 25,945 |
| **Unresolved** | **19** (0.07%) |

So the missing `Overlays2x.floor.pack` (the only absent 2x pack) costs 19 sprite
names out of ~26,000. Not worth chasing.

Do **not** go looking for `JumboTrees1x.pack` etc. in a B42 client install — this
is the 2x era of the game and those packs are not shipped there. Only the 2x set
is needed.

## Build at --scale 1, not 2 (black map at high zoom)

**Symptom:** the map renders at low zoom and goes black once you zoom in.

**Cause:** `renderer.uploadAtlas` allocates the whole atlas as ONE
`gl.TEXTURE_2D_ARRAY` via a single `texImage3D`. At `--scale 2` our export was
65 pages of 2048x2048 RGBA8 = **1,040 MB** in one allocation, which most GPUs
will not grant. The overview is a separate 2D texture (~7 MB) and still drew, so
low zoom looked fine; `stream.ts` only enables sprites once
`zoom * gridWidth >= MIN_PIXELS_PER_GRID`, so the failure appeared exactly when
zooming in.

**Fix:** export at `--scale 1`:

| | --scale 2 | --scale 1 |
|---|---|---|
| sprite size | 128x256 (native) | 64x128 |
| atlas pages | 65 | **17** |
| texture array | 1,040 MB | **272 MB** |
| dropped sprite refs | 39 | 39 (of 470,852,184) |

272 MB is not a coincidence - it is the figure upstream documents for the whole
world, which is the budget the renderer is designed around.

A 1x build is possible from a 2x-only pack set: `Atlas.__init__` calls
`_backfill` whenever `scale == 1`, and `_backfill` loads the 2x packs with
`only_missing=True, shrink=2` - i.e. it halves them. With no 1x packs present
the primary load finds nothing, so every sprite arrives via backfill at 64x128.
The last export resolved 25,945 sprites with 25,910 of them backfilled this way.

`tools/zmap/export.sh` therefore defaults to scale 1 and says why.

## Only online players are drawn

`STALE_SECONDS = 20` in the overlay (and mirrored in `frontend/topdown`): a
snapshot whose `updated` timestamp is older than that is treated as "nobody
online", and nothing is drawn.

That is the real backstop, because a clean disconnect is only one of the ways a
player stops being online. A killed server process, a crashed JVM or a wiped
install all leave the last snapshot on disk still listing whoever was connected.
The heartbeat also writes on `Events.OnDisconnect`, which covers the ordinary
case promptly, but the client-side age check is what makes the map honest when
the server disappears.

With one or more players connected the tick rewrites every ~2 seconds, so a
genuine session is never stale; the timestamp can only go stale at times when
nothing should be drawn. This matters because `PauseEmpty=true` stops the ticks
entirely once the last player leaves, freezing whatever snapshot was last
written.

Clock skew in both directions is handled: a timestamp slightly in the future is
accepted, but one more than 60 seconds ahead is not trusted.

## Overlay coordinate space (markers drift as you zoom)

**Symptom:** a player marker sits correctly when zoomed into a building, but is
in the wrong place when zoomed out, as though it does not scale with the zoom.

**Cause:** the projection was right, the *container* was wrong. zmap's `#labels`
is `position: absolute; inset: 0` inside `#stage`, and `#stage` sits below the
toolbar. The overlay was mounted on `document.body`, whose origin is the top of
the page, so every marker was displaced upward by the toolbar height.

That is a fixed pixel offset, which reads as a scaling bug: at low zoom it is a
large fraction of the visible town, while at high zoom it is a few pixels inside
the building you are looking at.

**Fix:** mount the overlay into `canvas.parentElement` (`#stage`), so `inset: 0`
gives exactly the space `#labels` uses, and the arithmetic below produces the
same numbers zmap uses for its own POI labels:

```
x = (px - camera[0]) * zoom + width  / 2
y = (py - camera[1]) * zoom + height / 2
```

Do **not** append markers into `#labels`: zmap manages its children by index and
prunes `lastElementChild` down to the visible POI count, which deletes them.

## Verifying a data set without a browser

`tools/zmap/check_export.py <dir> [cells]` decodes cell files using the real
`ZMC2` layout and reports:

* atlas page count and the texture-array size, warning above ~512 MB
* bad cell magic
* sprite ids that fall outside the atlas (a mismatch would render blank)

On the shipped export: 17 pages / 272 MB, 4,065 cells, 0 bad magic, and 0 of
16.7 million sampled sprite ids outside the atlas.

## The 19 unresolved sprites, examined

Probing every pack we hold for the names `export.py` reported as unresolved:

* **No pack contains any of the 19 names exactly.**
* The *families* are mostly present under different indices:
  `floors_exterior_natural_01` and `rooftop_furniture` / `street_decoration_01`
  exist, just not at `.18`, `.41`, `.56`, `.57`, `.17`.
* `floors_overlay_wood_01_*` has **no prefix hits at all** — that whole family
  is absent, which is consistent with `Overlays2x.floor.pack` being the one
  missing 2x pack.

So the 19 split roughly as: ~10 wooden floor overlays that a missing base-game
pack would supply, and ~9 that look like index drift between zmap's expectations
and this game build (the sprites may have been renumbered or dropped upstream).

Practical effect: some indoor wooden floors may render without their overlay
texture. Everything else resolves.

### A tile-mod is not the answer

Workshop tilesets such as *TryHonesty's Tiles* are **collections of new tiles for
map makers**, not the base-game floor overlays. They also carry an explicit
all-rights-reserved licence ("Reuploads, edits, or redistributions are not
permitted without explicit permission"), so their textures could not be
extracted into a publicly served atlas even if they did contain the sprites.

If the missing floors matter, the fix is the real base-game
`Overlays2x.floor.pack` from a game install — not a workshop mod.

## Where the packs come from

They are game assets and are **not** committed here. Copy them from a client
install:

```
<Game Install>/media/texturepacks/    ->    ./texturepacks/
```

`.gitignore` excludes `*.pack` and `texturepacks/`. The tools in this repository
never need to know where the game lives — pass paths on the command line.


## Export

```bash
./tools/zmap/export.sh \
  "<game>/media/maps/Muldraugh, KY" \
  <repo>/texturepacks \
  <repo>/zmapout \
  2
```

Output (whole world, scale 2):

| Path | Size | Contents |
|---|---|---|
| `atlas/` | ~110 MB | WebP pages, 2048 px |
| `atlas.json` | | sprite table: id -> page, rect, offset |
| `cells/` | ~280 MB | `4,065` × `<x>_<y>.bin.gz` |
| `overview.png` | ~7 MB | 4992×4032 average-colour overview |
| `pois.json` | | searchable places |
| `meta.json` | | grid constants, cell bounds, layer range |

Verified: 4,065 cells, layers −17 to 30, `gridWidth` 64, `gridHeight` 32,
`layerHeight` 192, `cellSize` 256.

## Frontend build

```bash
docker run --rm -v <repo>/.zmap:/app -w /app oven/bun:1 \
  sh -c "bun install --silent && bun build web/src/main.ts web/src/cell.worker.ts \
         --outdir web/public/dist --target browser"
```

Produces `web/public/dist/main.js` and `cell.worker.js`. Serve `web/public/`
statically — `index.html` plus `dist/` plus the export under `data/`.

## Player overlay — the projection

Taken from `web/src/geometry.ts` and `web/src/main.ts`, not inferred:

```js
// world square -> isometric world pixels
squareToWorld(sx, sy) = [ (sx - sy) * meta.gridWidth, (sx + sy) * meta.gridHeight ]

// inverse
worldToSquare(px, py) = [ (px/gw + py/gh) / 2, (py/gh - px/gw) / 2 ]

// camera -> screen
screenX = (worldX - camera[0]) * zoom
screenY = (worldY - camera[1]) * zoom
```

`camera` and `zoom` are module-local inside `main.ts`, so an overlay that draws
in DOM space rather than into the WebGL canvas must have them exposed on
`window`. The pan/zoom handlers keep the world point under the cursor fixed,
which is the behaviour to preserve.
