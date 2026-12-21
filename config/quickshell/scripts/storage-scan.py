#!/usr/bin/env python3
"""Storage overview + directory treemap scanner for Settings > Storage.

Subcommands:
  overview
      JSON on stdout: real mounted filesystems with size / used / avail.
  scan <target> [--depth N] [--jobs N]
      NDJSON progress on stdout; writes a cache JSON atomically when done.
      <target> is "home", "root" (system disk) or any directory path.
  cache-path <target>
      Print the cache file a scan of <target> writes.
  read-cache <target>
      Print a cached scan (nothing if it does not exist yet).

Layer note: this file only reads the system and writes its own cache under
~/.local/state/quickshell/storage/. Nothing here edits config or user data.
"""

import argparse
import hashlib
import json
import os
import subprocess
import sys
import time
from concurrent.futures import ThreadPoolExecutor, as_completed

VERSION = 1
DEFAULT_DEPTH = 3       # extra dir levels below each top-level folder
DEFAULT_JOBS = 6
MAX_CHILDREN = 40       # real + synthetic children kept per directory
DU_TIMEOUT = 90         # seconds per top-level folder (guards stuck / slow I/O)

STATE_DIR = os.path.join(
    os.path.expanduser("~"), ".local", "state", "quickshell", "storage")


def emit(obj):
    sys.stdout.write(json.dumps(obj, separators=(",", ":")) + "\n")
    sys.stdout.flush()


def human_size(n):
    n = float(max(0, n))
    for unit in ("B", "KB", "MB", "GB", "TB"):
        if n < 1024 or unit == "TB":
            return f"{n:.1f} {unit}"
        n /= 1024.0


def resolve_target(arg):
    if arg == "home":
        return "home", os.path.expanduser("~"), "Home"
    if arg == "root":
        return "root", "/", "System"
    path = os.path.abspath(os.path.expanduser(arg))
    key = "path-" + hashlib.sha1(path.encode("utf-8", "surrogateescape")).hexdigest()[:10]
    return key, path, os.path.basename(path.rstrip("/")) or "/"


def cache_path(key):
    return os.path.join(STATE_DIR, key + ".json")


# ───────────────────────────── overview ─────────────────────────────

def mount_rank(mnt):
    if mnt == "/":
        return (0, "")
    if mnt == "/home" or mnt.startswith("/home/"):
        return (1, mnt)
    if mnt == "/boot" or mnt.startswith("/boot/"):
        return (2, mnt)
    return (3, mnt)


def cmd_overview():
    mounts = []
    seen = set()
    try:
        with open("/proc/mounts", "r", encoding="utf-8", errors="replace") as f:
            lines = f.readlines()
    except OSError as exc:
        emit({"error": str(exc)})
        return 1

    for line in lines:
        parts = line.split()
        if len(parts) < 3:
            continue
        dev, raw_mnt, fstype = parts[0], parts[1], parts[2]
        mnt = raw_mnt.replace("\\040", " ").replace("\\011", "\t").replace("\\134", "\\")
        # Real block-device filesystems only: tmpfs, overlay, squashfs,
        # proc, sysfs, zram swap, etc. are not storage the user manages.
        if not dev.startswith("/dev/"):
            continue
        if mnt in seen or mnt.startswith(("/run/", "/snap/")):
            continue
        try:
            st = os.statvfs(mnt)
        except OSError:
            continue
        total = st.f_blocks * st.f_frsize
        free = st.f_bfree * st.f_frsize
        avail = st.f_bavail * st.f_frsize
        if total <= 0:
            continue
        used = max(0, total - free)
        denom = used + avail
        pct = round(used * 100.0 / denom, 1) if denom > 0 else 0.0
        seen.add(mnt)
        mounts.append({
            "mount": mnt,
            "device": os.path.basename(dev),
            "fstype": fstype,
            "total": total,
            "used": used,
            "avail": avail,
            "pct": pct,
            "readonly": bool(st.f_flag & getattr(os, "ST_RDONLY", 1)),
        })

    mounts.sort(key=lambda m: mount_rank(m["mount"]))
    print(json.dumps({"mounts": mounts, "time": int(time.time() * 1000)}))
    return 0


# ───────────────────────────── scan ─────────────────────────────

def _relative_du_path(raw_path, top):
    """Return the path relative to `top`, or None when outside it."""
    p = os.fsdecode(raw_path)
    if p == top:
        return ""
    prefix = top + "/"
    if p.startswith(prefix):
        return p[len(prefix):]
    np = os.path.normpath(p)
    if np == top:
        return ""
    if np.startswith(prefix):
        return np[len(prefix):]
    return None


