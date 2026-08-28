#!/bin/sh
set -eu

SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
PROJECT_DIR=$(dirname "$SCRIPT_DIR")
TEMP_DIR=$(mktemp -d)
ICONSET_DIR="$TEMP_DIR/AppIcon.iconset"
mkdir -p "$ICONSET_DIR"
trap 'rm -rf "$TEMP_DIR"' EXIT

render() {
    pixels=$1
    output=$2
    rsvg-convert -w "$pixels" -h "$pixels" "$PROJECT_DIR/resources/AppIcon.svg" -o "$ICONSET_DIR/$output"
}

render 16 icon_16x16.png
render 32 icon_16x16@2x.png
render 32 icon_32x32.png
render 64 icon_32x32@2x.png
render 128 icon_128x128.png
render 256 icon_128x128@2x.png
render 256 icon_256x256.png
render 512 icon_256x256@2x.png
render 512 icon_512x512.png
render 1024 icon_512x512@2x.png

python3 "$SCRIPT_DIR/make_icns.py" "$PROJECT_DIR/resources/AppIcon.icns" \
    icp4 "$ICONSET_DIR/icon_16x16.png" \
    ic11 "$ICONSET_DIR/icon_16x16@2x.png" \
    icp5 "$ICONSET_DIR/icon_32x32.png" \
    ic12 "$ICONSET_DIR/icon_32x32@2x.png" \
    ic07 "$ICONSET_DIR/icon_128x128.png" \
    ic13 "$ICONSET_DIR/icon_128x128@2x.png" \
    ic08 "$ICONSET_DIR/icon_256x256.png" \
    ic14 "$ICONSET_DIR/icon_256x256@2x.png" \
    ic09 "$ICONSET_DIR/icon_512x512.png" \
    ic10 "$ICONSET_DIR/icon_512x512@2x.png"

cp "$ICONSET_DIR/icon_256x256.png" "$PROJECT_DIR/assets/app-icon.png"
echo "Updated resources/AppIcon.icns and assets/app-icon.png"
