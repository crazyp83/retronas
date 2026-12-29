#!/usr/bin/env python3
"""Terminal helper for RetroNAS API tokens, pairing, and status."""
from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
if str(HERE) not in sys.path:
    sys.path.insert(0, str(HERE))

import token_store  # noqa: E402


def emit(data) -> None:
    json.dump(data, sys.stdout, indent=2)
    sys.stdout.write("\n")


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="RetroNAS API administration")
    sub = parser.add_subparsers(dest="cmd", required=True)
    sub.add_parser("status")
    sub.add_parser("tokens")
    p = sub.add_parser("token-create")
    p.add_argument("--name", default="device")
    p = sub.add_parser("token-revoke")
    p.add_argument("token_id")
    sub.add_parser("pairing")
    sub.add_parser("fingerprint")
    args = parser.parse_args(argv)

    if args.cmd == "status":
        emit(token_store.public_status())
        return 0
    if args.cmd == "tokens":
        emit({"tokens": token_store.list_tokens()})
        return 0
    if args.cmd == "token-create":
        created = token_store.create_device_token(args.name)
        print("Store this token now. It is not saved in plaintext.")
        emit(created)
        return 0
    if args.cmd == "token-revoke":
        if not token_store.revoke_token(args.token_id):
            print(f"unknown token {args.token_id}", file=sys.stderr)
            return 1
        emit({"revoked": args.token_id})
        return 0
    if args.cmd == "pairing":
        payload = token_store.create_pairing()
        print("Scan this URI in the RetroNAS app. The pairing token is single-use.")
        print(payload["uri"])
        if payload.get("svg"):
            svg_path = token_store.state_dir() / "pairing.svg"
            svg_path.write_text(payload["svg"], encoding="utf-8")
            print(f"QR SVG: {svg_path}")
        emit({k: payload[k] for k in payload if k != "svg"})
        return 0
    if args.cmd == "fingerprint":
        print(token_store.cert_fingerprint())
        return 0
    return 1


if __name__ == "__main__":
    raise SystemExit(main())
