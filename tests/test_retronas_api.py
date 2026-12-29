#!/usr/bin/env python3
"""Offline tests for the RetroNAS API, tokens, pairing, and OpenAPI schema."""
from __future__ import annotations

import json
import os
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
API_DIR = ROOT / "scripts" / "api"
sys.path.insert(0, str(API_DIR))

import token_store  # noqa: E402
from helper_bridge import HelperCallError  # noqa: E402
from retronas_api import create_app  # noqa: E402

from fastapi.testclient import TestClient  # noqa: E402


class FakeHelper:
    def __init__(self) -> None:
        self.calls: list[list[str]] = []

    def run_json(self, args):
        self.calls.append(list(args))
        if args[0] == "dashboard":
            return {"module_count": 164, "installed_count": 2, "git": {"branch": "testing"}}
        if args[0] == "modules":
            return {"modules": [{"id": "samba", "title": "samba"}], "count": 1}
        if args[0] == "catalog":
            return {"module_count": 164, "modules": []}
        if args[0] == "services":
            return {"services": [{"unit": "smbd", "active": "active"}]}
        if args[0] == "config-get":
            return {"values": {"retronas_user": "retronas", "retronas_wfc_wep_key": "********"}}
        if args[0] == "tools":
            return {"tools": []}
        if args[0] == "update-check":
            return {"available": False, "behind": 0}
        if args[0] == "menu":
            return {"title": args[1], "items": []}
        if args[0] == "ai-get":
            return {"values": {"RETRONAS_LLM_API_KEY": "********"}}
        raise HelperCallError("unexpected " + " ".join(args))

    def run_text(self, args):
        self.calls.append(list(args))
        if args[0] == "config-set" and args[2] == "********":
            return 1, "refusing to write a masked secret placeholder"
        return 0, "ok " + " ".join(args) + "\n"

    async def stream(self, args):
        self.calls.append(list(args))
        yield "PLAY [" + args[-1] + "]\n"
        yield json.dumps({"event": "exit", "code": 0}) + "\n"


class TokenStoreTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.state = Path(self.tmp.name)
        os.environ["RN_API_STATE"] = str(self.state)
        os.environ["RN_API_CONF"] = str(self.state / "retronas-api.conf")
        os.environ["RN_API_FORCE_INSTALLED"] = "1"
        (self.state / "retronas-api.conf").write_text(
            'HOST="127.0.0.1"\nPORT="8743"\nTLS="1"\n'
            f'CERT="{self.state / "server.crt"}"\nKEY="{self.state / "server.key"}"\n',
            encoding="utf-8",
        )

    def tearDown(self):
        self.tmp.cleanup()
        for key in ("RN_API_STATE", "RN_API_CONF", "RN_API_FORCE_INSTALLED"):
            os.environ.pop(key, None)

    def test_tokens_are_hashed_on_disk(self):
        created = token_store.create_device_token("pixel")
        self.assertTrue(created["token"].startswith("rnapi_"))
        disk = (self.state / "tokens.json").read_text(encoding="utf-8")
        self.assertNotIn(created["token"], disk)
        self.assertIn(token_store.hash_token(created["token"]), disk)
        listed = token_store.list_tokens()
        self.assertEqual(listed[0]["name"], "pixel")
        self.assertNotIn("token", listed[0])
        self.assertNotIn("hash", listed[0])
        verified = token_store.verify_device_token(created["token"])
        self.assertEqual(verified["id"], created["id"])
        self.assertTrue(token_store.revoke_token(created["id"]))
        self.assertIsNone(token_store.verify_device_token(created["token"]))

    def test_pairing_token_is_single_use(self):
        pairing = token_store.create_pairing_token()
        self.assertTrue(token_store.consume_pairing_token(pairing["token"]))
        self.assertFalse(token_store.consume_pairing_token(pairing["token"]))
        self.assertFalse(token_store.consume_pairing_token("nope"))

    def test_pairing_uri_contains_host_port_fingerprint_and_token(self):
        payload = token_store.create_pairing()
        self.assertIn("retronas://pair?", payload["uri"])
        self.assertIn("port=8743", payload["uri"])
        self.assertIn("pair=", payload["uri"])
        self.assertEqual(payload["port"], 8743)


class ApiTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.state = Path(self.tmp.name)
        os.environ["RN_API_STATE"] = str(self.state)
        os.environ["RN_API_CONF"] = str(self.state / "retronas-api.conf")
        (self.state / "retronas-api.conf").write_text(
            'HOST="127.0.0.1"\nPORT="8743"\nTLS="0"\nCERT=""\nKEY=""\n',
            encoding="utf-8",
        )
        self.helper = FakeHelper()
        self.app = create_app(helper=self.helper)
        self.client = TestClient(self.app)
        created = token_store.create_device_token("test-phone")
        self.token = created["token"]
        self.auth = {"Authorization": "Bearer " + self.token}

    def tearDown(self):
        self.tmp.cleanup()
        os.environ.pop("RN_API_STATE", None)
        os.environ.pop("RN_API_CONF", None)

    def test_health_and_openapi_are_public(self):
        health = self.client.get("/health")
        self.assertEqual(health.status_code, 200)
        schema = self.client.get("/openapi.json")
        self.assertEqual(schema.status_code, 200)
        payload = schema.json()
        self.assertTrue(str(payload.get("openapi", "")).startswith("3."))
        paths = payload.get("paths") or {}
        for needed in (
            "/api/v1/dashboard",
            "/api/v1/modules",
            "/api/v1/modules/{module}/install",
            "/api/v1/services",
            "/api/v1/config",
            "/api/v1/tools",
            "/api/v1/updates",
            "/api/v1/logs",
            "/api/v1/pair",
        ):
            self.assertIn(needed, paths)
        self.validate_openapi(payload)

    def validate_openapi(self, payload):
        self.assertIn("info", payload)
        self.assertEqual(payload["info"]["title"], "RetroNAS API")
        self.assertIn("paths", payload)
        for path, methods in payload["paths"].items():
            self.assertTrue(path.startswith("/"), path)
            self.assertIsInstance(methods, dict)
            for method, spec in methods.items():
                if method.startswith("x-"):
                    continue
                self.assertIn("responses", spec, f"{method} {path}")

    def test_dashboard_requires_token_and_uses_helper(self):
        denied = self.client.get("/api/v1/dashboard")
        self.assertEqual(denied.status_code, 401)
        ok = self.client.get("/api/v1/dashboard", headers=self.auth)
        self.assertEqual(ok.status_code, 200, ok.text)
        self.assertEqual(ok.json()["git"]["branch"], "testing")
        self.assertIn(["dashboard"], self.helper.calls)

    def test_config_secrets_stay_masked(self):
        payload = self.client.get("/api/v1/config", headers=self.auth).json()
        self.assertEqual(payload["values"]["retronas_wfc_wep_key"], "********")
        refused = self.client.put(
            "/api/v1/config",
            headers=self.auth,
            json={"key": "retronas_wfc_wep_key", "value": "********"},
        )
        self.assertEqual(refused.status_code, 400)

    def test_pair_issues_device_token(self):
        pairing = token_store.create_pairing_token()
        response = self.client.post(
            "/api/v1/pair",
            json={"pair_token": pairing["token"], "name": "iphone"},
        )
        self.assertEqual(response.status_code, 200, response.text)
        body = response.json()
        self.assertTrue(body["token"].startswith("rnapi_"))
        dash = self.client.get(
            "/api/v1/dashboard",
            headers={"Authorization": "Bearer " + body["token"]},
        )
        self.assertEqual(dash.status_code, 200)
        again = self.client.post(
            "/api/v1/pair",
            json={"pair_token": pairing["token"], "name": "iphone"},
        )
        self.assertEqual(again.status_code, 401)

    def test_install_streams_over_websocket(self):
        started = self.client.post("/api/v1/modules/samba/install", headers=self.auth)
        self.assertEqual(started.status_code, 200, started.text)
        job_id = started.json()["job_id"]
        with self.client.websocket_connect(
            f"/api/v1/jobs/{job_id}/stream?token={self.token}"
        ) as ws:
            lines = []
            for _ in range(8):
                message = ws.receive_text()
                lines.append(message)
                if '"event": "done"' in message or '"event":"done"' in message:
                    break
        blob = "".join(lines)
        self.assertIn("PLAY [samba]", blob)
        self.assertIn(["install", "samba"], self.helper.calls)

    def test_service_and_logs_wrap_helper(self):
        services = self.client.get("/api/v1/services", headers=self.auth)
        self.assertEqual(services.status_code, 200)
        started = self.client.post("/api/v1/services/smbd/restart", headers=self.auth)
        self.assertEqual(started.status_code, 200)
        logs = self.client.get("/api/v1/logs?name=ansible", headers=self.auth)
        self.assertEqual(logs.status_code, 200)
        self.assertIn(["service", "smbd", "restart"], self.helper.calls)

    def test_revoked_token_cannot_call_api(self):
        listed = self.client.get("/api/v1/tokens", headers=self.auth).json()["tokens"]
        token_id = listed[0]["id"]
        revoked = self.client.delete(f"/api/v1/tokens/{token_id}", headers=self.auth)
        self.assertEqual(revoked.status_code, 200)
        denied = self.client.get("/api/v1/dashboard", headers=self.auth)
        self.assertEqual(denied.status_code, 401)


class FirewallAndInstallTests(unittest.TestCase):
    def test_playbook_never_opens_retro_zone(self):
        text = (ROOT / "ansible" / "install_retronas_api.yml").read_text(encoding="utf-8")
        self.assertIn("zone: modern, service: retronas-api", text)
        self.assertIn("zone: mgmt, service: retronas-api", text)
        self.assertNotIn("zone: retro, service: retronas-api", text)
        self.assertIn("_retronas._tcp", (ROOT / "ansible" / "templates" /
                                         "install_retronas_api" / "avahi" /
                                         "retronas-api.service.j2").read_text(encoding="utf-8"))

    def test_zones_playbook_reapplies_api_without_retro(self):
        text = (ROOT / "ansible" / "install_firewalld-zones.yml").read_text(encoding="utf-8")
        self.assertIn('service: "retronas-api"', text)
        block = text.split('name: "retronas_api"', 1)[1].split("- name:", 1)[0]
        self.assertIn('zone: "modern"', block)
        self.assertIn('zone: "mgmt"', block)
        self.assertNotIn('zone: "retro"', block)

    def test_menu_and_docs_exist(self):
        self.assertTrue((ROOT / "config" / "menu" / "retronas_api.json").is_file())
        self.assertTrue((ROOT / "doc" / "retronas-api.md").is_file())
        self.assertTrue((ROOT / "doc" / "mobile-app-spec.md").is_file())
        install = json.loads((ROOT / "config" / "menu" / "install.json").read_text(encoding="utf-8"))
        ids = [item.get("id") for item in install["menu"]["items"]]
        self.assertIn("retronas_api", ids)


if __name__ == "__main__":
    unittest.main()
