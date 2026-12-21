#!/usr/bin/env python3
"""Generate (or reuse) an 800px preview PNG for one wallpaper.

Replaces `aether --list-wallpapers --with-previews`' thumbnail cache:
aether hashed the resolved path (md5) into ~/.cache/aether/thumbnails;
we keep the same scheme so every already-generated preview stays a
cache hit, and misses are filled with Pillow at the same 800px long
edge. Usage: gen-preview.py <image> [max-edge=800]
Prints the preview path, or nothing if it already exists / fails.
"""
import hashlib
import pathlib
import sys

CACHE = pathlib.Path.home() / ".cache" / "aether" / "thumbnails"


def preview_path(image: pathlib.Path) -> pathlib.Path:
    h = hashlib.md5(str(image).encode()).hexdigest()
    return CACHE / f"{h}.png"


def main():
    if len(sys.argv) < 2:
        print("usage: gen-preview.py <image> [max-edge=800]", file=sys.stderr)
        return 1
    edge = int(sys.argv[2]) if len(sys.argv) > 2 else 800
    src = pathlib.Path(sys.argv[1])
    if not src.is_file():
        return 1
    dst = preview_path(src)
    if dst.is_file():
        print(dst)
        return 0
    try:
        from PIL import Image
        CACHE.mkdir(parents=True, exist_ok=True)
        with Image.open(src) as im:
            im.thumbnail((edge, edge))
            tmp = dst.with_suffix(".tmp.png")
            im.save(tmp, format="PNG")
            tmp.replace(dst)
        print(dst)
    except Exception as exc:  # noqa: BLE001
        print(f"gen-preview: {exc}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
