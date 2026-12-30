#!/usr/bin/env python3
"""Flatten a RetroNAS ROM tree into a RomM platform folder.

CLI (existing callers keep working):

    flatten-romdir [--dryrun] <source_directory> <flat_directory>

Written for RetroNAS. The previous installer downloaded
minorOffense/romdirflattener, which is GPL-2.0; this replacement is original
MIT-licensed code and does not reuse that script.

Behaviour:
- Match extensions without regard to case.
- Accept console extensions plus computer disk, optical, and archive formats.
- Skip files that belong to a child system folder (for example
  microsoft/windows/windows3x is not linked into the parent win platform).
- Keep multi-disk sets together in a game folder. RomM treats each top-level
  folder in a platform directory as one multi-file ROM.
- On a basename collision, keep every file. Unique names stay flat; colliding
  names go into a game folder named after the source parent.
- Create hardlinks only. Never copy, delete, or overwrite.
- Idempotent: an existing hardlink or identical file is left alone.
"""
from __future__ import annotations

import argparse
import errno
import hashlib
import os
import re
import sys
from collections import defaultdict
from pathlib import Path

# Console extensions from the previous flattener, plus computer formats used
# by DOS, Windows, Classic Mac OS, Mac OS X, Apple II, OS/2, and network OS
# install media.
ALLOWED_EXTENSIONS = {
    # previous console set
    ".a26", ".a52", ".a78", ".adf", ".adfd", ".agb", ".bin", ".chd", ".col",
    ".crt", ".cue", ".d64", ".dms", ".fds", ".fig", ".gb", ".gba", ".gbc",
    ".gen", ".gg", ".g64", ".img", ".iso", ".j64", ".lnx", ".mdf", ".mds",
    ".md", ".nes", ".n64", ".nds", ".ngc", ".ngp", ".pce", ".prg", ".rom",
    ".sfc", ".smd", ".smc", ".sms", ".t64", ".tap", ".v64", ".vb", ".wad",
    ".wsc", ".ws", ".z64", ".zip", ".7z", ".rar",
    # DOS / Windows floppy and disk images
    ".ima", ".vfd", ".dsk", ".hdm", ".flp", ".xdf", ".fdi",
    ".td0", ".imd", ".86f", ".ipf", ".ctr", ".raw",
    # hard disk / VM images
    ".vhd", ".vhdx", ".vmdk", ".qcow2", ".qcow", ".hdd", ".hdi", ".nhd",
    # Classic Mac / Mac OS X
    ".hda", ".hfv", ".image", ".dmg", ".toast", ".cdr", ".sit", ".sitx",
    ".hqx", ".smi", ".dart", ".dc42",
    # Apple II
    ".po", ".2mg", ".2img", ".woz", ".nib", ".do", ".hdv",
    # optical companions
    ".ccd", ".sub", ".nrg", ".isz", ".mdx",
    # OS/2, NetWare, install media already covered by iso/img/vhd
}

DISK_NAME_RE = re.compile(
    r"(?i)^(.*?)(?:[\s._-]*(?:disk|disc|diskette)[\s._-]*(\d+)"
    r"(?:[\s._-]*of[\s._-]*\d+)?)(.*)$"
)

SRC_LINE_RE = re.compile(r"^\s+-\s+src:\s+(\S+)\s*$")


def file_extension(path: Path) -> str:
    return path.suffix.lower()


def allowed(path: Path) -> bool:
    ext = file_extension(path)
    return bool(ext) and ext in ALLOWED_EXTENSIONS


