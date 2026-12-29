#!/usr/bin/env python3
"""Build a data-driven Cockpit catalog from RetroNAS menu JSON.

The terminal menus in config/menu/*.json are the source of truth. This
generator walks those files so new modules and helper actions appear in the
Cockpit plugin without a separate page list.

Standard library only. Used by the plugin helper and by offline tests.
"""
from __future__ import annotations

import argparse
import importlib.util
import json
import sys
from pathlib import Path
from typing import Any

REPO_ROOT = Path(__file__).resolve().parents[2]
DEFAULT_MENU_DIR = REPO_ROOT / "config" / "menu"

SERVICE_TYPES = {
    "service_status",
    "service_start",
    "service_stop",
    "service_restart",
    "service_enable_start",
    "service_disable_stop",
    "service_start_follow",
}

SKIP_COMMANDS = {"EXIT_OK", "EXIT_CANCEL", ""}
NAV_PAGES = (
    ("dashboard", "Dashboard"),
    ("modules", "Modules"),
    ("services", "Services"),
    ("configuration", "Configuration"),
    ("tools", "Tools"),
    ("updates", "Updates"),
    ("logs", "Logs"),
    ("menus", "Menus"),
    ("mobile", "Mobile"),
)

# Form / modal helpers that need field values from the Cockpit UI.
FORM_FIELDS: dict[str, list[dict[str, str]]] = {
    "retronas_password": [
        {"name": "password", "label": "Password", "type": "password"},
        {"name": "password2", "label": "Repeat password", "type": "password"},
    ],
    "wifi_password": [
        {"name": "password", "label": "Wi-Fi password", "type": "password"},
        {"name": "password2", "label": "Repeat password", "type": "password"},
    ],
    "retronas_fixperms": [
        {"name": "dir", "label": "Directory (or all)", "type": "text", "default": "all"},
    ],
    "profiles": [
        {"name": "profile", "label": "Profile name", "type": "text"},
    ],
    "romimportsystem": [
        {"name": "system", "label": "System id", "type": "text"},
    ],
    "romverifysystem": [
        {"name": "system", "label": "System id", "type": "text"},
    ],
    "romimportdatsystem": [
        {"name": "system", "label": "System id", "type": "text"},
    ],
    "tcpser_edit": [
        {"name": "device", "label": "Device", "type": "text", "default": "/dev/ttyUSB0"},
        {"name": "listen", "label": "Listen port", "type": "text", "default": "23456"},
        {"name": "speed", "label": "Speed", "type": "text", "default": "9600"},
        {"name": "init", "label": "Init string", "type": "text", "default": "Z"},
        {"name": "addn", "label": "Additional", "type": "text"},
        {"name": "mode", "label": "Mode", "type": "text", "default": "PHYSICAL"},
    ],
    "tcpser_status": [
        {"name": "listen", "label": "Listen port", "type": "text"},
    ],
    "adtpro_serial_edit": [
        {"name": "device", "label": "Comm port device", "type": "text"},
        {"name": "speed", "label": "Comm port speed", "type": "text"},
        {"name": "bspeed", "label": "Bootstrap speed", "type": "text"},
        {"name": "bpacing", "label": "Bootstrap pacing", "type": "text"},
        {"name": "handshake", "label": "Hardware handshaking", "type": "text"},
    ],
    "adtpro_ethernet_edit": [
        {"name": "port", "label": "Listen port", "type": "text"},
    ],
    "adtpro_localhost_edit": [
        {"name": "host", "label": "Remote host", "type": "text"},
        {"name": "port", "label": "Remote port", "type": "text"},
    ],
    "dexdrive_serial_edit": [
        {"name": "device", "label": "Serial device", "type": "text", "default": "/dev/ttyUSB0"},
    ],
    "dexdrive_memcards": [
        {"name": "memcard", "label": "Memory card file", "type": "text"},
    ],
    "zterm_edit": [
        {"name": "device", "label": "Device", "type": "text"},
        {"name": "speed", "label": "Speed", "type": "text"},
        {"name": "addn", "label": "Additional", "type": "text"},
    ],
}

