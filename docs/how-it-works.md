# How it works

## Why three pieces

Zomboid's Lua sandbox (Kahlua) offers no network sockets. A mod therefore cannot
serve HTTP, and no amount of Lua will change that. So the work is split:

```
  ┌──────────────────────────────┐
  │ Project Zomboid server       │
  │                              │
  │  PZLiveMap_Server.lua        │   server-side game Lua, not a mod
  │    Events.OnTick ──────┐     │
  │    Events.OnDisconnect │     │
  │    Events.OnClientCommand    │
  │    Events.OnServerStarted    │
  │                        ▼     │
  │   Zomboid/Lua/players.json   │   rewritten about every 2 seconds
  └────────────────┬─────────────┘
                   │  filesystem, same host
                   ▼
  ┌──────────────────────────────┐
  │ pz-livemap  (Go, static)     │
  │   /api/players  ─► players.json
  │   /api/health
  │   /zmap/        ─► isometric viewer
  │   /topdown/     ─► top-down viewer
  │   /<data>/...   ─► tiles, atlas, cells
  └────────────────┬─────────────┘
                   │  HTTP
                   ▼
  ┌──────────────────────────────┐
  │ Browser                      │
  │   isometric (WebGL2) + overlay
  │   top down  (Leaflet)        │
  └──────────────────────────────┘
```

One file, one small reader, one browser tab. Nothing is exposed from the game
process itself, and the web server can be restarted without touching the game.

## The heartbeat

`mod/PZLiveMap/common/media/lua/server/PZLiveMap_Server.lua` writes:

```json
{"updated":1796919607,"players":[
  {"username":"Survivor","x":11416.33,"y":6839.51,"z":0,"heading":0}
]}
```

Four things it deliberately does:

* **Wall-clock throttling**, not tick counting. `os.time()` deltas mean the write
  rate does not depend on the tick rate.
* **Writes on `Events.OnServerStarted`** as well as on tick, so the file always
  exists and a viewer can tell "nobody online" from "mod not running".
* **Writes on `Events.OnDisconnect`**, so a player leaving is reflected
  immediately rather than waiting for the next tick.
* **Per-field defensive encoding.** Every accessor is wrapped in `pcall`, and
  quotes/backslashes are escaped, so one odd entity cannot stop a write.

Reads are rebuilt from `getOnlinePlayers()` every time, which is authoritative —
the disconnect event's argument is ignored rather than trusted.

## Who counts as online

Two independent rules, because one is not enough:

1. The heartbeat only publishes players who are in `getOnlinePlayers()`, are
   alive, and have not hidden themselves.
2. **The client ignores a snapshot older than 20 seconds.**

The second rule is the important one. A clean disconnect is only one of the ways a
player stops being online: a killed process, a crashed JVM or a wiped install all
leave the last snapshot on disk still listing whoever was connected. With
`PauseEmpty=true`, the world pauses — and the ticks stop — as soon as the last
player leaves, so nothing overwrites that final snapshot.

Twenty seconds is sound rather than arbitrary: while anyone is connected the
heartbeat rewrites every ~2 seconds, so a genuine session is never stale. A
timestamp in the future by more than a minute is also rejected, since that means
the clocks disagree and freshness cannot be judged.

## The web server

Stdlib-only Go, a few hundred lines. It reads `players.json` on each request
rather than caching, which means no cache-invalidation logic and no state to get
wrong. If the file is missing it returns an empty player list with HTTP 200, so a
starting server shows an empty map rather than an error.

## The two viewers

They are separate applications with different rendering engines, so they live in
their own documents and the shell crossfades between them:

| | Engine | Data |
|---|---|---|
| Isometric | WebGL2, instanced cells | sprite atlas + per-cell stacks |
| Top down | Leaflet, raster tiles | JPEG pyramid |

Keeping them in separate documents is what stops their globals, key handlers and
frame loops from fighting. The shell only animates two stacked elements.

## Data volumes

For the whole of Knox Country:

| | |
|---|---|
| Isometric data | ~350 MB (17 atlas pages, 4,065 cells) |
| Top-down tiles | ~26 MB |
| `players.json` | a few hundred bytes |
