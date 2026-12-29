#!/usr/bin/env python3
"""RetroNAS Cockpit helper.

The Cockpit plugin calls this with cockpit.spawn(..., {superuser: "try"}).
Every mutating action is allowlisted. Secrets are masked on read.

Environment overrides for tests:
  RN_ROOT, RN_MENU_DIR, RN_ANCFG, RN_CONFIG, RN_AI_ENV, RN_PACKAGES_INI,
  RN_LOGDIR, RN_HELPER_DRY_RUN=1
"""
from __future__ import annotations

import argparse
import configparser
import json
import os
import re
import shlex
import shutil
import subprocess
import sys
from pathlib import Path
from typing import Any

HERE = Path(__file__).resolve().parent
if str(HERE) not in sys.path:
    sys.path.insert(0, str(HERE))

from menu_catalog import build_catalog  # noqa: E402

SAFE_NAME = re.compile(r"^[A-Za-z0-9][A-Za-z0-9._:@+-]{0,80}$")
SAFE_UNIT = re.compile(r"^[A-Za-z0-9][A-Za-z0-9._:@+*?-]{0,120}$")
SAFE_KEY = re.compile(r"^retronas_[A-Za-z0-9_]+$")
SECRET_KEY = re.compile(r"(pass|secret|token|psk|wep|(^|_)key($|_))", re.I)
MASK = "********"

SERVICE_ACTIONS = {
    "start": ["systemctl", "start"],
    "stop": ["systemctl", "stop"],
    "restart": ["systemctl", "restart"],
    "enable": ["systemctl", "enable"],
    "disable": ["systemctl", "disable"],
    "status": ["systemctl", "--no-pager", "--full", "status"],
}


def env_path(name: str, default: str) -> Path:
    return Path(os.environ.get(name, default))


class Paths:
    def __init__(self) -> None:
        self.root = env_path("RN_ROOT", "/opt/retronas")
        self.menu_dir = env_path("RN_MENU_DIR", str(self.root / "config" / "menu"))
        self.ancfg = env_path("RN_ANCFG", str(self.root / "ansible" / "retronas_vars.yml"))
        self.config = env_path("RN_CONFIG", str(self.root / "config" / "retronas.cfg"))
        self.ai_env = env_path("RN_AI_ENV", "/etc/retronas/ai-lookup.env")
        self.logdir = env_path("RN_LOGDIR", str(self.root / "log"))
        self.ansible_dir = env_path("RN_ANDIR", str(self.root / "ansible"))
        self.scripts = self.root / "scripts"
        self.static = self.scripts / "static"
        self.dialog = self.root / "dialog"
        self.lib = self.root / "lib"
        self.doc = self.root / "doc"
        self.packages_ini = env_path(
            "RN_PACKAGES_INI",
            self._packages_ini_default(),
        )

    def _packages_ini_default(self) -> str:
        path = self._yaml_value("retronas_path") or "/data/retronas"
        return str(Path(path) / "config" / "retronas_packages.ini")

    def _yaml_value(self, key: str) -> str:
        if not self.ancfg.is_file():
            default = self.root / "ansible" / "retronas_vars.yml.default"
            path = default if default.is_file() else None
        else:
            path = self.ancfg
        if path is None:
            return ""
        for line in path.read_text(encoding="utf-8", errors="replace").splitlines():
            if line.startswith(f"{key}:"):
                scalar, _comment = split_yaml_comment(line.split(":", 1)[1])
                return scalar
        return ""


class HelperError(Exception):
    """Raised for invalid helper input. CLI converts this to SystemExit."""

    def __init__(self, message: str, code: int = 1) -> None:
        super().__init__(message)
        self.message = message
        self.code = code


def die(message: str, code: int = 1) -> None:
    raise HelperError(message, code)


def emit(data: Any) -> None:
    json.dump(data, sys.stdout, indent=2)
    sys.stdout.write("\n")


def run(cmd: list[str], timeout: int | None = None, env: dict[str, str] | None = None,
        input_text: str | None = None) -> subprocess.CompletedProcess[str]:
    merged = os.environ.copy()
    merged["RETRONAS_NONINTERACTIVE"] = "1"
    merged.setdefault("ANSIBLE_FORCE_COLOR", "0")
    if env:
        merged.update(env)
    return subprocess.run(
        cmd,
        input=input_text,
        text=True,
        capture_output=True,
        timeout=timeout,
        env=merged,
        check=False,
    )


def stream(cmd: list[str], env: dict[str, str] | None = None) -> int:
    merged = os.environ.copy()
    merged["RETRONAS_NONINTERACTIVE"] = "1"
    merged.setdefault("ANSIBLE_FORCE_COLOR", "0")
    merged.setdefault("PYTHONUNBUFFERED", "1")
    if env:
        merged.update(env)
    proc = subprocess.Popen(
        cmd,
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
        text=True,
        env=merged,
        bufsize=1,
    )
    assert proc.stdout is not None
    for line in proc.stdout:
        sys.stdout.write(line)
        sys.stdout.flush()
    return proc.wait()