def sha256_file(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as handle:
        for chunk in iter(lambda: handle.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def same_inode(left: Path, right: Path) -> bool:
    try:
        return left.stat().st_ino == right.stat().st_ino and left.stat().st_dev == right.stat().st_dev
    except OSError:
        return False


def load_system_srcs(systems_map: Path | None) -> list[str]:
    candidates = []
    if systems_map is not None:
        candidates.append(systems_map)
    env_map = os.environ.get("RETRONAS_SYSTEMS_MAP")
    if env_map:
        candidates.append(Path(env_map))
    here = Path(__file__).resolve()
    candidates.extend(
        [
            here.parent.parent / "ansible" / "retronas_systems.yml",
            Path("/opt/retronas/ansible/retronas_systems.yml"),
        ]
    )
    for candidate in candidates:
        if candidate.is_file():
            srcs = []
            for line in candidate.read_text(encoding="utf-8", errors="replace").splitlines():
                match = SRC_LINE_RE.match(line)
                if match:
                    srcs.append(match.group(1).strip("'\""))
            if srcs:
                return srcs
    return []


def infer_system_src(source_dir: Path, srcs: list[str]) -> str | None:
    text = str(source_dir.resolve()).replace("\\", "/")
    best = None
    for src in srcs:
        needle = "/" + src
        if text.endswith(needle) or text.endswith("/roms/" + src):
            if best is None or len(src) > len(best):
                best = src
    return best


def child_prefixes(system_src: str | None, srcs: list[str]) -> list[str]:
    if not system_src:
        return []
    prefix = system_src + "/"
    children = []
    for src in srcs:
        if src.startswith(prefix):
            children.append(src[len(prefix) :])
    return children


def under_child(relative: Path, children: list[str]) -> bool:
    rel = relative.as_posix()
    for child in children:
        if rel == child or rel.startswith(child + "/"):
            return True
    return False


def disk_group_key(filename: str) -> str | None:
    stem = Path(filename).stem
    match = DISK_NAME_RE.match(stem)
    if not match:
        return None
    prefix = (match.group(1) + match.group(3)).strip(" ._-")
    return prefix.lower() if prefix else stem.lower()


def safe_folder_name(name: str) -> str:
    cleaned = name.replace("/", " - ").replace("\\", " - ").strip()
    return cleaned or "set"


def plan_destinations(
    files: list[tuple[Path, Path]],
) -> list[tuple[Path, Path, str]]:
    """Return (source, dest_relative, reason) for each file.

    dest_relative is relative to the flat directory.
    """
    by_parent: dict[str, list[tuple[Path, Path]]] = defaultdict(list)
    for source, relative in files:
        parent = relative.parent.as_posix()
        if parent == ".":
            parent = ""
        by_parent[parent].append((source, relative))

    set_members: dict[Path, str] = {}

    for parent, members in by_parent.items():
        if parent and len(members) >= 2:
            folder = safe_folder_name(parent.split("/")[0])
            for source, _relative in members:
                set_members[source] = folder
            continue
        if not parent:
            groups: dict[str, list[Path]] = defaultdict(list)
            for source, relative in members:
                key = disk_group_key(relative.name)
                if key:
                    groups[key].append(source)
            for key, grouped in groups.items():
                if len(grouped) >= 2:
                    folder = safe_folder_name(key)
                    for source in grouped:
                        set_members[source] = folder

    basename_counts: dict[str, int] = defaultdict(int)
    for _source, relative in files:
        basename_counts[relative.name.lower()] += 1

    planned: list[tuple[Path, Path, str]] = []
    used_flat: dict[str, Path] = {}

    for source, relative in files:
        if source in set_members:
            folder = set_members[source]
            parent = relative.parent.as_posix()
            if parent in {".", ""}:
                dest_rel = Path(folder) / relative.name
            else:
                # Keep the source folder layout so RomM sees one multi-file ROM.
                dest_rel = relative
            planned.append((source, dest_rel, "multi-file set"))
            continue

        base = relative.name
        key = base.lower()
        parent = relative.parent.as_posix()
        if parent == ".":
            parent = ""
        if basename_counts[key] == 1 and key not in used_flat:
            planned.append((source, Path(base), "unique basename"))
            used_flat[key] = source
            continue

        if parent:
            folder = safe_folder_name(parent.split("/")[0])
            dest_rel = Path(folder) / base
        else:
            digest = hashlib.sha256(relative.as_posix().encode("utf-8")).hexdigest()[:8]
            dest_rel = Path(f"{Path(base).stem}-{digest}") / base
        planned.append((source, dest_rel, "basename collision"))

    return planned


def collect_files(source_dir: Path, children: list[str]) -> list[tuple[Path, Path]]:
    found: list[tuple[Path, Path]] = []
    for dirpath, dirnames, filenames in os.walk(source_dir):
        current = Path(dirpath)
        relative_dir = current.relative_to(source_dir)
        # Do not descend into child system folders.
        keep = []
        for name in dirnames:
            child_rel = (relative_dir / name) if relative_dir.as_posix() != "." else Path(name)
            if under_child(child_rel, children):
                continue
            keep.append(name)
        dirnames[:] = keep
        if relative_dir.as_posix() != "." and under_child(relative_dir, children):
            continue
        for name in filenames:
            path = current / name
            if not path.is_file():
                continue
            relative = path.relative_to(source_dir)
            if under_child(relative, children):
                continue
            if allowed(path):
                found.append((path, relative))
    found.sort(key=lambda item: item[1].as_posix().lower())
    return found


def link_one(source: Path, dest: Path, dryrun: bool) -> tuple[str, str]:
    if dest.exists() or dest.is_symlink():
        if dest.is_file() and same_inode(source, dest):
            return "skip", "already linked"
        if dest.is_file():
            try:
                if sha256_file(source) == sha256_file(dest):
                    return "skip", "already present with same hash"
            except OSError as exc:
                return "error", f"could not compare existing file: {exc}"
            return "conflict", "destination exists and differs; left unchanged"
        return "conflict", "destination exists and is not a regular file; left unchanged"

    if dryrun:
        return "plan", "would hardlink"

    dest.parent.mkdir(parents=True, exist_ok=True)
    try:
        os.link(source, dest)
    except OSError as exc:
        if exc.errno == errno.EXDEV:
            return (
                "error",
                "hardlink failed across filesystems; not copying "
                f"{source} -> {dest}",
            )
        return "error", f"hardlink failed: {exc}"
    return "link", "hardlinked"


def parse_args(argv: list[str]) -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        prog="flatten-romdir",
        description="Hardlink ROM files into a flat RomM platform folder.",
    )
    parser.add_argument("--dryrun", action="store_true", help="print actions without writing")
    parser.add_argument(
        "--systems-map",
        type=Path,
        default=None,
        help="optional retronas_systems.yml used to exclude child systems",
    )
    parser.add_argument("source_directory")
    parser.add_argument("flat_directory")
    return parser.parse_args(argv)


def main(argv: list[str] | None = None) -> int:
    args = parse_args(sys.argv[1:] if argv is None else argv)
    source_dir = Path(args.source_directory)
    flat_dir = Path(args.flat_directory)

    if not source_dir.is_dir():
        print(
            f"Error: Source directory '{source_dir}' does not exist or is not a directory.",
            file=sys.stderr,
        )
        return 2
    if not flat_dir.is_dir():
        print(
            f"Error: Flat directory '{flat_dir}' does not exist or is not a directory.",
            file=sys.stderr,
        )
        return 3

    srcs = load_system_srcs(args.systems_map)
    system_src = infer_system_src(source_dir, srcs)
    children = child_prefixes(system_src, srcs)
    files = collect_files(source_dir, children)
    planned = plan_destinations(files)

    errors = 0
    for source, dest_rel, reason in planned:
        dest = flat_dir / dest_rel
        # If a unique flatten would collide with a file already on disk, keep
        # this file in a game folder instead of dropping it.
        if dest_rel.parent.as_posix() in {".", ""} and dest.exists() and dest.is_file():
            if not same_inode(source, dest):
                try:
                    identical = sha256_file(source) == sha256_file(dest)
                except OSError:
                    identical = False
                if not identical:
                    parent = source.parent.relative_to(source_dir).as_posix()
                    if parent in {".", ""}:
                        digest = hashlib.sha256(str(source).encode("utf-8")).hexdigest()[:8]
                        dest_rel = Path(f"{source.stem}-{digest}") / source.name
                    else:
                        dest_rel = Path(safe_folder_name(parent.split("/")[0])) / source.name
                    dest = flat_dir / dest_rel
                    reason = "basename collision with existing file"

        status, detail = link_one(source, dest, args.dryrun)
        if args.dryrun or status in {"error", "conflict", "plan"}:
            print(f"{status}: '{source}' -> '{dest}' ({reason}; {detail})")
        if status == "error":
            errors += 1
            print(detail, file=sys.stderr)
    return 1 if errors else 0


if __name__ == "__main__":
    raise SystemExit(main())
