#!/usr/bin/env python3
"""Repo integrity checks for CI.

- config/menu/install.json and config/menu/services.json are valid JSON and
  their item indices are strictly sequential (001, 002, ... / 01, 02, ...).
- ansible/retronas_vars.yml.default parses as YAML with no duplicate keys.
- docs/modules.json (the GitHub Pages catalog) matches what
  scripts/build-docs-catalog.py generates from config/menu/install.json.

Standard library plus PyYAML. Exit status 1 on any failure.
"""
import json
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
errors = []


def ok(msg):
    print(f"OK   {msg}")


def fail(msg):
    errors.append(msg)
    print(f"FAIL {msg}")


def check_menu(rel, width):
    path = ROOT / rel
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, ValueError) as exc:
        fail(f"{rel}: invalid JSON: {exc}")
        return
    try:
        items = data["menu"]["items"]
    except (KeyError, TypeError):
        fail(f"{rel}: missing menu.items")
        return
    bad = []
    for n, item in enumerate(items, 1):
        want = f"{n:0{width}d}"
        got = item.get("index") if isinstance(item, dict) else None
        if got != want:
            bad.append(f"position {n}: index {got!r}, expected {want!r}")
    if bad:
        for b in bad[:20]:
            fail(f"{rel}: {b}")
    else:
        ok(f"{rel}: valid JSON, {len(items)} items, indices sequential")


def check_vars_duplicates(rel="ansible/retronas_vars.yml.default"):
    try:
        import yaml
    except ImportError:
        fail("PyYAML is required (pip install pyyaml)")
        return

    dups = []

    class Loader(yaml.SafeLoader):
        pass

    def mapping(loader, node, deep=False):
        seen = set()
        for key_node, _ in node.value:
            key = loader.construct_object(key_node, deep=deep)
            try:
                hash(key)
            except TypeError:
                key = str(key)
            if key in seen:
                dups.append(f"{key!r} at line {key_node.start_mark.line + 1}")
            seen.add(key)
        return yaml.SafeLoader.construct_mapping(loader, node, deep)

    Loader.add_constructor(yaml.resolver.BaseResolver.DEFAULT_MAPPING_TAG, mapping)
    path = ROOT / rel
    try:
        list(yaml.load_all(path.read_text(encoding="utf-8"), Loader=Loader))
    except yaml.YAMLError as exc:
        fail(f"{rel}: YAML parse error: {exc}")
        return
    if dups:
        for d in dups:
            fail(f"{rel}: duplicate key {d}")
    else:
        ok(f"{rel}: valid YAML, no duplicate keys")


def check_catalog():
    script = ROOT / "scripts" / "build-docs-catalog.py"
    committed = ROOT / "docs" / "modules.json"
    chk = subprocess.run([sys.executable, str(script), "--check"], cwd=ROOT,
                         capture_output=True, text=True)
    if chk.returncode != 0:
        fail(f"build-docs-catalog.py --check failed: {chk.stderr.strip()}")
        return
    with tempfile.TemporaryDirectory() as tmp:
        out = Path(tmp) / "modules.json"
        gen = subprocess.run([sys.executable, str(script), "--output", str(out)],
                             cwd=ROOT, capture_output=True, text=True)
        if gen.returncode != 0:
            fail(f"build-docs-catalog.py failed: {gen.stderr.strip()}")
            return
        if not committed.exists():
            fail("docs/modules.json is missing")
            return
        if out.read_bytes() != committed.read_bytes():
            fail("docs/modules.json is out of date with config/menu/install.json; "
                 "run: python3 scripts/build-docs-catalog.py")
            return
    ok(f"docs/modules.json matches install.json ({chk.stdout.strip()} modules)")


def main():
    check_menu("config/menu/install.json", 3)
    check_menu("config/menu/services.json", 2)
    check_vars_duplicates()
    check_catalog()
    if errors:
        print(f"\n{len(errors)} problem(s) found")
        return 1
    print("\nAll repo integrity checks passed")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
