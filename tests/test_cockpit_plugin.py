#!/usr/bin/env python3
"""Offline tests for the RetroNAS Cockpit plugin, catalog, and helper."""
from __future__ import annotations

import json
import os
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
CATALOG = ROOT / "scripts" / "cockpit" / "menu_catalog.py"
HELPER = ROOT / "scripts" / "cockpit" / "retronas_cockpit.py"
MANIFEST = ROOT / "cockpit" / "retronas" / "manifest.json"
PLUGIN = ROOT / "cockpit" / "retronas"


def run(cmd, env=None, cwd=None):
    merged = os.environ.copy()
    if env:
        merged.update(env)
    return subprocess.run(cmd, cwd=cwd or ROOT, env=merged, text=True,
                          capture_output=True, check=False)


class CatalogTests(unittest.TestCase):
    def test_catalog_check(self):
        proc = run([sys.executable, str(CATALOG), "--check"])
        self.assertEqual(proc.returncode, 0, proc.stderr)
        self.assertIn("164 modules", proc.stdout)

    def test_new_menu_appears_automatically(self):
        with tempfile.TemporaryDirectory() as tmp:
            menu_dir = Path(tmp) / "menu"
            shutil.copytree(ROOT / "config" / "menu", menu_dir)
            extra = {
                "menu": {
                    "title": "brandnew",
                    "description": "A module added after the plugin shipped",
                    "id": "brandnew",
                    "prompt": "",
                    "type": "menu",
                    "items": [
                        {"index": "01", "title": "Back", "description": "",
                         "id": "", "prompt": "", "type": "menu", "group": "",
                         "command": "EXIT_OK", "args": ""},
                        {"index": "02", "title": "Install", "description": "Install brandnew",
                         "id": "brandnew", "prompt": "", "type": "install", "group": "",
                         "command": "brandnew", "args": ""},
                    ],
                }
            }
            (menu_dir / "brandnew.json").write_text(json.dumps(extra), encoding="utf-8")
            install = json.loads((menu_dir / "install.json").read_text(encoding="utf-8"))
            install["menu"]["items"].append({
                "index": "166",
                "title": "brandnew",
                "description": "A module added after the plugin shipped",
                "id": "brandnew",
                "prompt": "",
                "type": "dialog",
                "group": "",
                "command": "brandnew",
                "args": "",
            })
            (menu_dir / "install.json").write_text(json.dumps(install), encoding="utf-8")
            proc = run([sys.executable, str(CATALOG), "--menu-dir", str(menu_dir)])
            self.assertEqual(proc.returncode, 0, proc.stderr)
            catalog = json.loads(proc.stdout)
            ids = {m["id"] for m in catalog["modules"]}
            self.assertIn("brandnew", ids)
            self.assertIn("brandnew", catalog["menus"])
            self.assertEqual(catalog["module_count"], 165)

    def test_pages_cover_required_admin_views(self):
        proc = run([sys.executable, str(CATALOG)])
        self.assertEqual(proc.returncode, 0, proc.stderr)
        catalog = json.loads(proc.stdout)
        page_ids = [p["id"] for p in catalog["pages"]]
        for needed in ("dashboard", "modules", "services", "configuration",
                       "tools", "updates", "logs"):
            self.assertIn(needed, page_ids)
        self.assertGreaterEqual(len(catalog["services"]), 10)
        self.assertGreaterEqual(len(catalog["tools"]), 20)
        samba = catalog["menus"]["samba"]
        types = {item["type"] for item in samba["items"]}
        self.assertIn("install", types)
        self.assertIn("service_start", types)


class ManifestTests(unittest.TestCase):
    def test_manifest_and_plugin_files(self):
        data = json.loads(MANIFEST.read_text(encoding="utf-8"))
        self.assertEqual(data["name"], "retronas")
        self.assertIn("index", data["tools"])
        self.assertEqual(data["tools"]["index"]["label"], "RetroNAS")
        for name in ("index.html", "retronas.js", "retronas.css", "manifest.json"):
            self.assertTrue((PLUGIN / name).is_file(), name)
        html = (PLUGIN / "index.html").read_text(encoding="utf-8")
        self.assertIn("../base1/cockpit.js", html)
        self.assertIn("patternfly.css", html)
        js = (PLUGIN / "retronas.js").read_text(encoding="utf-8")
        self.assertIn("superuser: \"try\"", js)
        self.assertIn("cockpit.spawn", js)
        for page in ("dashboard", "modules", "services", "configuration",
                     "tools", "updates", "logs"):
            self.assertIn(f'data-page="{page}"', html)


class HelperTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.root = Path(self.tmp.name)
        (self.root / "config" / "menu").mkdir(parents=True)
        shutil.copytree(ROOT / "config" / "menu", self.root / "config" / "menu",
                        dirs_exist_ok=True)
        (self.root / "ansible").mkdir()
        shutil.copy(ROOT / "ansible" / "retronas_vars.yml.default",
                    self.root / "ansible" / "retronas_vars.yml")
        (self.root / "log").mkdir()
        (self.root / "log" / "ansible.log").write_text("PLAY RECAP\n", encoding="utf-8")
        self.ai = self.root / "ai-lookup.env"
        self.ai.write_text(
            "RETRONAS_LLM_API_KEY=super-secret-key\nRETRONAS_LLM_MODEL=demo\n",
            encoding="utf-8",
        )
        self.env = {
            "RN_ROOT": str(self.root),
            "RN_MENU_DIR": str(self.root / "config" / "menu"),
            "RN_ANCFG": str(self.root / "ansible" / "retronas_vars.yml"),
            "RN_AI_ENV": str(self.ai),
            "RN_LOGDIR": str(self.root / "log"),
            "RN_ANDIR": str(ROOT / "ansible"),
            "RN_PACKAGES_INI": str(self.root / "retronas_packages.ini"),
            "RN_HELPER_DRY_RUN": "1",
        }

    def tearDown(self):
        self.tmp.cleanup()

    def helper(self, *args):
        return run([sys.executable, str(HELPER), *args], env=self.env)

    def test_config_and_ai_secrets_are_masked(self):
        proc = self.helper("ai-get")
        self.assertEqual(proc.returncode, 0, proc.stderr)
        payload = json.loads(proc.stdout)
        self.assertEqual(payload["values"]["RETRONAS_LLM_API_KEY"], "********")
        self.assertEqual(payload["values"]["RETRONAS_LLM_MODEL"], "demo")
        self.assertNotIn("super-secret-key", proc.stdout)

        proc = self.helper("config-get")
        self.assertEqual(proc.returncode, 0, proc.stderr)
        payload = json.loads(proc.stdout)
        self.assertIn("retronas_path", payload["values"])

    def test_ai_set_does_not_overwrite_masked_secret(self):
        self.env["RN_HELPER_DRY_RUN"] = "0"
        proc = self.helper("ai-set", "RETRONAS_LLM_API_KEY=********",
                           "RETRONAS_LLM_MODEL=other")
        self.assertEqual(proc.returncode, 0, proc.stderr)
        text = self.ai.read_text(encoding="utf-8")
        self.assertIn("super-secret-key", text)
        self.assertIn("RETRONAS_LLM_MODEL=other", text)

    def test_config_set_and_dry_run_install(self):
        self.env["RN_HELPER_DRY_RUN"] = "0"
        proc = self.helper("config-set", "retronas_user", "pi")
        self.assertEqual(proc.returncode, 0, proc.stderr)
        text = (self.root / "ansible" / "retronas_vars.yml").read_text(encoding="utf-8")
        self.assertIn('retronas_user: "pi"', text)
        self.env["RN_HELPER_DRY_RUN"] = "1"
        proc = self.helper("install", "samba")
        self.assertEqual(proc.returncode, 0, proc.stderr)
        self.assertIn("DRY RUN install samba", proc.stdout)

    def test_rejects_unsafe_names(self):
        proc = self.helper("install", "samba;reboot")
        self.assertNotEqual(proc.returncode, 0)
        proc = self.helper("service", "smbd;id", "status")
        self.assertNotEqual(proc.returncode, 0)

    def test_modules_filter(self):
        proc = self.helper("modules", "--query", "samba")
        self.assertEqual(proc.returncode, 0, proc.stderr)
        payload = json.loads(proc.stdout)
        ids = {m["id"] for m in payload["modules"]}
        self.assertTrue(any("samba" in i or i == "smbmounter" for i in ids) or
                        any("samba" in (m["title"] + m["description"]).lower()
                            for m in payload["modules"]))

    def test_logs(self):
        proc = self.helper("logs", "--name", "ansible")
        self.assertEqual(proc.returncode, 0, proc.stderr)
        self.assertIn("PLAY RECAP", proc.stdout)


