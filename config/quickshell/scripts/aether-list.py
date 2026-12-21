#!/usr/bin/env python3
"""One JSON document for the picker: the local library plus wallpapers grouped by theme.

Three sources are merged here rather than in QML, because grouping needs
symlink resolution (Qt has no realpath) and the theme directories are only
reachable by scanning them directly:

  1. `aether --list-wallpapers --json --with-previews` — aether's own recursive
     scan of ~/Wallpapers. Its previewPath values point at cached 800 px PNGs in
     ~/.cache/aether/thumbnails, so the grid never decodes a 6 K wallpaper.
     Warm cost ~70 ms.
  2. ~/.config/themes/<name>/backgrounds/* — every theme's own copies. One file
     can live only in a theme (aether-sword's default.png is not linked into
     ~/Wallpapers), so a group built from the listing alone would be incomplete.
  3. ~/Wallpapers + aether's download dir, filtered down to files that do NOT
     belong to a theme.

The split is the whole point of the Themes tab: theme wallpapers are listed
grouped, and `local` holds only standalone files, so nothing is scattered.

Output: {"local": [...], "themes": [...], "wallpapers": N, "error": null}
Item shape (identical in both lists, so the grid never cares which it draws):
  {path, name, previewPath, size, theme}      theme = "" for standalone files
Group shape:
  {name, dir, count, cover, wallpapers: [item]}

Usage: aether-list.py [--json]
"""
import json
import os
import pathlib
import subprocess
import sys

HOME = pathlib.Path.home()
THEMES_DIR = HOME / ".config" / "themes"
# aether downloads full-size wallhaven images here; they are local files like
# any other once they exist, so they belong in the standalone list.
EXTRA_DIRS = [HOME / ".local" / "share" / "aether" / "wallpapers"]
IMAGE_EXT = {".jpg", ".jpeg", ".png", ".webp", ".gif", ".bmp", ".avif"}


def resolution(path):
    """Return "WxH", or "" when the file cannot be read.

    Pillow only reads the header, so this is a cheap stat for every
    wallpaper in the library — the picker's card footer prints the
    resolution, exactly like aether's own grid.
    """
    try:
        from PIL import Image
        with Image.open(path) as im:
            w, h = im.size
            return f"{w}x{h}"
    except Exception:
        return ""


def _preview_for(path, cached):
    """The listing's previewPath: aether-cache hit, else generate once."""
    try:
        from gen_preview import preview_path  # sibling, added below
    except Exception:
        pass
    # (gen-preview keying is duplicated inline to avoid an import path
    # no one sets up — see preview_path_for)
    return preview_path_for(path, cached)


def preview_path_for(path, cached):
    """800px preview: existing aether-cache file, else fill it via Pillow."""
    import hashlib
    real = str(pathlib.Path(path).resolve())
    dst = pathlib.Path.home() / ".cache" / "aether" / "thumbnails" / \
        f"{hashlib.md5(real.encode()).hexdigest()}.png"
    if dst.is_file():
        return str(dst)
    if cached:
        return cached
    try:
        from PIL import Image
        dst.parent.mkdir(parents=True, exist_ok=True)
        with Image.open(path) as im:
            im.thumbnail((800, 800))
            tmp = dst.with_suffix(".tmp.png")
            im.save(tmp, format="PNG")
            tmp.replace(dst)
        return str(dst)
    except Exception:
        return cached or ""


def aether_scan():
    """Our own scan, previews included (was: `aether --list-wallpapers`).

    The binary is gone; its only irreplaceable contribution was the
    preview cache, whose keying (md5 of the resolved path) and 800px
    size gen-preview.py/aether-list.py now reproduce. The bare scan
    stays the fallback when Pillow is unavailable.
    """
    out = []
    try:
        roots = [HOME / "Wallpapers"] + [d for d in EXTRA_DIRS if d.is_dir()]
        for root in roots:
            if not root.is_dir():
                continue
            for p in sorted(root.rglob("*")):
                if p.is_file() and p.suffix.lower() in IMAGE_EXT:
                    out.append({"path": str(p), "name": p.name,
                                "size": p.stat().st_size, "modTime": 0,
                                "previewPath": preview_path_for(str(p), "")})
    except Exception as exc:                                  # noqa: BLE001
        print(f"aether-list: scan failed: {exc}", file=sys.stderr)
        return _bare_scan()
    return out or _bare_scan()