def split_yaml_comment(raw: str) -> tuple[str, str]:
    """Split a YAML scalar from an inline comment. Comments stay on write."""
    text = raw.rstrip()
    if not text:
        return "", ""
    stripped = text.lstrip()
    if stripped[:1] in {'"', "'"}:
        quote = stripped[0]
        index = 1
        while index < len(stripped):
            if stripped[index] == "\\" and quote == '"':
                index += 2
                continue
            if stripped[index] == quote:
                value = stripped[1:index]
                rest = stripped[index + 1:]
                comment = ""
                hash_at = rest.find("#")
                if hash_at >= 0 and (hash_at == 0 or rest[hash_at - 1].isspace()):
                    comment = rest[hash_at:]
                return value, comment
            index += 1
        return stripped.strip(quote), ""
    hash_at = None
    for index, char in enumerate(stripped):
        if char == "#" and (index == 0 or stripped[index - 1].isspace()):
            hash_at = index
            break
    if hash_at is None:
        return stripped.strip(), ""
    return stripped[:hash_at].strip(), stripped[hash_at:]


def yaml_was_quoted(raw: str) -> bool:
    return raw.lstrip()[:1] in {'"', "'"}


def coerce_yaml_value(text: str, quoted: bool = False) -> Any:
    if quoted:
        return text
    if text.lower() in {"true", "false"}:
        return text.lower() == "true"
    if re.fullmatch(r"-?\d+", text or ""):
        return int(text)
    if re.fullmatch(r"-?\d+\.\d+", text or ""):
        return float(text)
    if (text.startswith("[") and text.endswith("]")) or (text.startswith("{") and text.endswith("}")):
        try:
            return json.loads(text)
        except ValueError:
            return text
    return text


def render_yaml_value(value: str, original: str | None = None) -> str:
    if original is not None and yaml_was_quoted(original):
        quote = original.lstrip()[0]
        escaped = value.replace("\\", "\\\\").replace(quote, f"\\{quote}")
        return f"{quote}{escaped}{quote}"
    if original is not None:
        old, _comment = split_yaml_comment(original)
        if old.startswith("[") or old.startswith("{"):
            return value if value.startswith("[") or value.startswith("{") else json.dumps(value)
        if old.lower() in {"true", "false"} and value.lower() in {"true", "false"}:
            return value.lower()
        if (re.fullmatch(r"-?\d+", old or "") or re.fullmatch(r"-?\d+\.\d+", old or "")) and (
            re.fullmatch(r"-?\d+", value) or re.fullmatch(r"-?\d+\.\d+", value)
        ):
            return value
    if value.lower() in {"true", "false"}:
        return value.lower()
    if re.fullmatch(r"-?\d+", value) or re.fullmatch(r"-?\d+\.\d+", value):
        return value
    if value.startswith("[") or value.startswith("{"):
        return value
    escaped = value.replace("\\", "\\\\").replace('"', '\\"')
    return f'"{escaped}"'


def parse_yaml_map(path: Path) -> dict[str, Any]:
    values: dict[str, Any] = {}
    if not path.is_file():
        return values
    for raw in path.read_text(encoding="utf-8", errors="replace").splitlines():
        line = raw.strip()
        if not line or line.startswith("#") or line == "---" or ":" not in line:
            continue
        key, value = line.split(":", 1)
        key = key.strip()
        if not key.startswith("retronas_"):
            continue
        scalar, _comment = split_yaml_comment(value)
        values[key] = coerce_yaml_value(scalar, quoted=yaml_was_quoted(value))
    return values


def write_yaml_key(path: Path, key: str, value: str) -> None:
    if not SAFE_KEY.match(key):
        die(f"refusing to write key {key!r}")
    if any(ch in value for ch in "\n\r"):
        die("value must be a single line")
    lines = []
    if path.is_file():
        lines = path.read_text(encoding="utf-8", errors="replace").splitlines()
    out = []
    written = False
    for line in lines:
        if line.startswith(f"{key}:"):
            if not written:
                original = line.split(":", 1)[1]
                _old, comment = split_yaml_comment(original)
                rendered = f"{key}: {render_yaml_value(value, original)}"
                if comment:
                    rendered = f"{rendered}  {comment}"
                out.append(rendered)
                written = True
            continue
        out.append(line)
    if not written:
        out.append(f"{key}: {render_yaml_value(value)}")
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text("\n".join(out) + "\n", encoding="utf-8")


def mask_map(values: dict[str, Any]) -> dict[str, Any]:
    masked = {}
    for key, value in values.items():
        if SECRET_KEY.search(key) and value not in ("", None):
            masked[key] = MASK
        else:
            masked[key] = value
    return masked


def parse_env_file(path: Path) -> dict[str, str]:
    values: dict[str, str] = {}
    if not path.is_file():
        return values
    for raw in path.read_text(encoding="utf-8", errors="replace").splitlines():
        line = raw.strip()
        if not line or line.startswith("#") or "=" not in line:
            continue
        key, value = line.split("=", 1)
        values[key.strip()] = value.strip().strip('"').strip("'")
    return values


def write_env_file(path: Path, updates: dict[str, str]) -> None:
    current = parse_env_file(path)
    comments = []
    if path.is_file():
        for raw in path.read_text(encoding="utf-8", errors="replace").splitlines():
            if raw.strip().startswith("#") or not raw.strip():
                comments.append(raw)
    for key, value in updates.items():
        if not re.match(r"^[A-Z][A-Z0-9_]+$", key):
            die(f"refusing env key {key!r}")
        if value == MASK:
            continue
        if any(ch in value for ch in "\n\r"):
            die("env value must be a single line")
        current[key] = value
    path.parent.mkdir(parents=True, exist_ok=True)
    body = comments[:] if comments else [
        "# RetroNAS shared AI lookup contract.",
        "# Managed by the Cockpit plugin. Do not commit real API keys.",
        "",
    ]
    for key in sorted(current):
        body.append(f"{key}={current[key]}")
    path.write_text("\n".join(body) + "\n", encoding="utf-8")
    try:
        os.chmod(path, 0o640)
    except OSError:
        pass


