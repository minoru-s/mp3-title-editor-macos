#!/bin/sh
set -eu

FFMPEG=${FFMPEG:-}
FFPROBE=${FFPROBE:-}

if [ -z "$FFMPEG" ]; then
    FFMPEG=$(command -v ffmpeg || true)
fi
if [ -z "$FFPROBE" ]; then
    FFPROBE=$(command -v ffprobe || true)
fi
if [ -z "$FFMPEG" ] || [ -z "$FFPROBE" ]; then
    echo "ffmpeg and ffprobe are required" >&2
    exit 1
fi

TEMP_DIR=$(mktemp -d)
trap 'rm -rf "$TEMP_DIR"' EXIT
SOURCE="$TEMP_DIR/source.mp3"
UPDATED="$TEMP_DIR/updated.mp3"

"$FFMPEG" -nostdin -hide_banner -loglevel error -y \
    -f lavfi -i "sine=frequency=440:duration=1" \
    -q:a 9 -metadata title="Before" "$SOURCE"

BEFORE_HASH=$("$FFMPEG" -v error -i "$SOURCE" -map 0:a:0 -c copy -f hash -hash md5 -)

"$FFMPEG" -nostdin -hide_banner -loglevel error -y \
    -i "$SOURCE" -map 0 -c copy -map_metadata 0 \
    -metadata title="After" -id3v2_version 3 "$UPDATED"

TITLE=$("$FFPROBE" -v error -show_entries format_tags=title \
    -of default=noprint_wrappers=1:nokey=1 "$UPDATED")
AFTER_HASH=$("$FFMPEG" -v error -i "$UPDATED" -map 0:a:0 -c copy -f hash -hash md5 -)

test "$TITLE" = "After"
test "$BEFORE_HASH" = "$AFTER_HASH"
echo "Smoke test passed: title updated and audio stream unchanged"
