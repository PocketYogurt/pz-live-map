# Why this is not a Workshop mod (and clients download nothing)

The heartbeat contains **no client code** — it only writes `players.json` on the
server. It should therefore never appear in a server's `Mods=` list.

## The symptom

Putting it there makes clients fail to join:

```
Mod "PZ Live Map" is not installed [ModID: PZLiveMap, WorkshopID: ]
```

## Why

Project Zomboid has **no "server-side only" flag** for mods. Every entry in
`Mods=` is validated on the client, and a mod with no Workshop ID can never
satisfy that check, so there is nothing the client could download even if it
tried.

The backslash prefix (`Mods=\ModName`) is **B42 list syntax, not a server-only
marker**. Adding or removing it changes nothing about client validation — this
was tested on a live B42 server: with `\PZLiveMap` present the client still
demanded the mod.

## The fix

Install the heartbeat as **base game server Lua** instead:

```
<game>/media/lua/server/PZLiveMap_Server.lua
```

The dedicated server loads every `.lua` in that directory as part of the base
game, so the code runs with no mod entry, no Workshop ID and nothing for clients
to download.

```bash
./scripts/install-heartbeat.sh /path/to/project-zomboid/380870
```

Then ensure `PZLiveMap` is **absent** from `Mods=` and restart.

## Trade-off

`media/lua/server/` belongs to the game install, not to the save. A Steam
update or "validate files" will overwrite it, and the heartbeat will silently
stop. Re-run `install-heartbeat.sh` after any update. The script is idempotent.

A symptom of a wiped install: `players.json` stops advancing and the map shows
no players even with people online. Check the server log for
`[PZLiveMap] server mod loaded, heartbeat starting`.

## Where the data lands

`getFileWriter("players.json", ...)` resolves relative to the Zomboid/Lua
directory and **cannot create subdirectories**, so the file is always:

```
<instance>/Zomboid/Lua/players.json
```

Point the web server's `players_json` config at that path.