def installed_modules(paths: Paths) -> set[str]:
    found: set[str] = set()
    ini = Path(paths.packages_ini)
    if ini.is_file():
        parser = configparser.ConfigParser()
        try:
            parser.read(ini)
            if parser.has_section("package"):
                for key, value in parser.items("package"):
                    if str(value).strip().lower() in {"present", "latest", "installed", "true", "1"}:
                        found.add(key)
        except configparser.Error:
            pass
    installed_json = paths.root / "config" / "installed.json"
    if installed_json.is_file():
        try:
            payload = json.loads(installed_json.read_text(encoding="utf-8"))
            for name in payload.get("installed") or []:
                found.add(str(name))
        except (OSError, ValueError):
            pass
    return found


def playbook_stem(paths: Paths, command: str) -> str | None:
    """Return the install_*.yml stem ansible_runner.sh will open."""
    if not command:
        return None
    stems = []
    for part in command.split(":"):
        part = part.strip()
        if not part:
            continue
        found = None
        for candidate in (part, part.replace("-", "_"), part.replace("_", "-")):
            if (paths.ansible_dir / f"install_{candidate}.yml").is_file():
                found = candidate
                break
        if not found:
            return None
        stems.append(found)
    return ":".join(stems) if stems else None


def playbook_exists(paths: Paths, command: str) -> bool:
    return playbook_stem(paths, command) is not None


def module_aliases(module: dict[str, Any]) -> set[str]:
    names: set[str] = set()
    for key in (
        module.get("id") or "",
        module.get("command") or "",
        module.get("playbook") or "",
        *(module.get("install_actions") or []),
    ):
        if not key:
            continue
        names.add(key)
        names.add(key.replace("-", "_"))
        names.add(key.replace("_", "-"))
    return names


def module_is_installed(module: dict[str, Any], installed: set[str]) -> bool:
    return bool(module_aliases(module) & installed)


def installed_module_count(paths: Paths, catalog: dict[str, Any] | None = None) -> int:
    catalog = catalog or catalog_for(paths)
    installed = installed_modules(paths)
    return sum(1 for module in catalog["modules"] if module_is_installed(module, installed))


def resolve_playbook(paths: Paths, requested: str) -> str:
    direct = playbook_stem(paths, requested)
    if direct:
        return direct
    catalog = catalog_for(paths)
    for module in catalog["modules"]:
        if requested not in module_aliases(module) and requested != module.get("title"):
            continue
        actions = module.get("install_actions") or []
        if not actions and module.get("playbook"):
            actions = [module["playbook"]]
        stems = []
        for action in actions:
            stem = playbook_stem(paths, action)
            if not stem:
                die(f"no playbook for {action}")
            stems.append(stem)
        if not stems:
            die(f"no playbook for {requested}")
        return ":".join(stems)
    die(f"no playbook for {requested}")
    raise AssertionError


def _systemctl_unit_names(args: list[str]) -> list[str]:
    proc = run(args, timeout=15)
    found: list[str] = []
    for line in (proc.stdout or "").splitlines():
        name = line.split()[0] if line.split() else ""
        if not name or name in {"UNIT", "UNIT FILE"}:
            continue
        if name not in found:
            found.append(name)
    return found


def expand_units(unit: str) -> list[str]:
    if "*" not in unit and "?" not in unit:
        return [unit]
    if not shutil.which("systemctl"):
        return [unit]
    found: list[str] = []
    queries = (
        ["systemctl", "list-units", "--all", "--no-legend", "--plain",
         "--type=service,timer,path,socket", unit],
        ["systemctl", "list-unit-files", "--no-legend", "--plain",
         "--type=service,timer,path,socket", unit],
    )
    for query in queries:
        for name in _systemctl_unit_names(query):
            if name not in found:
                found.append(name)
    return found or [unit]


def update_status(paths: Paths, git: dict[str, str], fetch: bool = False) -> dict[str, Any]:
    update = {"available": False, "behind": 0, "remote_commit": "", "fetched": False}
    git_bin = shutil.which("git")
    if not git_bin or not (paths.root / ".git").exists():
        return update
    if fetch and os.environ.get("RN_HELPER_DRY_RUN") != "1":
        run([git_bin, "-C", str(paths.root), "fetch", "--quiet", "origin"], timeout=40)
        update["fetched"] = True
    branch = git.get("branch") or "HEAD"
    proc = run(
        [git_bin, "-C", str(paths.root), "rev-list", "--count", f"HEAD..origin/{branch}"],
        timeout=15,
    )
    try:
        behind = int((proc.stdout or "0").strip() or "0")
    except ValueError:
        behind = 0
    update["behind"] = behind
    update["available"] = behind > 0
    remote = run(
        [git_bin, "-C", str(paths.root), "rev-parse", "--short", f"origin/{branch}"],
        timeout=10,
    )
    update["remote_commit"] = (remote.stdout or "").strip()
    return update


