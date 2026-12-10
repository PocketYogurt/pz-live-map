#!/usr/bin/env bash
# Cross-compiles pz-livemap for common platforms. Run from server/.
# Output binaries land in ../dist/
set -euo pipefail
cd "$(dirname "$0")"

OUT_DIR="../dist"
mkdir -p "$OUT_DIR"

targets=(
  "linux amd64"
  "linux arm64"
  "windows amd64"
  "darwin amd64"
  "darwin arm64"
)

for t in "${targets[@]}"; do
  os=$(echo "$t" | cut -d' ' -f1)
  arch=$(echo "$t" | cut -d' ' -f2)
  ext=""
  [ "$os" = "windows" ] && ext=".exe"
  out="$OUT_DIR/pz-livemap-$os-$arch$ext"
  echo "building $out"
  GOOS=$os GOARCH=$arch CGO_ENABLED=0 go build -o "$out" .
done

echo "done, binaries in $OUT_DIR"