STATIC_FIELDS: dict[str, list[dict[str, str]]] = {
    "firewalld-zones-config": [
        {"name": "action", "label": "Action", "type": "select",
         "options": "show,list,set,check,reset", "default": "show"},
        {"name": "retro", "label": "Retro interfaces", "type": "text"},
        {"name": "modern", "label": "Modern interfaces", "type": "text"},
        {"name": "mgmt", "label": "Management interfaces", "type": "text"},
        {"name": "exclusive", "label": "Exclusive ssh/cockpit", "type": "select",
         "options": ",exclusive,no-exclusive"},
        {"name": "apply", "label": "Apply now", "type": "checkbox"},
        {"name": "yes", "label": "Confirm without prompt", "type": "checkbox"},
        {"name": "allow_lockout", "label": "Allow lockout (console only)", "type": "checkbox"},
    ],
    "git-switch-branch": [
        {"name": "branch", "label": "Branch", "type": "text"},
        {"name": "yes", "label": "Confirm switch", "type": "checkbox"},
    ],
    "update-passwd": [
        {"name": "password", "label": "Password", "type": "password"},
    ],
    "wifi-update-passwd": [
        {"name": "password", "label": "Wi-Fi password", "type": "password"},
    ],
    "set-top-level-dir": [
        {"name": "path", "label": "Directory", "type": "text"},
    ],
    "romimport-clean": [
        {"name": "confirm", "label": "Type DELETE to confirm cleanup", "type": "text"},
    ],
    "romimport-dat-menu": [
        {"name": "yes", "label": "Confirm Hasheous lookup", "type": "checkbox"},
    ],
    "permissions": [
        {"name": "dir", "label": "Directory (or all)", "type": "text", "default": "all"},
    ],
    "save-vault": [
        {"name": "action", "label": "Action", "type": "select",
         "options": "status,init,ingest,snapshot,list,browse,restore,convert,identify,formats",
         "default": "status"},
        {"name": "src", "label": "Source path or snapshot", "type": "text"},
        {"name": "dst", "label": "Destination path", "type": "text"},
        {"name": "json", "label": "JSON output", "type": "checkbox"},
    ],
}

DIALOG_INPUT_FIELDS: dict[str, list[dict[str, str]]] = {
    "update-user": [{"name": "value", "label": "Username", "type": "text"}],
    "update-group": [{"name": "value", "label": "Group", "type": "text"}],
    "set-top-level-dir": [{"name": "value", "label": "Data directory", "type": "text"}],
}


def _load_docs_catalog():
    path = REPO_ROOT / "scripts" / "build-docs-catalog.py"
    spec = importlib.util.spec_from_file_location("build_docs_catalog", path)
    if spec is None or spec.loader is None:
        raise RuntimeError(f"cannot load {path}")
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def load_json(path: Path) -> dict[str, Any]:
    with path.open(encoding="utf-8") as handle:
        data = json.load(handle)
    if not isinstance(data, dict):
        raise ValueError(f"{path} is not a JSON object")
    return data


def menu_files(menu_dir: Path) -> list[Path]:
    return sorted(p for p in menu_dir.glob("*.json") if p.is_file())


def is_back(item: dict[str, Any]) -> bool:
    title = (item.get("title") or "").strip().lower()
    command = (item.get("command") or "").strip()
    return title == "back" or command in {"EXIT_OK", "EXIT_CANCEL"}


def item_fields(item: dict[str, Any]) -> list[dict[str, str]]:
    command = (item.get("command") or "").strip()
    itype = (item.get("type") or "").strip()
    if itype == "dialog_input":
        if command in DIALOG_INPUT_FIELDS:
            return list(DIALOG_INPUT_FIELDS[command])
        return [{"name": "value", "label": item.get("title") or command, "type": "text"}]
    if command in FORM_FIELDS:
        return list(FORM_FIELDS[command])
    if command in STATIC_FIELDS:
        return list(STATIC_FIELDS[command])
    args = (item.get("args") or "")
    if "configure --interactive" in args or command == "ai-lookup":
        if "configure" in args:
            return [
                {"name": "mode", "label": "Mode", "type": "select",
                 "options": "existing,local-docker", "default": "existing"},
                {"name": "searxng_url", "label": "SearXNG URL", "type": "text"},
                {"name": "llm_url", "label": "LLM URL", "type": "text"},
                {"name": "llm_model", "label": "LLM model", "type": "text"},
                {"name": "llm_api_key", "label": "LLM API key", "type": "password"},
            ]
    if itype in {"modal", "form"} and command:
        return [{"name": "value", "label": "Value", "type": "text"}]
    return []


def needs_confirm(item: dict[str, Any]) -> bool:
    args = item.get("args") or ""
    command = item.get("command") or ""
    blob = f"{command} {args} {item.get('description') or ''}".lower()
    return any(token in blob for token in ("delete", "clean", "hasheous", "lockout"))