def git_info(paths: Paths) -> dict[str, str]:
    info = {"branch": "unknown", "commit": "unknown", "remote": ""}
    git = shutil.which("git")
    if not git or not (paths.root / ".git").exists():
        return info
    def g(*args: str) -> str:
        proc = run([git, "-C", str(paths.root), *args], timeout=20)
        return (proc.stdout or "").strip()
    info["branch"] = g("rev-parse", "--abbrev-ref", "HEAD") or "unknown"
    info["commit"] = g("rev-parse", "--short", "HEAD") or "unknown"
    info["remote"] = g("remote", "get-url", "origin")
    return info


def disk_usage(path: str) -> dict[str, Any]:
    target = path if Path(path).exists() else "/"
    usage = shutil.disk_usage(target)
    return {
        "path": path,
        "checked": target,
        "total": usage.total,
        "used": usage.used,
        "free": usage.free,
        "percent": round((usage.used / usage.total) * 100, 1) if usage.total else 0,
    }


def unit_state(unit: str) -> dict[str, str]:
    state = {"unit": unit, "active": "unknown", "enabled": "unknown", "load": "unknown"}
    if not shutil.which("systemctl"):
        return state
    proc = run(["systemctl", "show", unit, "--property=ActiveState,UnitFileState,LoadState,Id"],
               timeout=10)
    for line in (proc.stdout or "").splitlines():
        if "=" not in line:
            continue
        key, value = line.split("=", 1)
        if key == "ActiveState":
            state["active"] = value
        elif key == "UnitFileState":
            state["enabled"] = value
        elif key == "LoadState":
            state["load"] = value
        elif key == "Id" and value:
            state["unit"] = value
    return state


def require_name(value: str, kind: str = "name") -> str:
    if not value or not SAFE_NAME.match(value):
        die(f"invalid {kind}: {value!r}")
    return value


def require_unit(value: str) -> str:
    if not value or not SAFE_UNIT.match(value):
        die(f"invalid unit: {value!r}")
    return value


def strip_pause(args: str) -> list[str]:
    parts = shlex.split(args) if args else []
    return [p for p in parts if p != "pause"]


def catalog_for(paths: Paths) -> dict[str, Any]:
    menu_dir = paths.menu_dir if paths.menu_dir.is_dir() else HERE.parents[1] / "config" / "menu"
    return build_catalog(menu_dir)


def cmd_catalog(paths: Paths, _args: argparse.Namespace) -> int:
    catalog = catalog_for(paths)
    installed = installed_modules(paths)
    for module in catalog["modules"]:
        module["installed"] = module_is_installed(module, installed)
        module["playbook_present"] = playbook_exists(paths, module.get("playbook") or "")
    emit(catalog)
    return 0


def cmd_dashboard(paths: Paths, _args: argparse.Namespace) -> int:
    values = parse_yaml_map(paths.ancfg)
    if not values:
        values = parse_yaml_map(paths.root / "ansible" / "retronas_vars.yml.default")
    git = git_info(paths)
    update = update_status(paths, git, fetch=False)
    catalog = catalog_for(paths)
    services = []
    seen_units: set[str] = set()
    for entry in catalog["services"]:
        for unit in expand_units(entry["unit"]):
            if unit in seen_units:
                continue
            seen_units.add(unit)
            services.append(unit_state(unit))
            if len(services) >= 40:
                break
        if len(services) >= 40:
            break
    disk_path = values.get("retronas_path") or "/data/retronas"
    emit({
        "git": git,
        "update": update,
        "config": mask_map(values),
        "disk": disk_usage(str(disk_path)),
        "services": services,
        "module_count": catalog["module_count"],
        "installed_count": installed_module_count(paths, catalog),
        "cockpit": unit_state("cockpit"),
        "ai_lookup_configured": paths.ai_env.is_file(),
    })
    return 0


def cmd_modules(paths: Paths, args: argparse.Namespace) -> int:
    catalog = catalog_for(paths)
    installed = installed_modules(paths)
    query = (args.query or "").strip().lower()
    category = (args.category or "").strip()
    rows = []
    for module in catalog["modules"]:
        module["installed"] = module_is_installed(module, installed)
        hay = " ".join([
            module["id"], module["title"], module["description"],
            module["category"], module["command"],
        ]).lower()
        if query and query not in hay:
            continue
        if category and category != "All" and module["category"] != category:
            continue
        rows.append(module)
    emit({"modules": rows, "categories": catalog["categories"], "count": len(rows)})
    return 0


def cmd_module_menu(paths: Paths, args: argparse.Namespace) -> int:
    catalog = catalog_for(paths)
    name = require_name(args.module, "module")
    menu = catalog["menus"].get(name) or catalog["menus"].get(name.replace("_", "-"))
    if menu is None:
        # install-only modules have no submenu
        emit({"module": name, "menu": None, "items": []})
        return 0
    emit({"module": name, "menu": menu, "items": menu.get("items") or []})
    return 0


def ansible_runner(paths: Paths) -> Path:
    runner = paths.lib / "ansible_runner.sh"
    if runner.is_file():
        return runner
    repo = HERE.parents[1] / "lib" / "ansible_runner.sh"
    return repo


def cmd_install(paths: Paths, args: argparse.Namespace) -> int:
    module = require_name(args.module, "module")
    playbook = resolve_playbook(paths, module)
    if os.environ.get("RN_HELPER_DRY_RUN") == "1":
        print(f"DRY RUN install {playbook}")
        return 0
    runner = ansible_runner(paths)
    return stream(["bash", str(runner), playbook])


