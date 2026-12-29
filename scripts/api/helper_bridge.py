#!/usr/bin/env python3
"""Call the same Cockpit helper the plugin uses.

Production uses a subprocess so Ansible streaming and allowlists stay in one
place. Tests inject a mock with the same methods.
"""
from __future__ import annotations

import asyncio
import json
import os
import sys
from pathlib import Path
from typing import Any, AsyncIterator, Protocol

HERE = Path(__file__).resolve().parent
DEFAULT_HELPER = HERE.parent / "cockpit" / "retronas_cockpit.py"


class HelperClient(Protocol):
    def run_json(self, args: list[str]) -> Any:
        ...

    def run_text(self, args: list[str]) -> tuple[int, str]:
        ...

    def stream(self, args: list[str]) -> AsyncIterator[str]:
        ...


class SubprocessHelper:
    def __init__(self, helper: Path | None = None) -> None:
        env_helper = os.environ.get("RN_HELPER")
        self.helper = Path(env_helper) if env_helper else (helper or DEFAULT_HELPER)
        self.python = os.environ.get("RN_HELPER_PYTHON", sys.executable)

    def _argv(self, args: list[str]) -> list[str]:
        return [self.python, str(self.helper), *args]

    def _env(self) -> dict[str, str]:
        merged = os.environ.copy()
        merged["RETRONAS_NONINTERACTIVE"] = "1"
        merged.setdefault("PYTHONUNBUFFERED", "1")
        return merged

    def run_text(self, args: list[str]) -> tuple[int, str]:
        import subprocess
        proc = subprocess.run(
            self._argv(args),
            capture_output=True,
            text=True,
            env=self._env(),
            check=False,
        )
        output = (proc.stdout or "") + (("\n" + proc.stderr) if proc.stderr else "")
        return proc.returncode, output

    def run_json(self, args: list[str]) -> Any:
        code, output = self.run_text(args)
        if code != 0:
            raise HelperCallError(output.strip() or f"helper exited {code}", code)
        text = output.strip()
        start_obj = text.find("{")
        start_arr = text.find("[")
        start = start_obj
        if start_arr != -1 and (start == -1 or start_arr < start):
            start = start_arr
        if start == -1:
            raise HelperCallError(text or "empty helper response", 1)
        return json.loads(text[start:])

    async def stream(self, args: list[str]) -> AsyncIterator[str]:
        proc = await asyncio.create_subprocess_exec(
            *self._argv(args),
            stdout=asyncio.subprocess.PIPE,
            stderr=asyncio.subprocess.STDOUT,
            env=self._env(),
        )
        assert proc.stdout is not None
        while True:
            line = await proc.stdout.readline()
            if not line:
                break
            yield line.decode("utf-8", "replace")
        rc = await proc.wait()
        yield json.dumps({"event": "exit", "code": rc}) + "\n"


class HelperCallError(Exception):
    def __init__(self, message: str, code: int = 1) -> None:
        super().__init__(message)
        self.message = message
        self.code = code