def scan_folder_du(path, depth):
    """Run du once for a top-level folder and return its pruned tree node."""
    top = path.rstrip("/") or "/"
    cmd = ["du", "-x", "-B1", "-0", f"--max-depth={depth}", "--", top]
    try:
        proc = subprocess.run(
            cmd, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL,
            timeout=DU_TIMEOUT, check=False)
        raw = proc.stdout
    except subprocess.TimeoutExpired:
        return {
            "name": os.path.basename(top), "size": 0, "dir": True,
            "children": [], "unreadable": True,
        }
    except OSError:
        return None

    sizes = {}
    for chunk in raw.split(b"\0"):
        if not chunk:
            continue
        tab = chunk.find(b"\t")
        if tab <= 0:
            continue
        try:
            size = int(chunk[:tab])
        except ValueError:
            continue
        rel = _relative_du_path(chunk[tab + 1:], top)
        if rel is None:
            continue
        # du visits children before parents; the top record wins if a
        # duplicate ever appears, and the first value is the full total.
        if rel not in sizes:
            sizes[rel] = size

    if "" not in sizes:
        # No output at all: unreadable / vanished folder.
        if not sizes:
            return {
                "name": os.path.basename(top), "size": 0, "dir": True,
                "children": [], "unreadable": True,
            }
        sizes[""] = max(sizes.values())

    nodes = {}
    for rel, size in sizes.items():
        name = os.path.basename(top) if rel == "" else rel.rsplit("/", 1)[-1]
        nodes[rel] = {"name": name, "size": size, "dir": True, "children": []}

    for rel in sorted(nodes.keys(), key=lambda r: r.count("/") if r else -1):
        if rel == "":
            continue
        parent = rel.rsplit("/", 1)[0] if "/" in rel else ""
        pnode = nodes.get(parent) or nodes.get("")
        if pnode is not None and nodes[rel] is not pnode:
            pnode["children"].append(nodes[rel])

    return finalize_tree(nodes[""])


def finalize_tree(node):
    """Add the directory's own-files remainder and prune wide fan-outs."""
    if not node.get("dir"):
        return node
    children = []
    child_sum = 0
    for ch in node.get("children", []):
        finalize_tree(ch)
        children.append(ch)
        child_sum += ch.get("size", 0)

    own = node.get("size", 0) - child_sum
    if own > 0:
        children.append({
            "name": "files", "size": own, "dir": False, "synthetic": True,
        })

    children.sort(key=lambda c: c.get("size", 0), reverse=True)
    if len(children) > MAX_CHILDREN:
        kept = children[:MAX_CHILDREN - 1]
        rest = children[MAX_CHILDREN - 1:]
        other = sum(c.get("size", 0) for c in rest)
        if other > 0:
            kept.append({
                "name": "Other", "size": other, "dir": False, "synthetic": True,
            })
        children = kept

    node["children"] = children
    return node


def scan_one_dir(path, depth):
    node = scan_folder_du(path, depth)
    if node is None:
        return {
            "name": os.path.basename(path.rstrip("/")), "size": 0, "dir": True,
            "children": [], "unreadable": True,
        }
    return node


def direct_file_bytes(root, non_dirs):
    total = 0
    for path, st in non_dirs:
        # Allocated blocks match `du`; sparse files beat apparent size.
        blocks = getattr(st, "st_blocks", 0) or 0
        total += blocks * 512 if blocks else getattr(st, "st_size", 0)
    return total