def module_units(paths: Paths, module: str) -> list[str]:
    catalog = catalog_for(paths)
    match = next((item for item in catalog["modules"]
                  if module in module_aliases(item)), None)
    menu_name = (match or {}).get("menu") or module
    menu = catalog["menus"].get(menu_name) or catalog["menus"].get(module)
    if menu is None:
        menu = catalog["menus"].get(module.replace("_", "-"))
    units: list[str] = []
    if not menu:
        return units
    for item in menu.get("items") or []:
        if item.get("type", "").startswith("service_") and item.get("command"):
            for unit in expand_units(item["command"]):
                if unit not in units:
                    units.append(unit)
    return units


def cmd_remove(paths: Paths, args: argparse.Namespace) -> int:
    module = require_name(args.module, "module")
    print(f"RetroNAS has no uninstall playbooks. Stopping services for {module}.")
    units = module_units(paths, module)
    if os.environ.get("RN_HELPER_DRY_RUN") == "1":
        print("DRY RUN remove " + module + " units=" + ",".join(units))
        return 0
    rc = 0
    for unit in units:
        for action in ("stop", "disable"):
            proc = run(["systemctl", action, unit], timeout=30)
            sys.stdout.write(proc.stdout or "")
            sys.stdout.write(proc.stderr or "")
            if proc.returncode != 0:
                rc = proc.returncode
    ini = Path(paths.packages_ini)
    if ini.is_file():
        parser = configparser.ConfigParser()
        parser.read(ini)
        if parser.has_section("package"):
            for key in list(parser["package"]):
                if key in {module, module.replace("-", "_")}:
                    parser.remove_option("package", key)
            with ini.open("w", encoding="utf-8") as handle:
                parser.write(handle)
    print("Packages and data files were left in place.")
    return rc


def cmd_services(paths: Paths, _args: argparse.Namespace) -> int:
    catalog = catalog_for(paths)
    rows = []
    extra = []
    if shutil.which("systemctl"):
        proc = run(["systemctl", "list-units", "--type=service", "--all", "--no-legend",
                    "--plain", "retronas*", "cockpit*", "smbd*", "nmbd*"], timeout=15)
        for line in (proc.stdout or "").splitlines():
            unit = line.split()[0] if line.split() else ""
            if unit.endswith(".service"):
                extra.append(unit[:-8])
    seen = set()
    for entry in catalog["services"]:
        for unit in expand_units(entry["unit"]):
            if unit in seen:
                continue
            seen.add(unit)
            row = dict(entry)
            row["unit"] = unit
            row.update(unit_state(unit))
            rows.append(row)
    for unit in extra:
        if unit in seen:
            continue
        seen.add(unit)
        rows.append({
            "unit": unit,
            "menus": [],
            "actions": ["service_status", "service_start", "service_stop", "service_restart"],
            "titles": [unit],
            **unit_state(unit),
        })
    emit({"services": rows})
    return 0


def cmd_service(paths: Paths, args: argparse.Namespace) -> int:
    unit = require_unit(args.unit)
    action = args.action
    if action not in SERVICE_ACTIONS and action not in {"enable-start", "disable-stop"}:
        die(f"unsupported service action {action}")
    units = expand_units(unit)
    if os.environ.get("RN_HELPER_DRY_RUN") == "1":
        print(f"DRY RUN systemctl {action} {','.join(units)}")
        return 0
    rc = 0
    for concrete in units:
        if action == "enable-start":
            current = stream(["systemctl", "enable", "--now", concrete])
        elif action == "disable-stop":
            current = stream(["systemctl", "disable", "--now", concrete])
        else:
            current = stream(SERVICE_ACTIONS[action] + [concrete])
        if current != 0:
            rc = current
    return rc


def cmd_journal(paths: Paths, args: argparse.Namespace) -> int:
    unit = require_unit(args.unit)
    lines = str(max(10, min(int(args.lines), 2000)))
    if not shutil.which("journalctl"):
        die("journalctl is not available")
    cmd = ["journalctl", "--no-pager", "-n", lines]
    for concrete in expand_units(unit):
        cmd.extend(["-u", concrete])
    return stream(cmd)


def cmd_config_get(paths: Paths, _args: argparse.Namespace) -> int:
    values = parse_yaml_map(paths.ancfg)
    if not values:
        values = parse_yaml_map(paths.root / "ansible" / "retronas_vars.yml.default")
    emit({"path": str(paths.ancfg), "values": mask_map(values), "raw_keys": sorted(values)})
    return 0


def cmd_config_set(paths: Paths, args: argparse.Namespace) -> int:
    key = args.key
    value = args.value
    if value == MASK:
        die("refusing to write a masked secret placeholder")
    if os.environ.get("RN_HELPER_DRY_RUN") == "1":
        print(f"DRY RUN set {key}")
        return 0
    write_yaml_key(paths.ancfg, key, value)
    print(f"updated {key}")
    return 0


def cmd_ai_get(paths: Paths, _args: argparse.Namespace) -> int:
    values = parse_env_file(paths.ai_env)
    emit({
        "path": str(paths.ai_env),
        "exists": paths.ai_env.is_file(),
        "values": mask_map(values),
    })
    return 0


def cmd_ai_set(paths: Paths, args: argparse.Namespace) -> int:
    updates = {}
    for item in args.pairs:
        if "=" not in item:
            die(f"expected KEY=VALUE, got {item!r}")
        key, value = item.split("=", 1)
        updates[key] = value
    if os.environ.get("RN_HELPER_DRY_RUN") == "1":
        print("DRY RUN ai-set " + ",".join(updates))
        return 0
    write_env_file(paths.ai_env, updates)
    print(f"updated {paths.ai_env}")
    return 0


