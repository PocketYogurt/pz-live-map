#!/bin/bash
# Patch a zmap checkout with the live-player overlay, and rebuild it.
#
# Idempotent: safe to re-run. Does two edits to upstream and nothing else, so
# the diff against zmap stays small and reviewable.
#
#   1. main.ts publishes { meta, view, canvas } on window.__zmap, because the
#      camera is module-local and an overlay drawn outside the WebGL canvas
#      cannot otherwise follow a pan or zoom.
#   2. index.html loads overlay.js.
#
# zmap is AGPL-3.0-or-later. We are modifying it and serving it over the network,
# so section 13 applies: this script and the overlay it installs are the source
# for that modified version, and they live in this repository.
#
# Usage: ./tools/zmap/apply_overlay.sh [zmap-checkout] [--rebuild]
set -euo pipefail

SRC="$(cd "$(dirname "$0")" && pwd)"
CACHE="${1:-${ZMAP_CACHE:-./.zmap}}"
REBUILD="${2:-}"
MAIN="$CACHE/web/src/main.ts"
INDEX="$CACHE/web/public/index.html"

[ -f "$MAIN" ] || { echo "no main.ts at $MAIN" >&2; exit 1; }
[ -f "$INDEX" ] || { echo "no index.html at $INDEX" >&2; exit 1; }

# ---- 1. publish the camera state -------------------------------------------
if grep -q '__zmap' "$MAIN"; then
  echo "main.ts already patched"
else
  python3 - "$MAIN" <<'PY'
import sys

path = sys.argv[1]
text = open(path, encoding="utf-8").read()
anchor = "  const view: View = { camera: [0, 0], zoom: 1, topLayer: 0 };"
if anchor not in text:
    raise SystemExit("anchor not found in main.ts: %s" % anchor)
addition = anchor + """

  // Published for the live-player overlay (tools/zmap/overlay). The camera is
  // module-local, so anything drawing outside the WebGL canvas needs it.
  (window as unknown as Record<string, unknown>).__zmap = { meta, view, canvas };"""
text = text.replace(anchor, addition, 1)
open(path, "w", encoding="utf-8").write(text)
print("patched main.ts")
PY
fi

# ---- 2. load the overlay ---------------------------------------------------
install -m 0644 "$SRC/overlay/overlay.js" "$CACHE/web/public/overlay.js"
if grep -q 'overlay.js' "$INDEX"; then
  echo "index.html already references overlay.js"
else
  python3 - "$INDEX" <<'PY'
import sys

path = sys.argv[1]
text = open(path, encoding="utf-8").read()
tag = '<script src="./overlay.js" defer></script>\n</body>'
if "</body>" not in text:
    raise SystemExit("no </body> in index.html")
text = text.replace("</body>", tag, 1)
open(path, "w", encoding="utf-8").write(text)
print("patched index.html")
PY
fi

# ---- 3. rebuild ------------------------------------------------------------
if [ "$REBUILD" = "--rebuild" ]; then
  echo "rebuilding zmap frontend"
  docker run --rm -v "$CACHE":/app -w /app oven/bun:1 \
    sh -c "bun install --silent && bun build web/src/main.ts web/src/cell.worker.ts \
           --outdir web/public/dist --target browser"
fi

echo "done"
