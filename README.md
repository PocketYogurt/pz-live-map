<div align="center">

# PZ Live Map

**A live, self-hosted web map for Project Zomboid dedicated servers.**

True isometric render with floor switching · printed top-down map · live player markers

Players install nothing.

</div>

![Isometric view](docs/screenshots/isometric.png)

<details>
<summary>Top-down view</summary>

![Top down view](docs/screenshots/topdown.png)

</details>

---

## What it does

Two views of the same world, switchable from one page:

| View | What you get |
|---|---|
| **Isometric** *(default)* | The game's own sprites drawn in WebGL — buildings extruded, every floor from basement −17 to roof 30, with a cutaway slider |
| **Top down** | The printed Knox Country map, for orientation and street names |

Over the top of both: **a marker per connected survivor**, updating about every
two seconds, with a heading arrow. A marker disappears when that player
disconnects.

Players **do not install anything**. There is no client mod for the map itself.

## Requirements

* A Project **Zomboid Build 42** dedicated server (Linux or Windows).
* The **texture packs from a client install** — dedicated servers do not ship
  sprites. Copying one folder is the only "hard" step.
* Go 1.22+ to build the web server (one static binary, no runtime deps).
* Python 3.11+ with Pillow and numpy to build map data — container recipes are
  in the install guide, so nothing needs installing on the host.

## Quick start

```bash
# 1. Install the heartbeat into the game's server-Lua folder
./scripts/install-heartbeat.sh /path/to/project-zomboid/380870

# 2. Build the isometric map data from your own game files (~20 min)
./tools/zmap/export.sh <world-dir> <texturepacks-dir> <data-dir>

# 3. Slice the top-down tiles from the printed map
python tools/slice_tiles.py --src "<game>/media/maps/Muldraugh, KY/worldmap.png" --out tiles

# 4. Build and run the web server
cd server && ./build.sh && ./dist/pz-livemap -config config.json
```

Full walkthrough, including the texture packs and a reverse proxy:
**[INSTALL.md](INSTALL.md)**

## How it works

Project Zomboid's Lua sandbox has no network sockets, so a mod cannot serve HTTP.
The work is split three ways:

```
server-side Lua heartbeat  ──writes──▶  players.json  ──reads──▶  Go web server  ──▶  browser
```

| Piece | Role | Needs a client install? |
|---|---|---|
| `mod/PZLiveMap` | writes player positions to a JSON file ~2s | no — it is server Lua |
| `server/` | serves that JSON, the map data and the UI | — |
| `frontend/` | the two viewers and the switching shell | no |

The heartbeat is installed as **base-game server Lua**, not as a Workshop mod.
That is deliberate — anything in a server's `Mods=` list is validated on the
client, and a mod with no Workshop ID makes the client refuse the join. It is also
why the map needs nothing installed.

See [docs/how-it-works.md](docs/how-it-works.md) for the data flow.

## Hiding from the map

Players can opt out of the map with two chat commands:

```
/hide         stop showing me on the map
/unhide       show me again
```

This is the **one part that needs a client mod**, because the server cannot see
chat — every chat event PZ exposes to Lua is client-side. `mod/PZLiveMapClient`
intercepts the message before it is broadcast and forwards it as a client
command. It carries no server code, so it is harmless to leave enabled anywhere.

It is published on the Steam Workshop as **PZ Live Map - Hide**.

Choices persist in `Zomboid/Lua/pzlivemap_hidden.txt`. Full explanation:
[docs/hiding.md](docs/hiding.md).

## Choosing who can see the map

The map has **no authentication of its own** — gate it at your reverse proxy if it
should not be public.

Worth deciding deliberately: the in-game setting `MapRemotePlayerVisibility`
defaults to *hidden*, so a public live map shows positions the game itself hides.
On a PvP server that is a real advantage to whoever is looking. An admin-only gate
is the usual answer.

## Documentation

| Document | |
|---|---|
| [INSTALL.md](INSTALL.md) | end-to-end setup |
| [docs/how-it-works.md](docs/how-it-works.md) | architecture and data flow |
| [docs/projection.md](docs/projection.md) | world squares → isometric → screen, and the two traps |
| [docs/isometric.md](docs/isometric.md) | building the isometric data |
| [docs/tile-generation.md](docs/tile-generation.md) | top-down tiles |
| [docs/server-side-only.md](docs/server-side-only.md) | why the heartbeat is not a Workshop mod |
| [docs/build-42-layout.md](docs/build-42-layout.md) | B42 mod layout, and its silent failure |
| [docs/hiding.md](docs/hiding.md) | `/hide` and `/unhide` end to end |
| [docs/workshop-publishing.md](docs/workshop-publishing.md) | publishing the client mod |

## Troubleshooting

| Symptom | Cause |
|---|---|
| **Black map when zoomed in** | Atlas too large for one GPU texture. Build at scale 1 and check `tools/zmap/check_export.py` reports ~272 MB |
| **Players cannot join, `Mod ... is not installed`** | The heartbeat is in `Mods=`. Remove it — it is server Lua, not a mod |
| **Map shows nobody while players are online** | Heartbeat missing — a Steam update wipes the game folder. Re-run step 1 |
| **Markers misplaced, worse when zoomed out** | Overlay is not mounted in the map's own container. See [docs/projection.md](docs/projection.md) |
| **Map entirely empty** | `tiles_dir` wrong, or the isometric export is missing |

## Licence

MIT — see [LICENSE](LICENSE).

The isometric renderer is [zmap](https://github.com/hcbt/zmap), AGPL-3.0-or-later,
fetched by pinned commit at build time and modified only by the overlay patch in
`tools/zmap/`.

Project Zomboid and its assets belong to The Indie Stone. **None are
redistributed here** — the tools read only from files you already own.
