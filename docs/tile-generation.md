# Tile generation

Not yet scripted — this is next once we've seen real output. Planned
approach:

1. Render your server's actual map data (not vanilla Knox County, so it
   reflects any map mods you run) using
   [pz-mapmap](https://github.com/blind-coder/pz-mapmap) against your
   server's `.lotpack`/`.lotheader` files and texture packs.
2. Slice the resulting PNGs into a `{z}/{x}/{y}.png` tile pyramid under
   `tiles/`.
3. Update `worldToLatLng()` in `frontend/index.html` with the actual
   pixel scale/origin from step 2.

A proper slicing script will land here once we've generated a first
real tile set and can see the exact output shape and coordinate system.
Heads up: a full-map render can run into hundreds of GB — render only
explored cells, or a coarser divider, unless you actually want the
whole map.