def normalize_item(menu_id: str, item: dict[str, Any]) -> dict[str, Any]:
    command = (item.get("command") or "").strip()
    itype = (item.get("type") or "").strip()
    target_menu = ""
    if itype == "dialog" and command:
        target_menu = command
    fields = item_fields(item)
    return {
        "menu": menu_id,
        "index": item.get("index") or "",
        "title": item.get("title") or "",
        "description": item.get("description") or "",
        "id": item.get("id") or "",
        "type": itype,
        "command": command,
        "args": item.get("args") or "",
        "group": item.get("group") or "",
        "target_menu": target_menu,
        "fields": fields,
        "confirm": needs_confirm(item),
        "back": is_back(item),
    }


def load_menus(menu_dir: Path) -> dict[str, Any]:
    menus: dict[str, Any] = {}
    for path in menu_files(menu_dir):
        data = load_json(path)
        stem = path.stem
        sections = {}
        for key, section in data.items():
            if not isinstance(section, dict) or "items" not in section:
                continue
            items = [normalize_item(stem, item) for item in section.get("items") or []
                     if isinstance(item, dict)]
            sections[key] = {
                "title": section.get("title") or stem,
                "description": section.get("description") or "",
                "id": section.get("id") or stem,
                "type": section.get("type") or "menu",
                "items": items,
            }
        if "menu" in sections:
            menus[stem] = sections["menu"]
            menus[stem]["sections"] = {
                key: value for key, value in sections.items() if key != "menu"
            }
            menus[stem]["file"] = path.name
        elif sections:
            first = next(iter(sections.values()))
            menus[stem] = first
            menus[stem]["sections"] = sections
            menus[stem]["file"] = path.name
    return menus


def install_modules(menu_dir: Path) -> list[dict[str, Any]]:
    docs = _load_docs_catalog()
    path = menu_dir / "install.json"
    items = docs.load_menu(path)
    modules = []
    for item in items:
        if not docs.is_module(item):
            continue
        ident = docs.module_id(item)
        command = (item.get("command") or "").strip()
        modules.append({
            "index": item.get("index") or "",
            "id": ident,
            "title": item.get("title") or ident,
            "description": item.get("description") or "",
            "type": item.get("type") or "",
            "command": command,
            "args": item.get("args") or "",
            "category": docs.classify(item),
            "menu": command if (item.get("type") in {"dialog", "modal"} and command) else ident,
            "playbook": command,
            "install_actions": [],
        })
    return modules


def _menu_for_module(menus: dict[str, Any], module: dict[str, Any]) -> dict[str, Any] | None:
    for key in (module.get("menu"), module.get("command"), module.get("id")):
        if key and key in menus:
            return menus[key]
        if key:
            swapped = key.replace("_", "-") if "_" in key else key.replace("-", "_")
            if swapped in menus:
                return menus[swapped]
    return None


def install_actions_for(module: dict[str, Any], menus: dict[str, Any]) -> list[str]:
    """Return the install playbook commands the terminal menu actually runs."""
    if module.get("type") == "install" and module.get("command"):
        return [module["command"]]
    menu = _menu_for_module(menus, module)
    if not menu:
        return []
    actions: list[str] = []
    sections = [menu]
    sections.extend((menu.get("sections") or {}).values())
    for section in sections:
        for item in section.get("items") or []:
            if item.get("type") == "install" and item.get("command"):
                command = str(item["command"]).strip()
                if command and command not in actions:
                    actions.append(command)
    return actions


def attach_playbooks(modules: list[dict[str, Any]], menus: dict[str, Any]) -> list[dict[str, Any]]:
    unique: list[dict[str, Any]] = []
    seen: set[str] = set()
    for module in modules:
        ident = module["id"]
        if ident in seen:
            continue
        seen.add(ident)
        actions = install_actions_for(module, menus)
        module["install_actions"] = actions
        module["playbook"] = actions[0] if actions else ""
        unique.append(module)
    return unique


