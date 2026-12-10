#!/bin/bash
# Install the PZ Live Map heartbeat as SERVER-SIDE base game Lua.
#
# Why not a mod: Project Zomboid has no "server-side only" mod flag. Anything in
# a server's Mods= list is validated on the client, and a mod with no WorkshopID
# can never satisfy that check - clients get
#   Mod "PZ Live Map" is not installed [ModID: PZLiveMap, WorkshopID: ]
# and cannot join. The backslash prefix in Mods= is B42 list syntax, not a
# server-only marker.
#
# The heartbeat contains no client code, so it is installed into the dedicated
# server's own server-Lua directory, which the game loads as base game code with
# no mod entry and nothing for clients to download:
#
#   <game>/media/lua/server/PZLiveMap_Server.lua
#
# TRADE-OFF: a Steam update or "validate files" overwrites the game install, so
# re-run this script after any update. It is idempotent.
#
# Usage:
#   ./scripts/install-heartbeat.sh /path/to/project-zomboid/380870
#   AMP example:
#   ./scripts/install-heartbeat.sh \
#     /path/to/instances/MyInstance/project-zomboid/380870
set -euo pipefail

GAME="${1:?usage: install-heartbeat.sh <path to .../project-zomboid/380870>}"
HERE="$(cd "$(dirname "$0")" && pwd)"
SRC="$HERE/../mod/PZLiveMap/common/media/lua/server/PZLiveMap_Server.lua"
DST_DIR="$GAME/media/lua/server"
DST="$DST_DIR/PZLiveMap_Server.lua"

[ -f "$SRC" ] || { echo "source not found: $SRC" >&2; exit 1; }
[ -d "$DST_DIR" ] || { echo "not a PZ install (no media/lua/server): $GAME" >&2; exit 1; }

install -m 0644 "$SRC" "$DST"
echo "installed heartbeat -> $DST"

# If the game runs as a non-root user, match ownership of the directory.
OWNER="$(stat -c '%u:%g' "$DST_DIR")"
if [ "$(id -u)" = "0" ]; then
  chown "$OWNER" "$DST"
  echo "ownership set to $OWNER"
fi

echo
echo "The server must also NOT list PZLiveMap in Mods=. Remove it from"
echo "servertest.ini (or AMP's App.AppSettings) if present, then restart."
