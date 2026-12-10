#!/bin/bash
# Export Project Zomboid world data into zmap's web-ready form.
#
# zmap does NOT pre-render giant images: it exports sprite atlases plus a
# per-cell sprite stack, and the browser draws the isometric map with WebGL2.
# That is why it fits hardware that cannot run pzmap2dzi (which documents 32 GB
# RAM / 500 GB disk for an isometric base map).
#
# Upstream: https://github.com/hcbt/zmap  (AGPL-3.0-or-later)
#
# Usage:
#   ./tools/zmap/export.sh <world-dir> <packs-dir> <out-dir> [scale]
#
# Runs in containers because no host in this estate has Pillow or numpy for the
# system python.
set -euo pipefail

ZMAP_COMMIT="bf21afc"
ZMAP_REPO="https://github.com/hcbt/zmap.git"

WORLD="${1:?usage: export.sh <world-dir> <packs-dir> <out-dir> [scale]}"
PACKS="${2:?usage: export.sh <world-dir> <packs-dir> <out-dir> [scale]}"
OUT="${3:?usage: export.sh <world-dir> <packs-dir> <out-dir> [scale]}"
SCALE="${4:-1}"

CACHE="${ZMAP_CACHE:-./.zmap}"

[ -d "$WORLD" ] || { echo "world dir not found: $WORLD" >&2; exit 1; }
[ -d "$PACKS" ] || { echo "packs dir not found: $PACKS" >&2; exit 1; }

# Clone zmap at the pinned commit on first use. We reference upstream by SHA
# rather than vendoring it: it is AGPL source and we want the exact revision
# recorded, so a rebuild is reproducible.
if [ ! -d "$CACHE/.git" ]; then
  echo "cloning zmap at $ZMAP_COMMIT into $CACHE"
  mkdir -p "$(dirname "$CACHE")"
  git clone -q "$ZMAP_REPO" "$CACHE"
  git -C "$CACHE" checkout -q "$ZMAP_COMMIT"
fi

ACTUAL="$(git -C "$CACHE" rev-parse --short HEAD)"
if [ "$ACTUAL" != "$ZMAP_COMMIT" ]; then
  echo "WARNING: zmap checkout is $ACTUAL, expected $ZMAP_COMMIT" >&2
fi

mkdir -p "$OUT"

# --scale 2 is deliberate. This estate has the 2x texture packs only; at
# --scale 1 atlaslib would look for Tiles1x/Overlays1x/JumboTrees1x, find none,
# and build an empty atlas. atlaslib only runs its 1x backfill when scale == 1,
# so at scale 2 those packs are never read.
docker run --rm \
  -v "$CACHE":/zmap:ro \
  -v "$PACKS":/packs:ro \
  -v "$WORLD":/world:ro \
  -v "$OUT":/out \
  -w /zmap/build \
  python:3.13-slim \
  sh -c "pip install --quiet 'pillow>=10' 'numpy>=2' && python export.py --world /world --packs /packs --out /out --scale $SCALE"

echo
echo "export complete -> $OUT"
du -sh "$OUT"