def resolve_script(paths: Paths, item_type: str, command: str) -> Path | None:
    command = command.strip()
    if not command or not SAFE_NAME.match(command.replace("/", "_")):
        # form commands can include a slash in the menu, but command itself should be safe
        if not re.match(r"^[A-Za-z0-9._-]+$", command):
            return None
    candidates = []
    if item_type == "script-static":
        candidates.append(paths.static / f"{command}.sh")
        candidates.append(HERE.parents[1] / "scripts" / "static" / f"{command}.sh")
    elif item_type in {"modal", "form"}:
        candidates.append(paths.dialog / f"{command}.sh")
        candidates.append(HERE.parents[1] / "dialog" / f"{command}.sh")
    elif item_type == "dialog_input":
        candidates.append(paths.dialog / "d_input.sh")
        candidates.append(HERE.parents[1] / "dialog" / "d_input.sh")
    elif item_type == "script":
        candidates.append(paths.scripts / f"{command}.sh")
        candidates.append(paths.scripts / command)
        candidates.append(Path("/opt/retronas/bin") / command)
    elif item_type == "command":
        return None
    for path in candidates:
        if path.is_file():
            return path
    return None


def extra_args_from_fields(item_type: str, command: str, fields: dict[str, str]) -> tuple[list[str], dict[str, str]]:
    env: dict[str, str] = {}
    extra: list[str] = []
    if item_type == "dialog_input":
        extra = [command]
        if fields.get("value"):
            env["RETRONAS_VALUE"] = fields["value"]
        return extra, env
    if command == "firewalld-zones-config":
        action = fields.get("action") or "show"
        extra = [action]
        if action in {"set", "check"}:
            for key, flag in (("retro", "--retro"), ("modern", "--modern"), ("mgmt", "--mgmt")):
                if fields.get(key) not in (None, ""):
                    extra.extend([flag, fields[key]])
            if fields.get("exclusive") == "exclusive":
                extra.append("--exclusive")
            elif fields.get("exclusive") == "no-exclusive":
                extra.append("--no-exclusive")
            if fields.get("apply") in {"1", "true", "yes", "on"}:
                extra.append("--apply")
            if fields.get("yes") in {"1", "true", "yes", "on"}:
                extra.append("--yes")
            if fields.get("allow_lockout") in {"1", "true", "yes", "on"}:
                extra.append("--allow-lockout")
        elif action == "reset":
            if fields.get("apply") in {"1", "true", "yes", "on"}:
                extra.append("--apply")
            if fields.get("yes") in {"1", "true", "yes", "on"}:
                extra.append("--yes")
        return extra, env
    if command == "git-switch-branch":
        extra = ["--branch", fields.get("branch") or "", "--yes"]
        return extra, env
    if command in {"update-passwd", "wifi-update-passwd"}:
        extra = [fields.get("password") or ""]
        return extra, env
    if command == "set-top-level-dir":
        extra = [fields.get("path") or fields.get("value") or ""]
        return extra, env
    if command == "romimport-clean":
        if fields.get("confirm") == "DELETE":
            extra.extend(["--confirm", "DELETE"])
            env["ROMIMPORT_CONFIRM"] = "DELETE"
        return extra, env
    if command == "romimport-dat-menu":
        if fields.get("yes") in {"1", "true", "yes", "on"}:
            extra.append("--yes")
        return extra, env
    if command == "permissions":
        extra = [fields.get("dir") or "all"]
        return extra, env
    if command in {"retronas_password", "wifi_password"}:
        extra = ["--password", fields.get("password") or "",
                 "--password2", fields.get("password2") or fields.get("password") or ""]
        return extra, env
    if command == "retronas_fixperms":
        extra = ["--dir", fields.get("dir") or "all"]
        return extra, env
    if command == "profiles":
        extra = ["--profile", fields.get("profile") or ""]
        return extra, env
    if command in {"romimportsystem", "romverifysystem", "romimportdatsystem"}:
        extra = ["--system", fields.get("system") or ""]
        return extra, env
    if command in {"tcpser_edit", "tcpser_status", "adtpro_serial_edit",
                   "adtpro_ethernet_edit", "adtpro_localhost_edit",
                   "dexdrive_serial_edit", "dexdrive_memcards", "zterm_edit"}:
        extra = ["--noninteractive"]
        for key, value in fields.items():
            extra.extend([f"--{key}", value])
        return extra, env
    if command == "ai-lookup":
        extra = ["configure",
                 "--mode", fields.get("mode") or "existing"]
        if fields.get("searxng_url"):
            extra.extend(["--searxng-url", fields["searxng_url"]])
        if fields.get("llm_url"):
            extra.extend(["--llm-url", fields["llm_url"]])
        if fields.get("llm_model"):
            extra.extend(["--llm-model", fields["llm_model"]])
        if fields.get("llm_api_key") and fields.get("llm_api_key") != MASK:
            extra.extend(["--llm-api-key", fields["llm_api_key"]])
        return extra, env
    if fields.get("value"):
        extra = [fields["value"]]
    return extra, env


def find_menu_item(catalog: dict[str, Any], menu_id: str, index: str) -> dict[str, Any]:
    menu = catalog["menus"].get(menu_id)
    if not menu:
        die(f"unknown menu {menu_id}")
    for item in menu.get("items") or []:
        if str(item.get("index")) == str(index):
            return item
    for section in (menu.get("sections") or {}).values():
        for item in section.get("items") or []:
            if str(item.get("index")) == str(index):
                return item
    die(f"unknown item {menu_id}:{index}")
    raise AssertionError