class NoninteractiveScriptTests(unittest.TestCase):
    def test_pause_is_noop_when_noninteractive(self):
        script = r"""
        PAUSEMSG='Press enter'
        source "%s"
        RETRONAS_NONINTERACTIVE=1
        PAUSE
        CLEAR
        echo paused-ok
        """ % (ROOT / "lib" / "common.sh")
        proc = run(["bash", "-c", script])
        self.assertEqual(proc.returncode, 0, proc.stderr)
        self.assertIn("paused-ok", proc.stdout)
        self.assertNotIn("Press enter", proc.stdout)

    def test_git_switch_branch_cli_help_and_refuse(self):
        # The script sources RetroNAS config; only check the new flags parse
        # when config is absent by inspecting the file, plus bash -n.
        text = (ROOT / "scripts" / "static" / "git-switch-branch.sh").read_text(encoding="utf-8")
        self.assertIn("--branch", text)
        self.assertIn("--list", text)
        proc = run(["bash", "-n", str(ROOT / "scripts" / "static" / "git-switch-branch.sh")])
        self.assertEqual(proc.returncode, 0, proc.stderr)

    def test_d_input_noninteractive_writes_value(self):
        with tempfile.TemporaryDirectory() as tmp:
            tmp_path = Path(tmp)
            cfg = tmp_path / "retronas.cfg"
            ancfg = tmp_path / "retronas_vars.yml"
            ancfg.write_text('retronas_user: "retronas"\nretronas_path: "/data/retronas"\n',
                             encoding="utf-8")
            cfg.write_text(
                "\n".join([
                    f'export RNDIR="{ROOT}"',
                    f'export LIBDIR="{ROOT / "lib"}"',
                    f'export DIDIR="{ROOT / "dialog"}"',
                    f'export ANCFG="{ancfg}"',
                    'export OLDRNUSER="retronas"',
                    'export OLDRNGROUP="retronas"',
                    'export OLDRNPATH="/data/retronas"',
                    'export APPNAME="RetroNAS"',
                    'export PAUSEMSG="Press enter"',
                    'export IPADDMSG=""',
                    'export IPADDMSGNO=""',
                    'export MW=80',
                    'export MH=24',
                ]) + "\n",
                encoding="utf-8",
            )
            env = {
                "RN_CONFIG": str(cfg),
                "RETRONAS_NONINTERACTIVE": "1",
                "RETRONAS_VALUE": "pi",
            }
            user = os.environ.get("USER") or "root"
            env["RETRONAS_VALUE"] = user
            proc = run(["bash", str(ROOT / "dialog" / "d_input.sh"), "update-user"], env=env)
            self.assertEqual(proc.returncode, 0, proc.stdout + proc.stderr)
            text = ancfg.read_text(encoding="utf-8")
            self.assertIn(f'retronas_user: "{user}"', text)

    def test_modified_scripts_parse(self):
        files = [
            "dialog/d_input.sh",
            "dialog/retronas_password.sh",
            "dialog/wifi_password.sh",
            "dialog/profiles.sh",
            "dialog/retronas_fixperms.sh",
            "dialog/romimportsystem.sh",
            "dialog/romverifysystem.sh",
            "dialog/romimportdatsystem.sh",
            "dialog/tcpser_edit.sh",
            "dialog/tcpser_status.sh",
            "dialog/adtpro_serial_edit.sh",
            "dialog/adtpro_ethernet_edit.sh",
            "dialog/adtpro_localhost_edit.sh",
            "dialog/dexdrive_serial_edit.sh",
            "dialog/dexdrive_memcards.sh",
            "dialog/zterm_edit.sh",
            "dialog/gogrepo.sh",
            "scripts/static/git-switch-branch.sh",
            "scripts/static/romimport-clean.sh",
            "scripts/static/romimport-dat-menu.sh",
            "lib/common.sh",
        ]
        for rel in files:
            proc = run(["bash", "-n", str(ROOT / rel)])
            self.assertEqual(proc.returncode, 0, f"{rel}: {proc.stderr}")

    def test_password_noninteractive_rejects_mismatch(self):
        with tempfile.TemporaryDirectory() as tmp:
            cfg = Path(tmp) / "retronas.cfg"
            cfg.write_text(
                f'export LIBDIR="{ROOT / "lib"}"\n'
                f'export DIDIR="{ROOT / "dialog"}"\n'
                'export APPNAME="RetroNAS"\n'
                'export PAUSEMSG="Press enter"\n',
                encoding="utf-8",
            )
            proc = run(["bash", str(ROOT / "dialog" / "retronas_password.sh"),
                        "--password", "one", "--password2", "two"],
                       env={"RN_CONFIG": str(cfg)})
            self.assertNotEqual(proc.returncode, 0)
            self.assertIn("do not match", proc.stdout + proc.stderr)

    def test_firewalld_helper_already_noninteractive(self):
        text = (ROOT / "scripts" / "static" / "firewalld-zones-config.sh").read_text(encoding="utf-8")
        self.assertIn("firewalld-zones-config.sh set", text)
        self.assertIn("--allow-lockout", text)

    def test_romimport_template_accepts_confirm_flag(self):
        text = (ROOT / "ansible" / "templates" / "install_romimport" / "romimport.sh.j2").read_text(encoding="utf-8")
        self.assertIn("CONFIRM_DELETE", text)
        self.assertIn("-D", text)


class InstallAndDocsTests(unittest.TestCase):
    def test_cockpit_playbook_installs_plugin_by_default(self):
        text = (ROOT / "ansible" / "install_cockpit.yml").read_text(encoding="utf-8")
        self.assertIn("install_cockpit_retronas_plugin.yml", text)
        plugin = (ROOT / "ansible" / "install_cockpit-retronas.yml").read_text(encoding="utf-8")
        self.assertIn("/usr/share/cockpit/retronas", plugin)
        self.assertNotIn("github.com/retronas/cockpit-retronas", plugin)

    def test_menu_entries(self):
        cockpit = json.loads((ROOT / "config" / "menu" / "cockpit.json").read_text(encoding="utf-8"))
        commands = [i.get("command") for i in cockpit["menu"]["items"]]
        self.assertIn("cockpit-retronas", commands)

    def test_docs_exist(self):
        self.assertTrue((ROOT / "doc" / "Cockpit.md").is_file())
        self.assertTrue((ROOT / "docs" / "cockpit.html").is_file())
        readme = (ROOT / "README.md").read_text(encoding="utf-8")
        self.assertIn("Cockpit", readme)
        self.assertIn("9090", readme)


if __name__ == "__main__":
    unittest.main()
