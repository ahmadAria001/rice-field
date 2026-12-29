#!/usr/bin/env bash
set -eo pipefail

DIR="$HOME/Pictures/Screenshots"
mkdir -p "$DIR"
FILE="$DIR/Screenshot_$(date +'%Y-%m-%d_%H-%M-%S').png"
MODE="${1:-area}"

# Scratch capture for the extract modes (ocr, qr, color), removed on exit.
SCRATCH=$(mktemp --suffix=.png)
UPSCALED="${SCRATCH%.png}-up.png"
trap 'rm -f "$SCRATCH" "$UPSCALED"' EXIT

# Drop leading and trailing blank lines while keeping the ones in between.
trim_blank() {
    awk 'NF { found = 1 } found { lines[++n] = $0 } END {
        while (n > 0 && lines[n] ~ /^[[:space:]]*$/) n--;
        for (i = 1; i <= n; i++) print lines[i];
    }'
}

preview() {
    tr '\n' ' ' | cut -c1-160
}

select_region() {
    local geometry
    geometry=$(slurp 2>/dev/null) || exit 0
    [ -z "$geometry" ] && exit 0
    grim -g "$geometry" "$SCRATCH"
}

case "$MODE" in
    area)
        # Select region with slurp, exit cleanly if user cancels (e.g. presses Escape)
        GEOM=$(slurp 2>/dev/null) || exit 0
        [ -z "$GEOM" ] && exit 0
        grim -g "$GEOM" "$FILE"
        ;;
    window)
        # Query active window geometry from Hyprland IPC
        GEOM=$(hyprctl activewindow -j | jq -r '"\(.at[0]),\(.at[1]) \(.size[0])x\(.size[1])"' 2>/dev/null)
        if [ -z "$GEOM" ] || [ "$GEOM" = "null,null nullxnull" ]; then
            exit 0
        fi
        grim -g "$GEOM" "$FILE"
        ;;
    screen)
        # Capture all monitors / active screen
        grim "$FILE"
        ;;
    ocr)
        # Region -> text, copied to the clipboard
        select_region
        TEXT=$(tesseract "$SCRATCH" - 2>/dev/null | trim_blank || true)
        if [ -z "$TEXT" ]; then
            notify-send -a Screenshot -- "No Text Found" "OCR found no readable text in that area." &
            exit 0
        fi
        printf '%s' "$TEXT" | wl-copy
        (
            notify-send -a Screenshot -- "Text Copied" "$(printf '%s' "$TEXT" | preview)"
        ) &
        exit 0
        ;;
    qr)
        # Region -> decoded QR/barcode payload, copied to the clipboard
        select_region
        DATA=$(zbarimg -q --raw "$SCRATCH" 2>/dev/null || true)
        if [ -z "$DATA" ]; then
            # A code shown at a non-integer scale can blur its modules past what
            # zbar reads directly; one crisp upscale recovers it.
            if magick "$SCRATCH" -colorspace gray -resize 300% -threshold 50% "$UPSCALED" 2>/dev/null; then
                DATA=$(zbarimg -q --raw "$UPSCALED" 2>/dev/null || true)
            fi
        fi
        if [ -z "$DATA" ]; then
            notify-send -a Screenshot -- "No QR Code Found" "No QR code or barcode in that area." &
            exit 0
        fi
        printf '%s' "$DATA" | wl-copy
        (
            if printf '%s' "$DATA" | grep -qE '^https?://'; then
                ACTION=$(notify-send -a Screenshot --action="open=Open Link" -- "QR Code Copied" "$(printf '%s' "$DATA" | preview)" 2>/dev/null || true)
                if [ "$ACTION" = "open" ]; then
                    xdg-open "$DATA" >/dev/null 2>&1 || true
                fi
            else
                notify-send -a Screenshot -- "QR Code Copied" "$(printf '%s' "$DATA" | preview)"
            fi
        ) &
        exit 0
        ;;
    color)
        # Point -> sampled pixel as #rrggbb, copied to the clipboard
        POINT=$(slurp -p -f '%x,%y' 2>/dev/null) || exit 0
        [ -z "$POINT" ] && exit 0
        grim -g "${POINT} 1x1" "$SCRATCH"
        HEX="#$(magick "$SCRATCH" -format '%[hex:p{0,0}]' info: | tr '[:upper:]' '[:lower:]')"
        printf '%s' "$HEX" | wl-copy
        notify-send -a Screenshot -- "Colour Copied" "$HEX" &
        exit 0
        ;;
    *)
        echo "Usage: $0 [area|window|screen|ocr|qr|color]"
        exit 1
        ;;
esac

# If image was successfully generated
if [ -f "$FILE" ]; then
    # Copy PNG directly to Wayland clipboard
    wl-copy --type image/png < "$FILE"

    # Send desktop notification with thumbnail in background so script returns immediately
    (
        ACTION=$(notify-send "Screenshot Captured" "Saved to $(basename "$FILE") and copied to clipboard." \
            -i "$FILE" \
            -a "Screenshot" \
            --action="open=Open Image" 2>/dev/null || true)

        if [ "$ACTION" = "open" ]; then
            xdg-open "$FILE"
        fi
    ) &
fi
