#!/usr/bin/env python3
"""List media the Toolkit can compress, newest first, as JSON.

Scans the places files actually land: Downloads, the screenshots folder, and
the screencap folder. Outputs a JSON array of {path, name, size, kind, mtime}.
Already-compressed .min.* copies are skipped so the list does not fill with
its own output.
"""
import json
import os

HOME = os.path.expanduser("~")
DIRS = (
    os.path.join(HOME, "Downloads"),
    os.path.join(HOME, "Pictures", "Screenshots"),
    os.path.join(HOME, "Videos", "screencap"),
)
IMAGE = (".jpg", ".jpeg", ".png", ".webp", ".bmp", ".tif", ".tiff")
VIDEO = (".mp4", ".mkv", ".mov", ".webm", ".avi", ".m4v", ".ts")

out = []
for d in DIRS:
    try:
        names = os.listdir(d)
    except OSError:
        continue
    for name in names:
        if name.startswith("."):
            continue
        low = name.lower()
        if ".min." in low:
            continue
        if low.endswith(IMAGE):
            kind = "image"
        elif low.endswith(VIDEO):
            kind = "video"
        else:
            continue
        path = os.path.join(d, name)
        try:
            st = os.stat(path)
        except OSError:
            continue
        if st.st_size == 0:
            continue
        out.append({
            "path": path,
            "name": name,
            "size": st.st_size,
            "kind": kind,
            "mtime": int(st.st_mtime),
        })

out.sort(key=lambda entry: entry["mtime"], reverse=True)
print(json.dumps(out))