# Projection: from world squares to a pixel on screen

Marker placement is the part that silently goes wrong on these projects — a map
that looks perfect with no players on it can have every dot in the wrong place.
This records exactly how world coordinates reach the screen, so the arithmetic can
be checked rather than guessed.

## 1. World squares

The heartbeat reports a player's position in **world squares** (`x`, `y`), the
same numbers the game uses internally. `z` is the floor: `0` is ground level,
positive is upstairs, negative is basement.

## 2. Squares to isometric world pixels

The renderer's own transform:

```js
worldX = (sx - sy) * gridWidth      // gridWidth  = 32 at build scale 1
worldY = (sx + sy) * gridHeight     // gridHeight = 16
```

and the inverse, used when converting a screen position back to a square:

```js
worldToSquare(px, py) {
  const gx = px / gridWidth;
  const gy = py / gridHeight;
  return [(gx + gy) / 2, (gy - gx) / 2];
}
```

`gridWidth` and `gridHeight` come from the generated `meta.json` — 64/32 at scale
2, 32/16 at scale 1. **Read them from the data, do not hardcode them**, or the
markers will be right at one build scale and wrong at the other.

## 3. World pixels to screen pixels

The camera transform:

```js
screenX = (worldX - camera[0]) * zoom + width  / 2;
screenY = (worldY - camera[1]) * zoom + height / 2;
```

The camera is centred on the canvas, hence the halves.

## 4. The container has to match, or it looks like a scaling bug

This is the subtle one, and it produced a genuine "the marker doesn't scale with
the zoom" bug report.

The renderer's own label layer is `position: absolute; inset: 0` **inside the
map's stage element**, which sits below a toolbar. An overlay mounted on
`document.body` instead starts at the top of the page, so every marker is
displaced upward by the toolbar height.

That offset is a *fixed number of pixels*, which reads as a scaling problem: at low
zoom it is a large fraction of the visible town, and at high zoom it is a few
pixels you never notice. The fix is to mount the overlay into the canvas's own
parent so `inset: 0` gives exactly the space the renderer uses:

```js
var host = canvas.parentElement;   // the stage, not document.body
```

If you write your own overlay, also avoid appending into the renderer's existing
label container: it manages its children **by index** and prunes from the end,
which will delete your markers.

## 5. Top-down projection

A separate, simpler transform. The top-down view is a raster image of the whole
world, so:

```js
px = x / squaresPerPxX + offsetX;
py = y / squaresPerPxY + offsetY;
```

`squaresPerPxX` and `squaresPerPxY` differ (1.9511 vs 1.9399 for a 78×63 cell world
at 256 squares per cell) because the source image is not scaled isotropically.
Using one value for both is about 2.4% wrong — invisible near the origin, a couple
of hundred pixels out at the far side of the map.

Both values, and the offsets, are written to `meta.json` by the tile slicer, so the
front end never hardcodes them.

## Checking your own numbers

The top-down page accepts overrides while calibrating, and reports the raw world
position of both the player and the cursor:

```
/?sx=1.9511&sy=1.9399&ox=0&oy=0
```

To measure an offset: stand somewhere unmistakable, note the player's world
coordinates in the HUD, hover the map over where you actually are, and compare.

```
offsetPx = (playerX - cursorX) / squaresPerPxX
```

Note that a screenshot of the in-game map screen is not a good reference — that
view can be rotated and pitched, so comparing screenshots across angles is
misleading. Use the numbers.