def cmd_run(paths: Paths, args: argparse.Namespace) -> int:
    catalog = catalog_for(paths)
    item = find_menu_item(catalog, args.menu, args.index)
    fields = {}
    for pair in args.field or []:
        if "=" not in pair:
            die(f"expected name=value, got {pair!r}")
        key, value = pair.split("=", 1)
        fields[key] = value
    itype = item.get("type") or ""
    command = item.get("command") or ""
    menu_args = strip_pause(item.get("args") or "")
    if item.get("confirm") and args.confirm not in {"yes", "DELETE", "LOCKOUT"}:
        if "DELETE" in (item.get("description") or "") or "clean" in command:
            if fields.get("confirm") != "DELETE" and args.confirm != "DELETE":
                die("this action needs --confirm DELETE")
        elif args.confirm != "yes":
            die("this action needs --confirm yes")

    if itype == "install":
        ns = argparse.Namespace(module=command)
        return cmd_install(paths, ns)
    if itype in SERVICE_ACTIONS or itype.startswith("service_"):
        action = {
            "service_status": "status",
            "service_start": "start",
            "service_stop": "stop",
            "service_restart": "restart",
            "service_enable_start": "enable-start",
            "service_disable_stop": "disable-stop",
            "service_start_follow": "start",
        }.get(itype, "status")
        return cmd_service(paths, argparse.Namespace(unit=command, action=action))
    if itype == "documentation":
        return cmd_docs(paths, argparse.Namespace(name=command))
    if itype == "dialog":
        emit({"open_menu": command})
        return 0
    if itype == "command":
        die("raw shell commands are not exposed in Cockpit")
    if itype == "menu":
        die("menu builtins are not runnable")

    extra, env = extra_args_from_fields(itype, command, fields)
    if command == "ai-lookup" and "configure" in (item.get("args") or ""):
        binary = Path("/opt/retronas/bin/retronas-ai-lookup")
        if not binary.is_file():
            binary = paths.root / "bin" / "retronas-ai-lookup"
        cmd = [str(binary), *extra]
    elif itype == "dialog_input":
        script = resolve_script(paths, itype, command)
        if script is None:
            die("d_input.sh not found")
        cmd = ["bash", str(script), command]
    else:
        script = resolve_script(paths, itype if itype != "form" else "modal", command)
        if script is None:
            die(f"script not found for {itype} {command}")
        cmd = ["bash", str(script), *menu_args, *extra]

    if os.environ.get("RN_HELPER_DRY_RUN") == "1":
        print("DRY RUN " + " ".join(shlex.quote(c) for c in cmd))
        return 0
    return stream(cmd, env=env)


def cmd_docs(paths: Paths, args: argparse.Namespace) -> int:
    name = args.name
    if "/" in name or name.startswith("."):
        die("invalid documentation name")
    candidates = [
        paths.doc / name,
        paths.root / name,
        paths.root / "README.md" if name in {"README", "README.md"} else None,
        HERE.parents[1] / "README.md" if name in {"README", "README.md"} else None,
        HERE.parents[1] / "doc" / name,
    ]
    for path in candidates:
        if path and path.is_file():
            sys.stdout.write(path.read_text(encoding="utf-8", errors="replace"))
            return 0
    print(f"Documentation {name} is not installed. Install the doc module or open README.md.")
    return 0


def cmd_tools(paths: Paths, _args: argparse.Namespace) -> int:
    catalog = catalog_for(paths)
    emit({"tools": catalog["tools"]})
    return 0


def cmd_update_check(paths: Paths, args: argparse.Namespace) -> int:
    git = git_info(paths)
    changelog = ""
    git_bin = shutil.which("git")
    status = update_status(paths, git, fetch=bool(getattr(args, "fetch", False)))
    behind = int(status.get("behind") or 0)
    if git_bin and (paths.root / ".git").exists():
        log = run([git_bin, "-C", str(paths.root), "log", "--oneline", "-20",
                   f"HEAD..origin/{git['branch']}"], timeout=15)
        changelog = log.stdout or ""
        if not changelog:
            changelog = run([git_bin, "-C", str(paths.root), "log", "--oneline", "-20"],
                            timeout=15).stdout or ""
    branches = []
    if git_bin and (paths.root / ".git").exists():
        proc = run([git_bin, "-C", str(paths.root), "branch", "-r"], timeout=15)
        for line in (proc.stdout or "").splitlines():
            name = line.strip()
            if name and "HEAD" not in name:
                branches.append(name.split("/", 1)[-1])
    emit({
        "git": git,
        "behind": behind,
        "available": behind > 0,
        "changelog": changelog,
        "branches": branches,
    })
    return 0


def cmd_update(paths: Paths, _args: argparse.Namespace) -> int:
    script = paths.static / "update-retronas.sh"
    if not script.is_file():
        script = HERE.parents[1] / "scripts" / "static" / "update-retronas.sh"
    if os.environ.get("RN_HELPER_DRY_RUN") == "1":
        print(f"DRY RUN {script}")
        return 0
    return stream(["bash", str(script)])


def cmd_changelog(paths: Paths, _args: argparse.Namespace) -> int:
    return cmd_update_check(paths, _args)


