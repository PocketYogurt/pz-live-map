# Installation

End-to-end setup on a Linux dedicated server. Windows notes are called out where
they differ. Paths use `/srv/pz` for the game and `/srv/pzmap` for this project —
change them freely, they only have to agree with `config.json`.

Roughly 30–45 minutes, most of it waiting for map data to build.

---

## 0. Layout

```
/srv/pz/project-zomboid/380870/   the game (given)
/srv/pzmap/
  bin/pz-livemap                  web server binary
  config.json
  texturepacks/                   copied from a client install (step 1)
  data/
    tiles/                        top-down tiles   -> served at /tiles/
  frontend/                       served at /
    index.html                    view shell, isometric by default
    topdown/index.html            top-down view
    vendor/                       Leaflet
    zmap/                         isometric view
      index.html, overlay.js, dist/
      data/                       isometric export
```

---

## 1. Get the texture packs

**The dedicated server does not ship sprite textures.** It has the world data and
the printed map, but not the sprites the isometric render needs. Copy
`media/texturepacks/` from a **client install** — any machine with PZ installed
through Steam:

```
<Game Install>/media/texturepacks/*.pack   ->   /srv/pzmap/texturepacks/
```

You want the `2x` packs:

```
JumboTrees2x.pack        Tiles2x.pack          Overlays2x.pack
JumboTreesBigs2x.pack    Tiles2x.floor.pack    Overlays2x.floor.pack
```

These are your own game files. Do not commit them — `.gitignore` excludes `*.pack`.

> **On pack sets.** The exporter lists two alternative sets, `1x` and `2x`. Only
> the 2x set matters here. At our build scale the 1x packs are never read, and
> `JumboTrees1x.pack` is not present in a B42 install — if you go looking for it
> you will not find it, and you do not need it.

---

## 2. Install the heartbeat into the game

The heartbeat is **server-side Lua inside the game folder**, not a Workshop mod.

```bash
./scripts/install-heartbeat.sh /srv/pz/project-zomboid/380870
```

One file goes to `<game>/media/lua/server/PZLiveMap_Server.lua`. Then make sure the
server is **not** also listing it as a mod — `PZLiveMap` must not appear in `Mods=`
in `servertest.ini`.

Restart the server. You should see:

```
[PZLiveMap] server mod loaded, heartbeat starting
[PZLiveMap] first players.json write succeeded, 0 player(s) online
```

The data file is `<instance>/Zomboid/Lua/players.json`.

> **This lives in the game install, so a Steam update or "validate files" wipes
> it.** Re-run the script after any update. Symptom of a wiped install: the map
> shows nobody while players are online.

> **Why not a mod?** Anything in `Mods=` is validated on the client, and a mod
> with no Workshop ID can never satisfy that check — players are refused with
> `Mod "PZ Live Map" is not installed`. Full explanation in
> [docs/server-side-only.md](docs/server-side-only.md).

---

## 3. Build the isometric map data

This exports sprite atlases and per-cell sprite stacks; the browser draws them.
That is what makes it fit on ordinary hardware — a pre-rendered isometric set needs
tens of gigabytes, this needs a few hundred megabytes.

```bash
./tools/zmap/export.sh \
  "/srv/pz/project-zomboid/380870/media/maps/Muldraugh, KY" \
  /srv/pzmap/texturepacks \
  /srv/pzmap/frontend/zmap/data
```

Expect **15–25 minutes for the whole world** on 4 cores. The script runs the
exporter in a `python:3.13-slim` container, so you do not need Pillow or numpy on
the host, and it pins the upstream `zmap` commit for reproducibility.

Verify the output before serving it:

```bash
python tools/zmap/check_export.py /srv/pzmap/frontend/zmap/data
```

```
pages            : 17
texture array    : 272 MB
  within the budget zmap is designed around
ids outside atlas : 0 (0 = every referenced sprite exists)
```

> **Use scale 1** (the default). At double resolution the atlas becomes a single
> ~1 GB GPU texture, which most cards refuse to allocate — the map then draws at
> low zoom and goes **black when you zoom in**.

---

## 4. Generate the top-down tiles

The top-down view uses the printed map the game already ships, sliced into a tile
pyramid.

```bash
python tools/slice_tiles.py \
  --src "/srv/pz/project-zomboid/380870/media/maps/Muldraugh, KY/worldmap.png" \
  --out /srv/pzmap/data/tiles
```

Needs Pillow and numpy. On a bare host, use a container:

```bash
docker run --rm \
  -v "/srv/pz/project-zomboid/380870/media/maps/Muldraugh, KY":/src:ro \
  -v /srv/pzmap/data:/out \
  -v "$PWD/tools":/tools:ro \
  python:3.13-slim \
  sh -c "pip install --quiet Pillow && python /tools/slice_tiles.py \
         --src /src/worldmap.png --out /out/tiles"
```

Produces ~1,800 JPEG tiles plus a `meta.json` describing the projection.

---

## 5. Build and configure the web server

