#!/usr/bin/env bash
# compress.sh - shrink a media file to fit a byte target, writing a .min copy
# beside the original.
#
#   compress.sh <path>                 # default target: 10 MB (Discord free tier)
#   compress.sh --target 25 <path>     # any target in MB
#
# Prints one line per step, so the Toolkit panel can stream progress instead of
# freezing on a silent job. The last line is the result path and size.
#
# Sizes are decimal megabytes (1 MB = 1,000,000 bytes), the unit upload limits
# are written in. A 10 MB target therefore stays under the limit whether the
# service means 10^6 or 2^20 bytes.
#
# Images use ImageMagick: a quality ladder, then a downscale pass if the quality
# floor still does not fit. Videos use two-pass H.264 with the bitrate computed
# from the target and the duration, retried with a scaled bitrate if the first
# pass lands over.

set -uo pipefail

TARGET_MB=10
SRC=""

while [ $# -gt 0 ]; do
    case "$1" in
        --target)
            TARGET_MB="${2:-10}"
            shift 2
            ;;
        --target=*)
            TARGET_MB="${1#--target=}"
            shift
            ;;
        -*)
            echo "compress.sh: unknown option $1" >&2
            exit 2
            ;;
        *)
            SRC="$1"
            shift
            ;;
    esac
done

if [ -z "$SRC" ] || [ ! -f "$SRC" ]; then
    echo "No such file: $SRC"
    exit 1
fi

if ! [[ "$TARGET_MB" =~ ^[0-9]+([.][0-9]+)?$ ]] || awk "BEGIN{exit !($TARGET_MB <= 0)}"; then
    echo "Invalid target: $TARGET_MB"
    exit 1
fi

# Target in bytes. Kept at 98% so a rounded-up display never sits exactly on a
# limit that the service counts with a different megabyte.
TARGET_BYTES=$(awk -v m="$TARGET_MB" 'BEGIN{printf "%d", m * 1000000 * 0.98}')

mb() { awk -v b="$1" 'BEGIN{ if (b < 1000000) printf "%.0f KB", b/1000; else printf "%.1f MB", b/1000000 }'; }

SRC_BYTES=$(stat -c %s "$SRC")
SRC_SIZE=$(mb "$SRC_BYTES")
STEM="${SRC%/*}"
BASE="${SRC##*/}"
NAME="${BASE%.*}"
DIR="$STEM"

echo "Compressing $BASE ($SRC_SIZE) for a $TARGET_MB MB target…"

if [ "$SRC_BYTES" -le "$TARGET_BYTES" ]; then
    echo "Already fits: $SRC_SIZE is under $TARGET_MB MB, nothing to do."
    exit 0
fi

EXT="${BASE##*.}"
EXT_LC=$(printf '%s' "$EXT" | tr '[:upper:]' '[:lower:]')

case "$EXT_LC" in
    jpg|jpeg|png|webp|bmp|tif|tiff)
        KIND=image
        ;;
    mp4|mkv|mov|webm|avi|m4v|ts)
        KIND=video
        ;;
    *)
        echo "Unsupported file type: .$EXT"
        exit 1
        ;;
esac

TMP=$(mktemp -d "${TMPDIR:-/tmp}/compress-XXXXXX")
trap 'rm -rf "$TMP"' EXIT

if [ "$KIND" = image ]; then
    [ -n "${MAGICK:-}" ] || MAGICK=$(command -v magick || command -v convert || true)
    if [ -z "$MAGICK" ]; then
        echo "ImageMagick not found (magick or convert)."
        exit 1
    fi

    # Alpha survives only in a format that carries it. WebP for those, JPEG
    # for everything else: both are accepted by Discord, and the choice is the
    # smallest one that does not flatten a cut-out.
    OPAQUE=$("$MAGICK" identify -format '%[opaque]' "$SRC[0]" 2>/dev/null | tr '[:upper:]' '[:lower:]' || echo true)
    if [ "$OPAQUE" = "false" ]; then
        OUT_EXT=webp
    else
        OUT_EXT=jpg
    fi
    OUT="$DIR/$NAME.min.$OUT_EXT"

    DIM=$("$MAGICK" identify -format '%w %h' "$SRC[0]" 2>/dev/null || echo "0 0")
    MAXDIM=$(printf '%s\n' "$DIM" | awk '{print ($1 > $2) ? $1 : $2}')
    [ "$MAXDIM" -gt 0 ] 2>/dev/null || MAXDIM=2048

    cap="$MAXDIM"
    ok=0
    while [ "$cap" -ge 320 ]; do
        for q in 92 85 78 70 62 55 48 40 32 25; do
            # `cap x cap >` only shrinks; an image already below the cap is not
            # resampled at all, so a quality step never costs detail needlessly.
            "$MAGICK" "$SRC[0]" -strip -resize "${cap}x${cap}>" -quality "$q" "$OUT" 2>/dev/null
            if [ -f "$OUT" ]; then
                OUT_BYTES=$(stat -c %s "$OUT")
                if [ "$OUT_BYTES" -le "$TARGET_BYTES" ]; then
                    echo "quality $q at ${cap}px → $(mb "$OUT_BYTES") — fits"
                    ok=1
                    break
                fi
            fi
        done
        [ "$ok" -eq 1 ] && break
        echo "still over at ${cap}px; scaling down"
        cap=$((cap * 4 / 5))
        [ "$cap" -lt 320 ] && break
    done

    if [ "$ok" -ne 1 ]; then
        echo "Could not fit $BASE under $TARGET_MB MB (quality floor and 320px both over)."
        rm -f "$OUT"
        exit 1
    fi

    OUT_BYTES=$(stat -c %s "$OUT")
    SAVED=$(awk -v a="$SRC_BYTES" -v b="$OUT_BYTES" 'BEGIN{printf "%.1f", (a-b)/1000000}')
    echo "Done: $OUT ($(mb "$OUT_BYTES"), saved $SAVED MB)"
    exit 0