def cmd_logs(paths: Paths, args: argparse.Namespace) -> int:
    name = args.name or "ansible"
    mapping = {
        "ansible": paths.logdir / "ansible.log",
        "retronas": paths.logdir / "retronas.log",
    }
    if name == "journal":
        return stream(["journalctl", "--no-pager", "-n", "200", "-u", "cockpit"])
    path = mapping.get(name)
    if path is None:
        # allow a basename inside logdir
        if not SAFE_NAME.match(name):
            die("invalid log name")
        path = paths.logdir / name
    if not path.is_file():
        print(f"log not found: {path}")
        return 0
    text = path.read_text(encoding="utf-8", errors="replace").splitlines()
    sys.stdout.write("\n".join(text[-400:]) + "\n")
    return 0


def cmd_menu(paths: Paths, args: argparse.Namespace) -> int:
    catalog = catalog_for(paths)
    menu = catalog["menus"].get(args.menu)
    if not menu:
        die(f"unknown menu {args.menu}")
    emit(menu)
    return 0


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(description="RetroNAS Cockpit helper")
    sub = parser.add_subparsers(dest="cmd", required=True)

    sub.add_parser("catalog")
    sub.add_parser("dashboard")
    p = sub.add_parser("modules")
    p.add_argument("--query", default="")
    p.add_argument("--category", default="")
    p = sub.add_parser("module-menu")
    p.add_argument("module")
    p = sub.add_parser("install")
    p.add_argument("module")
    p = sub.add_parser("reinstall")
    p.add_argument("module")
    p = sub.add_parser("remove")
    p.add_argument("module")
    sub.add_parser("services")
    p = sub.add_parser("service")
    p.add_argument("unit")
    p.add_argument("action")
    p = sub.add_parser("journal")
    p.add_argument("unit")
    p.add_argument("--lines", default="200")
    sub.add_parser("config-get")
    p = sub.add_parser("config-set")
    p.add_argument("key")
    p.add_argument("value")
    sub.add_parser("ai-get")
    p = sub.add_parser("ai-set")
    p.add_argument("pairs", nargs="+")
    p = sub.add_parser("run")
    p.add_argument("--menu", required=True)
    p.add_argument("--index", required=True)
    p.add_argument("--field", action="append", default=[])
    p.add_argument("--confirm", default="")
    p = sub.add_parser("docs")
    p.add_argument("name")
    sub.add_parser("tools")
    p = sub.add_parser("update-check")
    p.add_argument("--fetch", action="store_true")
    sub.add_parser("update")
    sub.add_parser("changelog")
    p = sub.add_parser("logs")
    p.add_argument("--name", default="ansible")
    p = sub.add_parser("menu")
    p.add_argument("menu")
    sub.add_parser("api-status")
    sub.add_parser("api-tokens")
    p = sub.add_parser("api-token-create")
    p.add_argument("--name", default="device")
    p = sub.add_parser("api-token-revoke")
    p.add_argument("token_id")
    sub.add_parser("api-pairing")
    return parser


def api_dir() -> Path:
    return HERE.parent / "api"


def load_token_store():
    api = api_dir()
    if str(api) not in sys.path:
        sys.path.insert(0, str(api))
    import token_store  # noqa: E402
    return token_store


def cmd_api_status(paths: Paths, _args: argparse.Namespace) -> int:
    store = load_token_store()
    emit(store.public_status(paths.root))
    return 0


def cmd_api_tokens(paths: Paths, _args: argparse.Namespace) -> int:
    store = load_token_store()
    emit({"tokens": store.list_tokens()})
    return 0


def cmd_api_token_create(paths: Paths, args: argparse.Namespace) -> int:
    store = load_token_store()
    created = store.create_device_token(args.name or "device")
    emit(created)
    return 0


def cmd_api_token_revoke(paths: Paths, args: argparse.Namespace) -> int:
    store = load_token_store()
    if not store.revoke_token(args.token_id):
        die(f"unknown token {args.token_id}")
    emit({"revoked": args.token_id})
    return 0


def cmd_api_pairing(paths: Paths, _args: argparse.Namespace) -> int:
    store = load_token_store()
    emit(store.create_pairing(paths.root))
    return 0


def main(argv: list[str] | None = None) -> int:
    parser = build_parser()
    args = parser.parse_args(argv)
    paths = Paths()
    dispatch = {
        "catalog": cmd_catalog,
        "dashboard": cmd_dashboard,
        "modules": cmd_modules,
        "module-menu": cmd_module_menu,
        "install": cmd_install,
        "reinstall": cmd_install,
        "remove": cmd_remove,
        "services": cmd_services,
        "service": cmd_service,
        "journal": cmd_journal,
        "config-get": cmd_config_get,
        "config-set": cmd_config_set,
        "ai-get": cmd_ai_get,
        "ai-set": cmd_ai_set,
        "run": cmd_run,
        "docs": cmd_docs,
        "tools": cmd_tools,
        "update-check": cmd_update_check,
        "update": cmd_update,
        "changelog": cmd_changelog,
        "logs": cmd_logs,
        "menu": cmd_menu,
        "api-status": cmd_api_status,
        "api-tokens": cmd_api_tokens,
        "api-token-create": cmd_api_token_create,
        "api-token-revoke": cmd_api_token_revoke,
        "api-pairing": cmd_api_pairing,
    }
    try:
        return dispatch[args.cmd](paths, args)
    except HelperError as exc:
        print(exc.message, file=sys.stderr)
        return exc.code


if __name__ == "__main__":
    raise SystemExit(main())
