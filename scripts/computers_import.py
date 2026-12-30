#!/usr/bin/env python3
"""Hardlink a Computers/-style tree into the RetroNAS roms/ layout.

Dry-run is the default. Pass --apply to create hardlinks. Source files are
never moved, deleted, or overwritten. A CSV log is always written.

Optional DAT verification reuses igir and any cached No-Intro / Redump / TOSEC
DATs from ROM Import DAT mode when those tools and files are already present.
"""
from __future__ import annotations

import argparse
import csv
import datetime as dt
import errno
import os
import shutil
import subprocess
import sys
from pathlib import Path

DEFAULT_MAP_CANDIDATES = (
    Path("/etc/retronas/computers-folder-map.yml"),
    Path("/opt/retronas/config/computers-folder-map.yml"),
)


def load_simple_map(path: Path) -> dict[str, str]:
    """Parse the folders: mapping without requiring PyYAML."""
    mapping: dict[str, str] = {}
    in_folders = False
    for raw in path.read_text(encoding="utf-8").splitlines():
        line = raw.split("#", 1)[0].rstrip()
        if not line.strip():
            continue
        if line.startswith("folders:"):
            in_folders = True
            continue
        if line.endswith(":") and not line.startswith(" ") and not line.startswith("\t"):
            in_folders = False
            continue
        if not in_folders:
            continue
        if ":" not in line:
            continue
        key, value = line.split(":", 1)
        key = key.strip().strip("'\"")
        value = value.strip().strip("'\"")
        if key and value:
            mapping[key.lower()] = value
    return mapping


def default_source(retronas_path: Path) -> Path:
    for name in ("Computers", "computers"):
        candidate = retronas_path / name
        if candidate.is_dir():
            return candidate
    return retronas_path / "Computers"


def iter_files(root: Path):
    for dirpath, dirnames, filenames in os.walk(root):
        dirnames[:] = [name for name in dirnames if not name.startswith(".")]
        for name in filenames:
            if name.startswith("."):
                continue
            path = Path(dirpath) / name
            if path.is_file():
                yield path


def same_inode(left: Path, right: Path) -> bool:
    try:
        ls = left.stat()
        rs = right.stat()
        return ls.st_ino == rs.st_ino and ls.st_dev == rs.st_dev
    except OSError:
        return False


def hardlink(source: Path, dest: Path) -> tuple[str, str]:
    if dest.exists() or dest.is_symlink():
        if dest.is_file() and same_inode(source, dest):
            return "skip", "already linked"
        return "skip", "destination exists; left unchanged"
    dest.parent.mkdir(parents=True, exist_ok=True)
    try:
        os.link(source, dest)
    except OSError as exc:
        if exc.errno == errno.EXDEV:
            return (
                "error",
                "hardlink failed across filesystems; not copying",
            )
        return "error", f"hardlink failed: {exc}"
    return "link", "hardlinked"


def find_igir() -> str | None:
    env = os.environ.get("IGIR_BIN")
    if env and Path(env).is_file():
        return env
    for candidate in (
        Path("/opt/retronas/bin/igir"),
        Path(shutil.which("igir") or ""),
    ):
        if candidate and Path(candidate).is_file():
            return str(candidate)
    return None


def load_dat_map() -> dict[str, list[str]]:
    """Read DAT filenames from the existing ROM Import DAT mapping."""
    candidates = [
        Path("/opt/retronas/ansible/retronas_romimport_dat.yml"),
        Path(__file__).resolve().parent.parent / "ansible" / "retronas_romimport_dat.yml",
    ]
    mapped: dict[str, list[str]] = {}
    for path in candidates:
        if not path.is_file():
            continue
        current = None
        for raw in path.read_text(encoding="utf-8").splitlines():
            line = raw.split("#", 1)[0].rstrip()
            if "src:" in line:
                current = line.split("src:", 1)[1].split(",", 1)[0].strip().strip("'\"")
                mapped.setdefault(current, [])
            if current and ".dat" in line.lower():
                for part in line.replace("[", " ").replace("]", " ").replace(",", " ").split():
                    name = part.strip().strip("'\"")
                    if name.lower().endswith(".dat"):
                        mapped[current].append(name)
        if mapped:
            return mapped
    return mapped


def find_dats(system_src: str, retronas_path: Path) -> list[Path]:
    found: list[Path] = []
    custom = retronas_path / "romimport-dat" / "dats" / "custom" / system_src
    if custom.is_dir():
        found.extend(sorted(custom.glob("*.dat")))
        found.extend(sorted(custom.glob("*.xml")))
    cache_roots = [
        retronas_path / "romimport-dat" / "dats" / "tosec",
        retronas_path / "romimport-dat" / "dats" / "redump",
        retronas_path / "romimport-dat" / "dats" / "libretro",
        retronas_path / "romimport-dat" / "dats" / "nointro",
    ]
    mapped_names = load_dat_map()
    names = mapped_names.get(system_src, [])
    for root in cache_roots:
        if not root.is_dir():
            continue
        for name in names:
            candidate = root / name
            if candidate.is_file():
                found.append(candidate)
    # Deduplicate while preserving order.
    unique: list[Path] = []
    seen = set()
    for path in found:
        key = str(path)
        if key not in seen:
            seen.add(key)
            unique.append(path)
    return unique


