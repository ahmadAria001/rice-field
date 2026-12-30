#!/usr/bin/env python3
"""Two representative colours from a piece of album art.

Prints "#rrggbb #rrggbb" (primary, secondary) on stdout, or exits non-zero when
there is nothing to sample. Used by the bar's media-aware hairline.
"""
import colorsys
import hashlib
import os
import sys
import tempfile
import urllib.parse
import urllib.request

from PIL import Image

CACHE_DIR = os.path.join(tempfile.gettempdir(), "qs-art-colors")


def load(path_or_url):
    url = path_or_url.strip()
    if url.startswith("file://"):
        path = urllib.parse.unquote(url[7:])
        if not os.path.isfile(path):
            return None
        return Image.open(path)
    if url.startswith("http://") or url.startswith("https://"):
        os.makedirs(CACHE_DIR, exist_ok=True)
        key = hashlib.sha1(url.encode()).hexdigest()[:16]
        cached = os.path.join(CACHE_DIR, key)
        if not os.path.isfile(cached) or os.path.getsize(cached) == 0:
            req = urllib.request.Request(url, headers={"User-Agent": "rice-field"})
            try:
                with urllib.request.urlopen(req, timeout=6) as resp, open(cached, "wb") as fh:
                    fh.write(resp.read())
            except Exception:
                return None
        return Image.open(cached)
    if os.path.isfile(url):
        return Image.open(url)
    return None


def lift(rgb, min_l=0.5, max_l=0.78, min_s=0.03):
    r, g, b = (v / 255.0 for v in rgb)
    h, l, s = colorsys.rgb_to_hls(r, g, b)
    l = min(max(l, min_l), max_l)
    s = min(max(s, min_s), 0.9)
    r, g, b = colorsys.hls_to_rgb(h, l, s)
    return (int(round(r * 255)), int(round(g * 255)), int(round(b * 255)))


def hexof(rgb):
    return "#{:02x}{:02x}{:02x}".format(*rgb)


def sample(img):
    img = img.convert("RGB")
    img.thumbnail((80, 80))
    pal = img.quantize(colors=8, method=Image.Quantize.MEDIANCUT, dither=Image.Dither.NONE)
    palette = pal.getpalette()
    entries = sorted(pal.getcolors(), key=lambda c: c[0], reverse=True)
    candidates = []
    for count, idx in entries:
        r, g, b = palette[idx * 3: idx * 3 + 3]
        h, l, s = colorsys.rgb_to_hls(r / 255.0, g / 255.0, b / 255.0)
        # Vivid, mid-light colours read on a dark hairline; near-black and
        # near-white pixels in album art are usually borders and text.
        score = s * (1.0 - abs(l - 0.55)) + 0.15 * min(count / max(1, img.width * img.height), 1.0)
        if 0.18 <= l <= 0.9:
            candidates.append((score, h, s, l, (r, g, b)))
    if not candidates:
        return None
    candidates.sort(reverse=True)
    _, ah, as_, al, a_rgb = candidates[0]
    if as_ < 0.08:
        # Monochrome art has no second hue to pull; a lighter and a darker
        # neutral keep the hairline from turning one flat grey.
        return lift(a_rgb, min_l=0.66, max_l=0.8), lift(a_rgb, min_l=0.36, max_l=0.5)
    b_rgb = None
    for _, bh, bs, bl, rgb in candidates[1:]:
        dh = min(abs(bh - ah), 1.0 - abs(bh - ah))
        if dh > 0.08:
            b_rgb = rgb
            break
    if b_rgb is None:
        r, g, b = (v / 255.0 for v in a_rgb)
        b_rgb = tuple(int(round(x * 255)) for x in colorsys.hls_to_rgb((ah + 0.08) % 1.0, al, as_))
    return lift(a_rgb, min_s=0.35), lift(b_rgb, min_l=0.42, max_l=0.62, min_s=0.35)


def main():
    if len(sys.argv) < 2 or not sys.argv[1].strip():
        sys.exit(2)
    try:
        img = load(sys.argv[1])
        if img is None:
            sys.exit(1)
        with img:
            pair = sample(img)
        if pair is None:
            sys.exit(1)
        print(hexof(pair[0]), hexof(pair[1]))
    except Exception:
        sys.exit(1)


if __name__ == "__main__":
    main()