```bash
cd server && ./build.sh          # or: go build -o dist/pz-livemap .
```

Copy `config.example.json` to `/srv/pzmap/config.json` and set the four paths:

```json
{
  "listen_addr": "127.0.0.1:8091",
  "players_json": "/srv/pz/project-zomboid/380870/Zomboid/Lua/players.json",
  "tiles_dir": "/srv/pzmap/data/tiles",
  "frontend_dir": "/srv/pzmap/frontend"
}
```

The two roots do different jobs:

| Config key | Served at | Contains |
|---|---|---|
| `tiles_dir` | `/tiles/` | the top-down tile pyramid and its `meta.json` |
| `frontend_dir` | `/` | the viewer, including `zmap/data/` for the isometric export |

Then place zmap's built public files in `frontend/zmap/`:

```bash
cp -r <zmap>/web/public/index.html <zmap>/web/public/favicon.svg \
      <zmap>/web/public/dist /srv/pzmap/frontend/zmap/
cp tools/zmap/overlay/overlay.js /srv/pzmap/frontend/zmap/
```

Run it:

```bash
./bin/pz-livemap -config /srv/pzmap/config.json
```

```
pz-livemap starting
  listen:       127.0.0.1:8091
  players.json: /srv/pz/.../Zomboid/Lua/players.json
  tiles dir:    /srv/pzmap/data/tiles
  frontend dir: /srv/pzmap/frontend
serving on http://127.0.0.1:8091
```

---

## 6. Put it behind your reverse proxy

Bind `listen_addr` to loopback (as above) and proxy to it.

Caddy:

```caddy
map.example.com {
    reverse_proxy 127.0.0.1:8091
}
```

nginx:

```nginx
location / {
    proxy_pass http://127.0.0.1:8091;
    proxy_set_header Host $host;
    proxy_set_header X-Real-IP $remote_addr;
}
```

Caddy issues TLS certificates automatically. Because the viewer polls every two
seconds, add `Cache-Control: no-store` on `/api/*` if your proxy caches by default.

The server has **no authentication** — if the map should not be public, gate it
here.

---

## 7. Start on boot

systemd:

```ini
# /etc/systemd/system/pzmap.service
[Unit]
Description=PZ Live Map
After=network-online.target

[Service]
Type=simple
User=pzmap
WorkingDirectory=/srv/pzmap
ExecStart=/srv/pzmap/bin/pz-livemap -config /srv/pzmap/config.json
Restart=always
RestartSec=5

[Install]
WantedBy=multi-user.target
```

```bash
sudo systemctl enable --now pzmap
```

Or cron, if systemd is unavailable:

```
@reboot sleep 30 && /srv/pzmap/start.sh >> /srv/pzmap/start.log 2>&1
```

---

## 8. Check it works

```bash
curl http://127.0.0.1:8091/api/health
# {"ok":true,"players_file_found":true}

curl http://127.0.0.1:8091/api/players
# {"updated":1796919607,"players":[]}
```

Then join the server. Within a couple of seconds:

* `players.json` gains an entry,
* `/api/players` returns it,
* a marker appears on both views.

A marker disappears when the player leaves. A marker drawn **dimmed** means the
player is online but on a different floor from the one you are viewing.

---

## Optional: `/hide` and `/unhide`

Lets players opt out of the map. This is the one part needing a client mod.

1. Publish or subscribe to **PZ Live Map - Hide** on the Steam Workshop.
2. Add it to **both** server config lines:

```ini
WorkshopItems=<existing>;<workshop id>
Mods=<existing>;PZLiveMapClient
```

Both are needed: `WorkshopItems` makes the client download it, `Mods` makes it
load. The server-side receiver is already in the heartbeat, so nothing else to
install.

> Publish **before** listing. A mod in `Mods=` with no Workshop ID makes every
> client refuse the join. See
> [docs/workshop-publishing.md](docs/workshop-publishing.md).

---

## Updating

1. Stop the map server.
2. Replace the binary and `frontend/`.
3. If the game was updated: re-run `scripts/install-heartbeat.sh` and rebuild the
   map data (step 3) — new sprites need a new atlas.

---

## Troubleshooting

| Symptom | Cause |
|---|---|
| Map draws, **black when zoomed in** | Atlas too large for one GPU texture. Rebuild at scale 1 and check `check_export.py` reports ~272 MB |
| Players refused, `Mod ... is not installed` | The heartbeat is in `Mods=`. Remove it — it is server Lua, not a mod |
| Map shows nobody while players are online | Heartbeat missing — usually a Steam update wiped `media/lua/server/`. Re-run step 2 |
| Markers misplaced, worse when zoomed out | Overlay not mounted in the map's own container, or stale projection constants. See [docs/projection.md](docs/projection.md) |
| Map empty, no tiles | `tiles_dir` wrong, or the isometric export is missing from `frontend/zmap/data` |
| `[PZLiveMap] getFileWriter returned nil` | The server cannot write `Zomboid/Lua/`. Check ownership of the game folder |