def verify_dat(igir: str, system_src: str, roms_dir: Path, dats: list[Path]) -> tuple[str, str]:
    if not dats:
        return "skip", "no Redump/TOSEC/custom DAT available for this system"
    cmd = [igir, "test"]
    for dat in dats:
        cmd.extend(["--dat", str(dat)])
    cmd.extend(["--input", str(roms_dir / system_src)])
    try:
        proc = subprocess.run(cmd, capture_output=True, text=True, check=False)
    except OSError as exc:
        return "error", f"igir failed to start: {exc}"
    if proc.returncode == 0:
        return "ok", "igir test passed"
    detail = (proc.stdout + proc.stderr).strip().splitlines()
    tail = detail[-1] if detail else f"exit {proc.returncode}"
    return "mismatch", tail


def parse_args(argv: list[str]) -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        description="Hardlink Computers/ folders into RetroNAS roms/. Dry-run by default."
    )
    parser.add_argument("--apply", action="store_true", help="create hardlinks (default is dry-run)")
    parser.add_argument("--source", type=Path, help="Computers-style source tree")
    parser.add_argument("--map", dest="map_file", type=Path, help="folder mapping YAML")
    parser.add_argument("--roms", type=Path, help="RetroNAS roms directory")
    parser.add_argument("--csv", type=Path, help="CSV log path")
    parser.add_argument("--verify-dat", action="store_true", help="run igir test when DATs exist")
    parser.add_argument(
        "--retronas-path",
        type=Path,
        default=Path(os.environ.get("RETRONAS_PATH", "/data/retronas")),
    )
    return parser.parse_args(argv)


def resolve_map(path: Path | None) -> Path:
    if path is not None:
        return path
    env = os.environ.get("RETRONAS_COMPUTERS_MAP")
    if env:
        return Path(env)
    here = Path(__file__).resolve().parent.parent / "config" / "computers-folder-map.yml"
    for candidate in (*DEFAULT_MAP_CANDIDATES, here):
        if candidate.is_file():
            return candidate
    raise FileNotFoundError("computers folder mapping file not found")


def main(argv: list[str] | None = None) -> int:
    args = parse_args(sys.argv[1:] if argv is None else argv)
    retronas_path = args.retronas_path
    source = args.source or default_source(retronas_path)
    roms = args.roms or (retronas_path / "roms")
    map_file = resolve_map(args.map_file)
    mapping = load_simple_map(map_file)
    stamp = dt.datetime.now(dt.timezone.utc).strftime("%Y%m%dT%H%M%SZ")
    csv_path = args.csv or (retronas_path / "computers-import" / f"import-{stamp}.csv")

    if not source.is_dir():
        print(f"ERROR: source directory not found: {source}", file=sys.stderr)
        return 2

    csv_path.parent.mkdir(parents=True, exist_ok=True)
    rows = []
    errors = 0
    planned_systems: set[str] = set()

    children = sorted([path for path in source.iterdir() if path.is_dir()], key=lambda p: p.name.lower())
    unmatched = []
    for folder in children:
        system_src = mapping.get(folder.name.lower())
        if not system_src:
            unmatched.append(folder.name)
            rows.append(
                {
                    "timestamp": stamp,
                    "mode": "apply" if args.apply else "dry-run",
                    "action": "unmap",
                    "source": str(folder),
                    "dest": "",
                    "status": "skip",
                    "detail": "folder name is not in the mapping file",
                }
            )
            continue
        planned_systems.add(system_src)
        for file_path in iter_files(folder):
            relative = file_path.relative_to(folder)
            dest = roms / system_src / relative
            if args.apply:
                status, detail = hardlink(file_path, dest)
                action = "link"
            else:
                if dest.exists() and dest.is_file() and same_inode(file_path, dest):
                    status, detail = "skip", "already linked"
                elif dest.exists():
                    status, detail = "skip", "destination exists; left unchanged"
                else:
                    status, detail = "plan", "would hardlink"
                action = "dry-run"
            if status == "error":
                errors += 1
            rows.append(
                {
                    "timestamp": stamp,
                    "mode": "apply" if args.apply else "dry-run",
                    "action": action,
                    "source": str(file_path),
                    "dest": str(dest),
                    "status": status,
                    "detail": detail,
                }
            )

    if args.verify_dat:
        igir = find_igir()
        if not igir:
            rows.append(
                {
                    "timestamp": stamp,
                    "mode": "apply" if args.apply else "dry-run",
                    "action": "verify-dat",
                    "source": "",
                    "dest": "",
                    "status": "skip",
                    "detail": "igir is not installed; install ROM Import DAT mode to enable verification",
                }
            )
        else:
            for system_src in sorted(planned_systems):
                dats = find_dats(system_src, retronas_path)
                status, detail = verify_dat(igir, system_src, roms, dats)
                rows.append(
                    {
                        "timestamp": stamp,
                        "mode": "apply" if args.apply else "dry-run",
                        "action": "verify-dat",
                        "source": str(roms / system_src),
                        "dest": ";".join(str(d) for d in dats),
                        "status": status,
                        "detail": detail,
                    }
                )

    fieldnames = ["timestamp", "mode", "action", "source", "dest", "status", "detail"]
    with csv_path.open("w", encoding="utf-8", newline="") as handle:
        writer = csv.DictWriter(handle, fieldnames=fieldnames)
        writer.writeheader()
        writer.writerows(rows)

    mode = "APPLY" if args.apply else "DRY-RUN"
    print(f"{mode}: {len(rows)} log rows, CSV {csv_path}")
    if unmatched:
        print("Unmapped folders: " + ", ".join(unmatched))
    if not args.apply:
        print("No files were linked. Re-run with --apply to hardlink.")
    return 1 if errors else 0


if __name__ == "__main__":
    raise SystemExit(main())
