# Publishing as a Workshop mod

Short answer: **yes, Steam Workshop is the right channel**, and it is also what
makes the mod painless for players. But the order of operations matters — doing it
in the wrong order locks everyone out of the server.

## Why Workshop is the right answer

Earlier in this project we hit a hard failure: a mod listed in `Mods=` with **no
Workshop ID** makes the client refuse to join:

```
Mod "PZ Live Map" is not installed [ModID: PZLiveMapClient, WorkshopID: ]
```

The client cannot satisfy the check because there is nothing for it to download.
That is exactly why the *heartbeat* is installed as base-game server Lua rather
than as a mod.

A published Workshop mod is the opposite: it **has** an ID, so `WorkshopItems=`
tells the client "download this" and the check passes automatically. Players see
the normal Steam download when they connect. Nothing manual.

So Workshop does not just distribute the mod — it removes the failure mode that
forced us into the server-Lua workaround in the first place.

## The sequencing rule

> **Publish first, list second.**

Never put the mod in `Mods=` before it has a Workshop ID. Until it does, every
player is refused at the connect screen. The safe order is:

1. Publish the mod to the Workshop (operator's Steam account).
2. Copy the resulting numeric ID.
3. *Then* add two lines to the server config.

Until step 3 the server is untouched and nobody is affected. The server-side
receiver can be deployed at any time — it simply never receives a command until
clients have the mod.

## What to upload

The repo already has it:

```
mod/PZLiveMapClient/
  42/
    mod.info          id, name, description, poster
    poster.png        512x512
  common/
    media/lua/client/
      PZLiveMapClient.lua
```

That is the Build 42 layout: shared code in `common/`, `mod.info` inside a version
folder. Getting this wrong is the failure described in
[build-42-layout.md](build-42-layout.md) — the mod simply will not be detected.

`mod.info` currently reads:

```
name=PZ Live Map - Hide
id=PZLiveMapClient
description=Adds /hide and /unhide to chat so you can choose whether you appear
 on the PZ Live Map. Optional: the map works without this, you simply cannot hide.
poster=poster.png
```

The `id` is what goes in `Mods=`. It is unrelated to the Workshop ID.

## How to publish

Workshop uploading needs a Steam account that **owns Project Zomboid**, so this
step has to be run by you, not from the server.

### Option 1 — the in-game uploader (simplest)

1. Copy `mod/PZLiveMapClient` into your client's
   `%USERPROFILE%/Zomboid/mods/` (Windows) or `~/Zomboid/mods/` (Linux/macOS).
2. Launch Project Zomboid → **Mods** → select *PZ Live Map - Hide* → **More** →
   **Publish to Workshop**.
3. Title, description and the poster come from `mod.info`.
4. Accept → Steam uploads it and gives the item a numeric ID.

### Option 2 — `steamcmd` (repeatable, scriptable)

Useful for CI or if you publish repeatedly. You need a `workshop_build.vdf`:

```
"workshopitem"
{
    "appid"           "108600"
    "publishedfileid" "0"                 // 0 creates a new item
    "contentfolder"   "/path/to/PZLiveMapClient"
    "previewfile"     "/path/to/poster.png"
    "visibility"      "0"                 // 0 public, 1 friends, 2 private
    "title"           "PZ Live Map - Hide"
    "descriptionfile" "/path/to/description.txt"
}
```

```bash
steamcmd +login <your_account> +workshop_build_item /path/to/workshop_build.vdf +quit
```

The item ID is printed at the end, and is also in the Workshop URL:
`steamcommunity.com/sharedfiles/filedetails/?id=<THAT NUMBER>`.

> `steamcmd` requires the account to own the game and to pass Steam Guard, so the
> first login has to be interactive. This cannot be run from a headless server
> without those credentials.

## After publishing: two lines

Once you have the ID, add both entries to the server's `servertest.ini`:

```ini
WorkshopItems=3803984183;3839386402;<NEW_ID>
Mods=ProjectALifeNPCs;ProjectALifeTeamVoices;PZLiveMapClient
```

Both are semicolon-separated. `WorkshopItems` makes the client download it;
`Mods` makes it load. The mod must be in **both** — `WorkshopItems` alone
downloads without enabling, `Mods` alone fails the lookup.

On AMP the same two lines live in the instance's `App.AppSettings`, which is
authoritative — AMP regenerates `servertest.ini` from it on start, so editing the
ini alone is lost on the next boot.

Then restart the server.

## Once it is listed, it is mandatory

That is the trade-off and it is worth being explicit about:

| | Before | After |
|---|---|---|
| Map works | yes | yes |
| Players download | nothing | ~50 KB, automatically |
| `/hide` works | no | yes |
| Client refused if missing | n/a | never — Steam supplies it |

A tiny automatic download is a much better trade than a mod that half the players
have. It also means the feature is either on for everyone or off for everyone,
which is easier to explain and to support.

If you genuinely want it optional, do **not** list it in `Mods=` and let players
subscribe voluntarily — but PZ validates the mod list in both directions, so an
unlisted client mod may itself trigger a mismatch. That path is untested here; the
listed path is the one that is known to work.


## Verifying

Server log after a client connects:

```
[PZLiveMap] client command handler loaded (/hide and /unhide)     <- client side
[PZLiveMap] <name> is now hidden on the map                        <- server side
```

In game, typing `/hide` shows a private confirmation through `HUDMessage` — it is
never broadcast to other players. The server confirms what it actually stored, and
the snapshot is rewritten immediately so the marker disappears at once rather than
on the next tick.

On disk, choices persist across restarts in:

```
<instance>/Zomboid/Lua/pzlivemap_hidden.txt      one username per line
```

Delete that file to un-hide everyone.

## Updating a published mod later

Bump the version in `mod.info` if you want it visible, copy the new folder into
your client's mods directory, and publish again with the **same**
`publishedfileid` (not `0`). Steam updates the existing item; the ID in
`WorkshopItems` never changes, so the server config needs no edit.

## Licence and content

The mod ships only our own Lua and a poster composed from our own screenshot. It
contains no Project Zomboid assets, so there is nothing to license-gate. State in
the Workshop description that it is optional-with-consequences only if you keep the
map public: a public map plus `/hide` is a player privacy feature, which is a much
friendlier framing than "we can see where you are".
