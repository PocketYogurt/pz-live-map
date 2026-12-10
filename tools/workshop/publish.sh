#!/bin/bash
# Publish or update the PZ Live Map client mod on the Steam Workshop.
#
# Requires a Steam account that OWNS Project Zomboid (app 108600). The first run
# must be interactive because Steam Guard will ask for a code; after that the
# session is cached and later runs are unattended.
#
# Usage:
#   ./publish.sh --create                     create a new Workshop item
#   ./publish.sh --id 123456789 --notes "..." update an existing item
#
# Environment:
#   STEAM_USER   account name to log in as (required)
#   STEAMCMD     path to steamcmd.sh (default: steamcmd on PATH)
#   WORKSHOP_DIR repo-relative mod folder (default: mod/PZLiveMapClient)
#
# The mod folder passed to Steam is the mod root (the directory containing
# `42/` and `common/`), NOT the version folder.
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(cd "$HERE/../.." && pwd)"

WORKSHOP_DIR="${WORKSHOP_DIR:-$REPO/mod/PZLiveMapClient}"
STEAMCMD="${STEAMCMD:-steamcmd}"
STEAM_USER="${STEAM_USER:-}"

CREATE=0
ITEM_ID="0"
CHANGENOTE=""

while [ $# -gt 0 ]; do
  case "$1" in
    --create)  CREATE=1; shift ;;
    --id)      ITEM_ID="${2:?--id needs a value}"; shift 2 ;;
    --notes)   CHANGENOTE="${2:?--notes needs a value}"; shift 2 ;;
    *) echo "unknown argument: $1" >&2; exit 2 ;;
  esac
done

if [ -z "$STEAM_USER" ]; then
  echo "set STEAM_USER to the Steam account that owns Project Zomboid" >&2
  exit 2
fi

if [ "$CREATE" -eq 0 ] && [ "$ITEM_ID" = "0" ]; then
  echo "use --create for a new item, or --id <publishedfileid> to update one" >&2
  exit 2
fi

[ -d "$WORKSHOP_DIR/42" ] || {
  echo "not a Build 42 mod folder (no 42/): $WORKSHOP_DIR" >&2
  exit 1
}
[ -d "$WORKSHOP_DIR/common" ] || {
  echo "not a Build 42 mod folder (no common/): $WORKSHOP_DIR" >&2
  exit 1
}

PREVIEW="$WORKSHOP_DIR/42/poster.png"
DESC="$WORKSHOP_DIR/workshop-description.txt"
[ -f "$PREVIEW" ] || { echo "missing preview: $PREVIEW" >&2; exit 1; }
[ -f "$DESC" ]    || { echo "missing description: $DESC" >&2; exit 1; }

VDF="$(mktemp /tmp/pz-workshop-XXXXXX.vdf)"
trap 'rm -f "$VDF"' EXIT

sed -e "s#__CONTENT__#$WORKSHOP_DIR#" \
    -e "s#__PREVIEW__#$PREVIEW#" \
    -e "s#__DESCRIPTION__#$DESC#" \
    -e "s#__CHANGENOTE__#${CHANGENOTE:-}#" \
    "$HERE/workshop_build.vdf.template" > "$VDF"

# publishedfileid 0 in the template creates a new item; overwrite it for updates.
if [ "$ITEM_ID" != "0" ]; then
  sed -i "s#\"publishedfileid\"\t\t\"0\"#\"publishedfileid\"\t\t\"$ITEM_ID\"#" "$VDF"
fi

echo "--- appid        108600 (Project Zomboid)"
echo "--- content      $WORKSHOP_DIR"
echo "--- item id      $ITEM_ID $([ "$ITEM_ID" = "0" ] && echo '(creating new)')"
echo "--- account      $STEAM_USER"
echo
echo "If this is the first login, Steam Guard will ask for a code."

"$STEAMCMD" +login "$STEAM_USER" +workshop_build_item "$VDF" +quit

echo
echo "A new item's id is printed above and appears in the Workshop URL."
echo "Put it in BOTH server config lines:"
echo "  WorkshopItems=<existing>;<id>"
echo "  Mods=<existing>;PZLiveMapClient"
