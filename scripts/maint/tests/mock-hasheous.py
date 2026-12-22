#!/usr/bin/env python3
#
# Minimal mock of the Hasheous hash lookup API for test-romimport-dat.sh.
#
#   mock-hasheous.py <port> <config.json> <request-log>
#
# POST /api/v1/Lookup/ByHash answers like hasheous.org (checked against the live API):
#   200 + JSON ("signatures" per source with returnAllSources=true), 404 + text when unknown.
# config.json: {"found": {md5: {"title", "name", "sources": {source: system}}},
#               "error": [md5...] (HTTP 500), "ratelimit": [md5...] (HTTP 429 once, then answers)}
# Every request body is appended to the log as one JSON line.
#
import json
import sys
from http.server import BaseHTTPRequestHandler, HTTPServer

port, cfg_path, log_path = int(sys.argv[1]), sys.argv[2], sys.argv[3]
cfg = json.load(open(cfg_path))
limited = set()


def answer(md5, spec):
    sigs = {}
    for source, system in spec["sources"].items():
        sigs[source] = [{
            "game": {"id": "1", "name": spec["title"], "system": system, "year": "1999", "publisher": "Test"},
            "rom": {"id": "2", "name": spec["name"], "md5": md5, "signatureSource": source},
        }]
    return {
        "id": 4242, "name": spec["title"],
        "platform": {"name": "Test Platform", "metadata": []},
        "publisher": {"name": "Test", "metadata": []},
        "signatures": sigs,
        "metadata": [{"objectType": "Game", "source": "IGDB", "link": "https://www.igdb.com/games/test"}],
        "attributes": [],
    }


class H(BaseHTTPRequestHandler):
    def log_message(self, *a):
        pass

    def reply(self, code, body, ctype="application/json", headers=None):
        data = body.encode() if isinstance(body, str) else json.dumps(body).encode()
        self.send_response(code)
        self.send_header("Content-Type", ctype)
        self.send_header("Content-Length", str(len(data)))
        for k, v in (headers or {}).items():
            self.send_header(k, v)
        self.end_headers()
        self.wfile.write(data)

    def do_POST(self):
        raw = self.rfile.read(int(self.headers.get("Content-Length", 0)))
        body = json.loads(raw or b"{}")
        with open(log_path, "a") as fh:
            fh.write(json.dumps({"path": self.path, "body": body, "ua": self.headers.get("User-Agent", "")}) + "\n")
        if not self.path.startswith("/api/v1/Lookup/ByHash"):
            return self.reply(404, "no such route", "text/plain")
        md5 = body.get("md5", "")
        if md5 in cfg.get("ratelimit", []) and md5 not in limited:
            limited.add(md5)
            return self.reply(429, "slow down", "text/plain", {"Retry-After": "1"})
        if md5 in cfg.get("error", []):
            return self.reply(500, "boom", "text/plain")
        if md5 in cfg["found"]:
            return self.reply(200, answer(md5, cfg["found"][md5]))
        self.reply(404, "The provided hash was not found in any signature database.", "text/plain")


HTTPServer(("127.0.0.1", port), H).serve_forever()