fi

# ---- video ---------------------------------------------------------------
if ! command -v ffmpeg >/dev/null 2>&1 || ! command -v ffprobe >/dev/null 2>&1; then
    echo "ffmpeg / ffprobe not found."
    exit 1
fi

DURATION=$(ffprobe -v error -show_entries format=duration -of default=noprint_wrappers=1:nokey=1 "$SRC" 2>/dev/null | head -n1)
if [ -z "$DURATION" ] || ! awk "BEGIN{exit !($DURATION > 0)}"; then
    echo "Could not read the duration of $BASE."
    exit 1
fi

OUT="$DIR/$NAME.min.mp4"

# Total budget in kilobits: target bytes * 8 bits / 1000, spread over the
# duration, less a little headroom so container overhead does not push it over.
TOTAL_KBPS=$(awk -v b="$TARGET_BYTES" -v d="$DURATION" 'BEGIN{printf "%d", (b * 8 / 1000) / d * 0.97}')

# Audio gets a fixed slice; video takes the rest. For short clips the budget is
# generous; for long ones the video bitrate is what has to give.
AUDIO_KBPS=96
if [ "$TOTAL_KBPS" -lt 400 ]; then
    AUDIO_KBPS=64
fi
VIDEO_KBPS=$((TOTAL_KBPS - AUDIO_KBPS))
if [ "$VIDEO_KBPS" -lt 120 ]; then
    VIDEO_KBPS=120
fi
if [ "$VIDEO_KBPS" -gt 12000 ]; then
    VIDEO_KBPS=12000
fi

attempt=0
while [ "$attempt" -lt 3 ]; do
    attempt=$((attempt + 1))
    echo "pass 1/2: $VIDEO_KBPS kbps video, $AUDIO_KBPS kbps audio"
    if ! ffmpeg -nostdin -y -loglevel error -i "$SRC" \
        -c:v libx264 -preset medium -b:v "${VIDEO_KBPS}k" -maxrate "${VIDEO_KBPS}k" -bufsize "$((VIDEO_KBPS * 2))k" \
        -pass 1 -passlogfile "$TMP/pass" -an -f null /dev/null 2>&1; then
        echo "ffmpeg pass 1 failed."
        exit 1
    fi

    echo "pass 2/2: writing $NAME.min.mp4"
    if ! ffmpeg -nostdin -y -loglevel error -i "$SRC" \
        -c:v libx264 -preset medium -b:v "${VIDEO_KBPS}k" -maxrate "${VIDEO_KBPS}k" -bufsize "$((VIDEO_KBPS * 2))k" \
        -pass 2 -passlogfile "$TMP/pass" -c:a aac -b:a "${AUDIO_KBPS}k" -movflags +faststart "$OUT" 2>&1; then
        echo "ffmpeg pass 2 failed."
        rm -f "$OUT"
        exit 1
    fi

    OUT_BYTES=$(stat -c %s "$OUT")
    if [ "$OUT_BYTES" -le "$TARGET_BYTES" ]; then
        break
    fi

    # The encode came out over: scale the video bitrate by how far over it was
    # and try once more. Two retries is enough for the rate control to settle.
    RATIO=$(awk -v t="$TARGET_BYTES" -v o="$OUT_BYTES" 'BEGIN{printf "%.3f", t / o}')
    NEXT=$(awk -v v="$VIDEO_KBPS" -v r="$RATIO" 'BEGIN{printf "%d", v * r * 0.95}')
    [ "$NEXT" -lt 120 ] && NEXT=120
    if [ "$NEXT" -ge "$VIDEO_KBPS" ]; then
        break
    fi
    echo "landed at $(mb "$OUT_BYTES"); retrying at $NEXT kbps"
    VIDEO_KBPS=$NEXT
done

OUT_BYTES=$(stat -c %s "$OUT" 2>/dev/null || echo 0)
if [ "$OUT_BYTES" -le "$TARGET_BYTES" ]; then
    SAVED=$(awk -v a="$SRC_BYTES" -v b="$OUT_BYTES" 'BEGIN{printf "%.1f", (a-b)/1000000}')
    echo "Done: $OUT ($(mb "$OUT_BYTES"), saved $SAVED MB)"
    exit 0
fi

echo "Could not fit $BASE under $TARGET_MB MB (last output $(mb "$OUT_BYTES"))."
exit 1