def cmd_scan(target, depth, jobs):
    key, root, label = resolve_target(target)
    started = time.time()
    started_ms = int(started * 1000)

    try:
        entries = list(os.scandir(root))
        root_dev = os.stat(root).st_dev
    except OSError as exc:
        emit({"event": "error", "message": f"Cannot read {root}: {exc}"})
        return 1

    dirs = []
    non_dirs = []
    for ent in entries:
        try:
            st = ent.stat(follow_symlinks=False)
            if ent.is_dir(follow_symlinks=False):
                # `du -x` stays on the device of its starting folder, so a
                # top-level mountpoint would drag in a whole other volume
                # (e.g. /home when mapping /). Keep this map to the volume
                # that actually holds `root`; other volumes have their own
                # bars in the overview.
                if st.st_dev != root_dev:
                    continue
                dirs.append(ent.path)
                continue
            non_dirs.append((ent.path, st))
        except OSError:
            continue

    # Visible folders first (their names are what people recognise while
    # the map fills), hidden folders interleaved after, then a stable sort.
    visible = sorted([d for d in dirs if not os.path.basename(d).startswith(".")],
                     key=lambda p: os.path.basename(p).lower())
    hidden = sorted([d for d in dirs if os.path.basename(d).startswith(".")],
                    key=lambda p: os.path.basename(p).lower())
    ordered = []
    for i in range(max(len(visible), len(hidden))):
        if i < len(visible):
            ordered.append(visible[i])
        if i < len(hidden):
            ordered.append(hidden[i])

    direct = direct_file_bytes(root, non_dirs)
    total_items = len(ordered)
    emit({
        "event": "start", "target": key, "root": root, "label": label,
        "total": total_items, "startedAt": started_ms,
    })

    children = []
    done = 0
    if ordered:
        with ThreadPoolExecutor(max_workers=max(1, jobs)) as pool:
            futures = {pool.submit(scan_one_dir, p, depth): p for p in ordered}
            for fut in as_completed(futures):
                path = futures[fut]
                try:
                    node = fut.result()
                except Exception as exc:  # keep the scan alive on one bad dir
                    node = {
                        "name": os.path.basename(path.rstrip("/")), "size": 0,
                        "dir": True, "children": [], "unreadable": True,
                    }
                    emit({"event": "warning", "name": os.path.basename(path),
                          "message": str(exc)})
                children.append(node)
                done += 1
                emit({
                    "event": "progress", "target": key, "done": done,
                    "total": total_items, "name": node["name"],
                    "size": node.get("size", 0),
                    "unreadable": bool(node.get("unreadable")),
                })

    skipped = [c.get("name", "?") for c in children if c.get("unreadable")]
    tree = {
        "name": label, "size": direct + sum(c.get("size", 0) for c in children),
        "dir": True, "children": children,
    }
    # Root keeps its own leftover (loose top-level files) and applies the
    # same wide-fan-out pruning as every other folder.
    finalize_tree(tree)

    elapsed_ms = int((time.time() - started) * 1000)
    scanned_at = int(time.time() * 1000)
    cache = {
        "version": VERSION, "target": key, "label": label, "root": root,
        "scannedAt": scanned_at, "elapsedMs": elapsed_ms,
        "size": tree.get("size", 0), "skipped": skipped, "tree": tree,
    }
    try:
        os.makedirs(STATE_DIR, exist_ok=True)
        path = cache_path(key)
        tmp = f"{path}.tmp.{os.getpid()}"
        with open(tmp, "w", encoding="utf-8") as f:
            json.dump(cache, f, separators=(",", ":"), ensure_ascii=False)
        os.replace(tmp, path)
    except OSError as exc:
        emit({"event": "error", "message": f"Cannot write cache: {exc}"})
        return 1

    emit({
        "event": "done", "target": key, "cache": cache_path(key),
        "size": tree.get("size", 0), "elapsedMs": elapsed_ms,
        "scannedAt": scanned_at, "scanned": total_items, "skipped": skipped,
    })
    return 0


# ───────────────────────────── CLI ─────────────────────────────

def main(argv=None):
    parser = argparse.ArgumentParser(description="Storage overview / treemap helper")
    sub = parser.add_subparsers(dest="cmd", required=True)

    sub.add_parser("overview")

    scan = sub.add_parser("scan")
    scan.add_argument("target")
    scan.add_argument("--depth", type=int, default=DEFAULT_DEPTH)
    scan.add_argument("--jobs", type=int, default=DEFAULT_JOBS)

    cp = sub.add_parser("cache-path")
    cp.add_argument("target")

    rc = sub.add_parser("read-cache")
    rc.add_argument("target")

    args = parser.parse_args(argv)
    if args.cmd == "overview":
        return cmd_overview()
    if args.cmd == "scan":
        return cmd_scan(args.target, max(0, min(8, args.depth)), args.jobs)
    if args.cmd == "cache-path":
        print(cache_path(resolve_target(args.target)[0]))
        return 0
    if args.cmd == "read-cache":
        try:
            with open(cache_path(resolve_target(args.target)[0]), "r",
                      encoding="utf-8") as f:
                sys.stdout.write(f.read())
        except OSError:
            return 1
        return 0
    parser.print_help()
    return 2


if __name__ == "__main__":
    sys.exit(main())
