#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
GODOT_BIN="${GODOT_BIN:-${GODOT:-godot}}"

if ! command -v "$GODOT_BIN" >/dev/null 2>&1 && [[ ! -x "$GODOT_BIN" ]]; then
  echo "Godot executable not found: $GODOT_BIN (set GODOT_BIN=/path/to/godot)" >&2
  exit 2
fi

VERSION="$($GODOT_BIN --version 2>&1 | head -n 1)"
case "$VERSION" in
  4.7.2*) ;;
  *) echo "Godot 4.7.2.stable is required; found: $VERSION" >&2; exit 2 ;;
esac

mkdir -p "$ROOT/.export/linux" "$ROOT/.export/windows"
echo "Importing project with Godot $VERSION"
"$GODOT_BIN" --headless --editor --path "$ROOT" --quit

echo "Exporting Linux/X11 x86_64 release"
"$GODOT_BIN" --headless --path "$ROOT" --export-release \
  "Linux/X11" "$ROOT/.export/linux/Rush_Protocol.x86_64"

echo "Exporting Windows Desktop x86_64 release"
"$GODOT_BIN" --headless --path "$ROOT" --export-release \
  "Windows Desktop" "$ROOT/.export/windows/Rush_Protocol.exe"

for artifact in \
  "$ROOT/.export/linux/Rush_Protocol.x86_64" \
  "$ROOT/.export/linux/Rush_Protocol.pck" \
  "$ROOT/.export/windows/Rush_Protocol.exe" \
  "$ROOT/.export/windows/Rush_Protocol.pck"; do
  if [[ ! -s "$artifact" ]]; then
    echo "Expected non-empty export was not created: $artifact" >&2
    exit 1
  fi
done

chmod +x "$ROOT/.export/linux/Rush_Protocol.x86_64"
echo "Exports completed:"
ls -lh "$ROOT/.export/linux/Rush_Protocol.x86_64" "$ROOT/.export/linux/Rush_Protocol.pck" \
  "$ROOT/.export/windows/Rush_Protocol.exe" "$ROOT/.export/windows/Rush_Protocol.pck"