def collect_services(menus: dict[str, Any]) -> list[dict[str, Any]]:
    seen: dict[str, dict[str, Any]] = {}
    for menu_id, menu in menus.items():
        groups = [menu]
        groups.extend((menu.get("sections") or {}).values())
        for section in groups:
            for item in section.get("items") or []:
                if item.get("type") not in SERVICE_TYPES:
                    continue
                unit = (item.get("command") or "").strip()
                if not unit or unit in SKIP_COMMANDS:
                    continue
                entry = seen.setdefault(unit, {
                    "unit": unit,
                    "menus": [],
                    "actions": [],
                    "titles": [],
                })
                if menu_id not in entry["menus"]:
                    entry["menus"].append(menu_id)
                action = item["type"]
                if action not in entry["actions"]:
                    entry["actions"].append(action)
                title = item.get("title") or unit
                if title not in entry["titles"]:
                    entry["titles"].append(title)
    extra = ["cockpit", "smbd", "nmbd", "ssh", "firewalld"]
    for unit in extra:
        seen.setdefault(unit, {
            "unit": unit,
            "menus": [],
            "actions": ["service_status", "service_start", "service_stop", "service_restart"],
            "titles": [unit],
        })
    return [seen[key] for key in sorted(seen)]


def collect_tools(menus: dict[str, Any]) -> list[dict[str, Any]]:
    tools = []
    seen = set()
    interesting = {
        "script", "script-static", "modal", "form", "dialog_input", "command",
    }
    for menu_id, menu in menus.items():
        if menu_id in {"install", "main"}:
            continue
        groups = [("menu", menu)]
        groups.extend((menu.get("sections") or {}).items())
        for _section_name, section in groups:
            for item in section.get("items") or []:
                if item.get("back"):
                    continue
                if item.get("type") not in interesting:
                    continue
                key = (menu_id, item.get("index"), item.get("command"), item.get("args"))
                if key in seen:
                    continue
                seen.add(key)
                tools.append({
                    "menu": menu_id,
                    "index": item.get("index"),
                    "title": item.get("title"),
                    "description": item.get("description"),
                    "type": item.get("type"),
                    "command": item.get("command"),
                    "args": item.get("args"),
                    "fields": item.get("fields") or [],
                    "confirm": item.get("confirm"),
                })
    return tools


def collect_config_actions(menus: dict[str, Any]) -> list[dict[str, Any]]:
    actions = []
    for menu_id in ("config", "network", "network-setup", "network-setup-retro",
                    "network-setup-modern", "network-setup-wifiap", "network-manual",
                    "network-presets"):
        menu = menus.get(menu_id)
        if not menu:
            continue
        for item in menu.get("items") or []:
            if item.get("back"):
                continue
            actions.append(item)
    return actions


def build_catalog(menu_dir: Path | None = None) -> dict[str, Any]:
    menu_dir = Path(menu_dir) if menu_dir else DEFAULT_MENU_DIR
    menus = load_menus(menu_dir)
    modules = attach_playbooks(install_modules(menu_dir), menus)
    docs = _load_docs_catalog()
    categories = []
    for module in modules:
        if module["category"] not in categories:
            categories.append(module["category"])
    return {
        "generated_from": str(menu_dir),
        "pages": [{"id": pid, "title": title} for pid, title in NAV_PAGES],
        "menus": menus,
        "modules": modules,
        "module_count": len(modules),
        "categories": categories or list(getattr(docs, "CATEGORY_BY_ID", {}) and []),
        "services": collect_services(menus),
        "tools": collect_tools(menus),
        "config_actions": collect_config_actions(menus),
        "main": menus.get("main", {}),
        "experimental": menus.get("experimental", {}),
        "deprecated": menus.get("deprecated", {}),
        "update": menus.get("update", {}),
        "documentation": menus.get("doc", {}),
    }


def catalog_fingerprint(catalog: dict[str, Any]) -> str:
    payload = {
        "module_count": catalog["module_count"],
        "module_ids": [m["id"] for m in catalog["modules"]],
        "menu_ids": sorted(catalog["menus"]),
        "service_units": [s["unit"] for s in catalog["services"]],
        "tool_count": len(catalog["tools"]),
    }
    return json.dumps(payload, sort_keys=True)


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--menu-dir", type=Path, default=DEFAULT_MENU_DIR)
    parser.add_argument("--output", type=Path)
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args(argv)
    catalog = build_catalog(args.menu_dir)
    if args.check:
        if catalog["module_count"] < 160:
            print(f"expected 160+ modules, got {catalog['module_count']}", file=sys.stderr)
            return 1
        if "samba" not in {m["id"] for m in catalog["modules"]}:
            print("samba missing from catalog", file=sys.stderr)
            return 1
        print(f"{catalog['module_count']} modules, {len(catalog['menus'])} menus, "
              f"{len(catalog['services'])} services, {len(catalog['tools'])} tools")
        return 0
    text = json.dumps(catalog, indent=2, sort_keys=False) + "\n"
    if args.output:
        args.output.write_text(text, encoding="utf-8")
    else:
        sys.stdout.write(text)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
