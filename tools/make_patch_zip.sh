#!/usr/bin/env bash
# Build the patch archive: ONLY files changed since v4.0.0-base, paths from the mod root.
set -euo pipefail
BASE_TAG="v4.0.0-base"
MOD_DIR="ZomboLewd_b42"
VER="$(tr -d '\r\n' < 42/PATCH_VERSION.txt)"
OUT="dist/${MOD_DIR}-${VER}.zip"
rm -rf dist && mkdir -p "dist/${MOD_DIR}"
mapfile -t FILES < <(git diff --name-only "${BASE_TAG}..HEAD" -- 42/)
[ "${#FILES[@]}" -gt 0 ] || { echo "no changed files under 42/ - nothing to ship"; exit 1; }
for f in "${FILES[@]}"; do
  case "$f" in
    *.png|*.jpg|*.jpeg|*.gif|*.bmp|*.webp|*.dds|*.tga|*.psd|*.glb|*.gltf|*.fbx|*.bin|*.anim|*.wav|*.mp3|*.ogg|*.flac|*.pack|*.pak|*.zip|*.7z|*.rar)
      echo "FORBIDDEN media asset in patch: $f"; exit 1 ;;
  esac
  [ -f "$f" ] || { echo "deleted file needs a manual removal note: $f"; continue; }
  mkdir -p "dist/${MOD_DIR}/$(dirname "$f")"
  cp "$f" "dist/${MOD_DIR}/$f"
done
( cd dist && zip -qr "$(basename "$OUT")" "${MOD_DIR}" )
unzip -l "$OUT" | grep -q "${MOD_DIR}/42/" || { echo "bad archive layout"; exit 1; }
echo "built $OUT"
unzip -l "$OUT"
