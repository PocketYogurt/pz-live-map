# Mod folder layout (Build 42)

Build 42 will **not** load a mod whose `mod.info` and `media/` sit at the root of
the mod folder. That is the Build 41 layout, and on B42 the server simply
reports:

```
WARN : Mod at ZomboidFileSystem.loadModAndRequired> required mod "PZLiveMap" not found
```

and then never loads the mod - so no `players.json` is ever written and the map
stays empty. Nothing points at the real cause beyond that one `WARN` line.

B42 expects a split layout:

```
mod/PZLiveMap/
  common/                      # files shared by every game version
    media/lua/server/PZLiveMap_Server.lua
  42/                          # version folder - this is where mod.info lives
    mod.info
```

Confirmed against a working B42 workshop mod (which ships `common/` and a
`42.20/` folder containing its `mod.info`) and against the B42 modding docs.

## Installing on a live server

Copy the whole `mod/PZLiveMap` folder into the server's `Zomboid/mods/`
directory, so you end up with `Zomboid/mods/PZLiveMap/42/` and
`Zomboid/mods/PZLiveMap/common/`. Then list the mod ID in `Mods=`.

On AMP the server's mods directory is under the instance's steam app dir:

```
<instance>/project-zomboid/380870/Zomboid/mods/PZLiveMap/
```

A successful load logs:

```
[PZLiveMap] server mod loaded, heartbeat starting
```

and then, on the first snapshot after a player is online:

```
[PZLiveMap] first players.json write succeeded, 1 player(s) online
```