def _bare_scan():
    """No previews, no colour — still a usable grid if `aether` is missing."""
    root = HOME / "Wallpapers"
    if not root.is_dir():
        return []
    out = []
    for p in sorted(root.rglob("*")):
        if p.is_file() and p.suffix.lower() in IMAGE_EXT:
            out.append({"path": str(p), "name": p.name, "size": p.stat().st_size,
                        "modTime": 0, "previewPath": ""})
    return out


def theme_groups(owners, preview_of):
    """{theme name -> [item]} for every image living under ~/.config/themes."""
    groups = {}
    if not THEMES_DIR.is_dir():
        return groups
    for tdir in sorted(THEMES_DIR.iterdir()):
        if not tdir.is_dir():
            continue
        # switch-theme.sh accepts either name; aether writes backgrounds/.
        bg = tdir / "backgrounds"
        if not bg.is_dir():
            bg = tdir / "wallpapers"
        if not bg.is_dir():
            continue
        items = []
        for f in sorted(bg.iterdir()):
            if not f.is_file() or f.suffix.lower() not in IMAGE_EXT:
                continue
            real = str(f.resolve())
            # Reuse the listing's cached preview when this very file is also in
            # ~/Wallpapers (it will be, for every seeded symlink).
            info = preview_of.get(real, {})
            items.append({
                "path": str(f),
                "name": f.name,
                "previewPath": info.get("previewPath", ""),
                "size": info.get("size", f.stat().st_size),
                "resolution": resolution(str(f)),
                "modTime": info.get("modTime", 0),
                "theme": tdir.name,
            })
        if items:
            groups[tdir.name] = items
    return groups


def main():
    listing = aether_scan()

    preview_of = {}
    for w in listing:
        try:
            preview_of.setdefault(str(pathlib.Path(w["path"]).resolve()), w)
        except OSError:
            pass

    groups = theme_groups(None, preview_of)

    # realpath -> owning theme, for badging the standalone list.
    owner_of = {}
    for name, items in groups.items():
        for it in items:
            owner_of[str(pathlib.Path(it["path"]).resolve())] = name

    local = []
    seen = set()
    for w in listing:
        try:
            real = str(pathlib.Path(w["path"]).resolve())
        except OSError:
            real = w["path"]
        if real in seen:
            continue
        seen.add(real)
        if real in owner_of:
            continue                      # it is a theme's wallpaper: grouped, not scattered
        local.append({
            "path": w["path"],
            "name": pathlib.Path(w["path"]).name,
            "previewPath": w.get("previewPath", ""),
            "size": w.get("size", 0),
            "resolution": resolution(w["path"]),
            "modTime": w.get("modTime", 0),
            "theme": "",
        })

    for extra in EXTRA_DIRS:
        if not extra.is_dir():
            continue
        for f in sorted(extra.iterdir()):
            if not f.is_file() or f.suffix.lower() not in IMAGE_EXT:
                continue
            real = str(f.resolve())
            if real in seen or real in owner_of:
                continue
            seen.add(real)
            local.append({"path": str(f), "name": f.name, "previewPath": "",
                          "size": f.stat().st_size,
                          "resolution": resolution(str(f)),
                          "modTime": 0, "theme": ""})

    # Most wallpapers first: a theme with one image should not sit above a
    # nine-image one when you are looking for variety.
    themes = sorted(
        ({"name": n,
          "dir": str(THEMES_DIR / n),
          "count": len(items),
          "cover": items[0]["previewPath"] or items[0]["path"],
          "wallpapers": items}
         for n, items in groups.items()),
        key=lambda g: (-g["count"], g["name"].lower()),
    )

    doc = {"local": local, "themes": themes,
           "wallpapers": sum(g["count"] for g in themes) + len(local),
           "error": None}
    if "--bare" in sys.argv:
        doc = {"local": local, "themes": [], "wallpapers": len(local), "error": None}
    json.dump(doc, sys.stdout)
    print()


if __name__ == "__main__":
    main()
