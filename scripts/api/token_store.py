#!/usr/bin/env python3
"""Hashed per-device API tokens and one-time pairing tokens.

Tokens are stored as SHA-256 hashes. Plaintext is returned only at creation.
State lives under RN_API_STATE (default /var/lib/retronas-api).
"""
from __future__ import annotations

import hashlib
import hmac
import json
import os
import secrets
import socket
import time
from pathlib import Path
from typing import Any
from urllib.parse import quote

MASK_PREFIX = "rnapi_"
PAIR_PREFIX = "rnpair_"
DEFAULT_STATE = "/var/lib/retronas-api"
DEFAULT_CONF = "/etc/retronas/retronas-api.conf"
PAIR_TTL_SECONDS = 600


def state_dir() -> Path:
    return Path(os.environ.get("RN_API_STATE", DEFAULT_STATE))


def tokens_path() -> Path:
    return state_dir() / "tokens.json"


def pairing_path() -> Path:
    return state_dir() / "pairing.json"


def conf_path() -> Path:
    return Path(os.environ.get("RN_API_CONF", DEFAULT_CONF))


def hash_token(token: str) -> str:
    return hashlib.sha256(token.encode("utf-8")).hexdigest()


def _now() -> int:
    return int(time.time())


def _read_json(path: Path, default: Any) -> Any:
    if not path.is_file():
        return default
    try:
        return json.loads(path.read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return default


def _write_json(path: Path, payload: Any) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.with_suffix(path.suffix + ".tmp")
    tmp.write_text(json.dumps(payload, indent=2) + "\n", encoding="utf-8")
    os.replace(tmp, path)
    try:
        os.chmod(path, 0o600)
    except OSError:
        pass


def load_tokens() -> list[dict[str, Any]]:
    data = _read_json(tokens_path(), {"tokens": []})
    tokens = data.get("tokens") if isinstance(data, dict) else []
    return [row for row in tokens if isinstance(row, dict)]


def save_tokens(tokens: list[dict[str, Any]]) -> None:
    _write_json(tokens_path(), {"tokens": tokens})


def public_token(row: dict[str, Any]) -> dict[str, Any]:
    return {
        "id": row.get("id"),
        "name": row.get("name"),
        "created": row.get("created"),
        "last_used": row.get("last_used"),
        "prefix": row.get("prefix"),
    }


def list_tokens() -> list[dict[str, Any]]:
    return [public_token(row) for row in load_tokens()]


def create_device_token(name: str) -> dict[str, Any]:
    label = (name or "device").strip()[:80] or "device"
    token = MASK_PREFIX + secrets.token_urlsafe(32)
    token_id = secrets.token_hex(8)
    row = {
        "id": token_id,
        "name": label,
        "hash": hash_token(token),
        "prefix": token[:12],
        "created": _now(),
        "last_used": None,
    }
    tokens = load_tokens()
    tokens.append(row)
    save_tokens(tokens)
    public = public_token(row)
    public["token"] = token
    return public


def revoke_token(token_id: str) -> bool:
    tokens = load_tokens()
    kept = [row for row in tokens if row.get("id") != token_id]
    if len(kept) == len(tokens):
        return False
    save_tokens(kept)
    return True


def verify_device_token(token: str) -> dict[str, Any] | None:
    if not token:
        return None
    digest = hash_token(token)
    tokens = load_tokens()
    matched = None
    for row in tokens:
        stored = str(row.get("hash") or "")
        if stored and hmac.compare_digest(stored, digest):
            matched = row
            break
    if matched is None:
        return None
    matched["last_used"] = _now()
    save_tokens(tokens)
    return public_token(matched)


def load_pairing() -> dict[str, Any] | None:
    data = _read_json(pairing_path(), None)
    return data if isinstance(data, dict) else None


def create_pairing_token() -> dict[str, Any]:
    token = PAIR_PREFIX + secrets.token_urlsafe(24)
    payload = {
        "hash": hash_token(token),
        "created": _now(),
        "expires": _now() + PAIR_TTL_SECONDS,
        "used": False,
    }
    _write_json(pairing_path(), payload)
    return {"token": token, "expires": payload["expires"], "ttl": PAIR_TTL_SECONDS}


def consume_pairing_token(token: str) -> bool:
    data = load_pairing()
    if not data or data.get("used"):
        return False
    if int(data.get("expires") or 0) < _now():
        return False
    stored = str(data.get("hash") or "")
    if not stored or not hmac.compare_digest(stored, hash_token(token or "")):
        return False
    data["used"] = True
    _write_json(pairing_path(), data)
    return True


def read_conf() -> dict[str, str]:
    values = {
        "HOST": "0.0.0.0",
        "PORT": "8743",
        "TLS": "1",
        "CERT": "/etc/retronas/api/server.crt",
        "KEY": "/etc/retronas/api/server.key",
        "ADVERTISE_HOST": "",
    }
    path = conf_path()
    if path.is_file():
        for raw in path.read_text(encoding="utf-8", errors="replace").splitlines():
            line = raw.strip()
            if not line or line.startswith("#") or "=" not in line:
                continue
            key, value = line.split("=", 1)
            values[key.strip()] = value.strip().strip('"').strip("'")
    for key in ("HOST", "PORT", "TLS", "CERT", "KEY", "ADVERTISE_HOST"):
        env_key = f"RN_API_{key}"
        if os.environ.get(env_key):
            values[key] = os.environ[env_key]
    return values


def cert_fingerprint(cert_path: str | Path | None = None) -> str:
    path = Path(cert_path or read_conf()["CERT"])
    if not path.is_file():
        return ""
    data = path.read_bytes()
    # PEM to DER if needed
    if b"-----BEGIN" in data:
        try:
            import ssl
            der = ssl.PEM_cert_to_DER_cert(data.decode("ascii", "replace"))
        except Exception:
            der = data
    else:
        der = data
    digest = hashlib.sha256(der).hexdigest().upper()
    return "SHA256:" + ":".join(digest[i:i + 2] for i in range(0, len(digest), 2))


def advertise_host() -> str:
    conf = read_conf()
    if conf.get("ADVERTISE_HOST"):
        return conf["ADVERTISE_HOST"]
    try:
        hostname = socket.gethostname()
        if hostname:
            return hostname
    except OSError:
        pass
    return "retronas.local"


def pairing_uri(host: str, port: int, fingerprint: str, pair_token: str) -> str:
    return (
        "retronas://pair?"
        f"v=1&host={quote(host)}&port={int(port)}"
        f"&fp={quote(fingerprint)}&pair={quote(pair_token)}&tls=1"
    )


def qr_svg(payload: str) -> str:
    try:
        import segno
    except ImportError:
        return ""
    qr = segno.make(payload, error="m")
    return qr.svg_inline(scale=4, border=2)


def create_pairing(root: Path | None = None) -> dict[str, Any]:
    conf = read_conf()
    created = create_pairing_token()
    host = advertise_host()
    port = int(conf.get("PORT") or 8743)
    fingerprint = cert_fingerprint(conf.get("CERT"))
    uri = pairing_uri(host, port, fingerprint, created["token"])
    return {
        "host": host,
        "port": port,
        "fingerprint": fingerprint,
        "pair_token": created["token"],
        "expires": created["expires"],
        "ttl": created["ttl"],
        "uri": uri,
        "svg": qr_svg(uri),
        "tls": True,
        "root": str(root) if root else "",
    }


def public_status(root: Path | None = None) -> dict[str, Any]:
    conf = read_conf()
    unit_active = "unknown"
    try:
        import shutil
        import subprocess
        if shutil.which("systemctl"):
            proc = subprocess.run(
                ["systemctl", "is-active", "retronas-api"],
                capture_output=True, text=True, timeout=8, check=False,
            )
            unit_active = (proc.stdout or proc.stderr or "unknown").strip()
    except (OSError, subprocess.TimeoutExpired):
        unit_active = "unknown"
    cert = Path(conf.get("CERT") or "")
    return {
        "installed": Path("/etc/systemd/system/retronas-api.service").is_file()
        or os.environ.get("RN_API_FORCE_INSTALLED") == "1",
        "service": unit_active,
        "host": conf.get("HOST"),
        "port": int(conf.get("PORT") or 8743),
        "tls": conf.get("TLS") not in {"0", "false", "no"},
        "fingerprint": cert_fingerprint(cert) if cert else "",
        "advertise_host": advertise_host(),
        "token_count": len(load_tokens()),
        "mdns": "_retronas._tcp",
        "openapi": "/openapi.json",
        "root": str(root) if root else "",
    }
