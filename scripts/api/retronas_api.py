#!/usr/bin/env python3
"""RetroNAS authenticated HTTP + WebSocket API.

Wraps scripts/cockpit/retronas_cockpit.py. OpenAPI is served at /openapi.json.
"""
import argparse
import asyncio
import json
import sys
import uuid
from pathlib import Path
from typing import Annotated, Any

HERE = Path(__file__).resolve().parent
if str(HERE) not in sys.path:
    sys.path.insert(0, str(HERE))

from helper_bridge import HelperCallError, SubprocessHelper  # noqa: E402
import token_store  # noqa: E402

try:
    from fastapi import Depends, FastAPI, Header, HTTPException, Query, WebSocket, WebSocketDisconnect
    from fastapi.responses import JSONResponse, PlainTextResponse
    from pydantic import BaseModel, Field
except ImportError as exc:  # pragma: no cover - installer creates the venv
    raise SystemExit(
        "FastAPI is required. Install the retronas-api module or pip install fastapi uvicorn"
    ) from exc


API_PREFIX = "/api/v1"


class ConfigSetBody(BaseModel):
    key: str
    value: str


class AiSetBody(BaseModel):
    values: dict[str, str]


class TokenCreateBody(BaseModel):
    name: str = "device"


class PairBody(BaseModel):
    pair_token: str
    name: str = "phone"


class RunBody(BaseModel):
    menu: str
    index: str
    fields: dict[str, str] = Field(default_factory=dict)
    confirm: str = ""


class JobHub:
    def __init__(self) -> None:
        self.jobs: dict[str, dict[str, Any]] = {}
        self.lock = asyncio.Lock()

    async def start(self, helper: Any, kind: str, args: list[str]) -> str:
        async with self.lock:
            running = [job for job in self.jobs.values() if job["status"] == "running"]
            if running:
                raise HTTPException(status_code=409, detail="another job is already running")
            job_id = uuid.uuid4().hex
            self.jobs[job_id] = {
                "id": job_id,
                "kind": kind,
                "args": args,
                "status": "running",
                "lines": [],
                "waiters": [],
                "code": None,
            }
        asyncio.create_task(self._run(helper, job_id))
        return job_id

    async def _run(self, helper: Any, job_id: str) -> None:
        job = self.jobs[job_id]
        try:
            async for line in helper.stream(job["args"]):
                job["lines"].append(line)
                for waiter in list(job["waiters"]):
                    await waiter.put(line)
                if line.startswith("{") and '"event": "exit"' in line.replace(" ", ""):
                    try:
                        payload = json.loads(line)
                        job["code"] = payload.get("code")
                    except ValueError:
                        pass
        except Exception as exc:  # noqa: BLE001
            msg = f"job failed: {exc}\n"
            job["lines"].append(msg)
            for waiter in list(job["waiters"]):
                await waiter.put(msg)
            job["code"] = 1
        job["status"] = "finished"
        for waiter in list(job["waiters"]):
            await waiter.put(None)

    def snapshot(self, job_id: str) -> dict[str, Any]:
        job = self.jobs.get(job_id)
        if not job:
            raise HTTPException(status_code=404, detail="unknown job")
        return {
            "id": job["id"],
            "kind": job["kind"],
            "status": job["status"],
            "code": job["code"],
            "lines": job["lines"][-400:],
        }


def _bearer(authorization: str | None, token_q: str | None = None) -> str:
    if authorization and authorization.lower().startswith("bearer "):
        return authorization.split(" ", 1)[1].strip()
    return (token_q or "").strip()


def create_app(helper: Any | None = None, hub: JobHub | None = None) -> FastAPI:
    helper = helper or SubprocessHelper()
    hub = hub or JobHub()
    app = FastAPI(
        title="RetroNAS API",
        version="1.0.0",
        description=(
            "Authenticated administration API for RetroNAS. "
            "Wraps the same helper as the Cockpit plugin."
        ),
    )
    app.state.helper = helper
    app.state.hub = hub

    def require_token(
        authorization: str | None = Header(default=None),
        token: str | None = Query(default=None),
    ) -> dict[str, Any]:
        raw = _bearer(authorization, token)
        device = token_store.verify_device_token(raw)
        if not device:
            raise HTTPException(status_code=401, detail="invalid or missing API token")
        return device

    def helper_json(args: list[str]) -> Any:
        try:
            return app.state.helper.run_json(args)
        except HelperCallError as exc:
            raise HTTPException(status_code=400, detail=exc.message) from exc

    def helper_text(args: list[str]) -> dict[str, Any]:
        code, output = app.state.helper.run_text(args)
        if code != 0:
            raise HTTPException(status_code=400, detail=output.strip() or f"exit {code}")
        return {"ok": True, "output": output, "code": code}

    @app.get("/health")
    def health() -> dict[str, Any]:
        return {"ok": True, "service": "retronas-api"}

    @app.get("/openapi.json", include_in_schema=False)
    def openapi_alias() -> JSONResponse:
        return JSONResponse(app.openapi())

    @app.post(f"{API_PREFIX}/pair")
    def pair_device(body: PairBody) -> dict[str, Any]:
        if not token_store.consume_pairing_token(body.pair_token):
            raise HTTPException(status_code=401, detail="invalid or expired pairing token")
        created = token_store.create_device_token(body.name)
        conf = token_store.read_conf()
        return {
            "token": created["token"],
            "device": {k: created[k] for k in ("id", "name", "created", "prefix")},
            "host": token_store.advertise_host(),
            "port": int(conf.get("PORT") or 8743),
            "fingerprint": token_store.cert_fingerprint(conf.get("CERT")),
        }

    @app.get(f"{API_PREFIX}/dashboard")
    def dashboard(_auth: Annotated[dict[str, Any], Depends(require_token)]) -> Any:
        return helper_json(["dashboard"])

    @app.get(f"{API_PREFIX}/catalog")
    def catalog(_auth: Annotated[dict[str, Any], Depends(require_token)]) -> Any:
        return helper_json(["catalog"])

    @app.get(f"{API_PREFIX}/modules")
    def modules(
        _auth: Annotated[dict[str, Any], Depends(require_token)],
        query: str = "",
        category: str = "",
    ) -> Any:
        args = ["modules"]
        if query:
            args.extend(["--query", query])
        if category:
            args.extend(["--category", category])
        return helper_json(args)

    @app.get(f"{API_PREFIX}/modules/{{module}}/menu")
    def module_menu(module: str, _auth: Annotated[dict[str, Any], Depends(require_token)]) -> Any:
        return helper_json(["module-menu", module])

    @app.post(f"{API_PREFIX}/modules/{{module}}/install")
    async def install_module(module: str, _auth: Annotated[dict[str, Any], Depends(require_token)]) -> Any:
        job_id = await hub.start(app.state.helper, "install", ["install", module])
        return {"job_id": job_id, "stream": f"{API_PREFIX}/jobs/{job_id}/stream"}

    @app.post(f"{API_PREFIX}/modules/{{module}}/reinstall")
    async def reinstall_module(module: str, _auth: Annotated[dict[str, Any], Depends(require_token)]) -> Any:
        job_id = await hub.start(app.state.helper, "reinstall", ["reinstall", module])
        return {"job_id": job_id, "stream": f"{API_PREFIX}/jobs/{job_id}/stream"}

    @app.post(f"{API_PREFIX}/modules/{{module}}/remove")
    async def remove_module(module: str, _auth: Annotated[dict[str, Any], Depends(require_token)]) -> Any:
        job_id = await hub.start(app.state.helper, "remove", ["remove", module])
        return {"job_id": job_id, "stream": f"{API_PREFIX}/jobs/{job_id}/stream"}

    @app.get(f"{API_PREFIX}/jobs/{{job_id}}")
    def job_status(job_id: str, _auth: Annotated[dict[str, Any], Depends(require_token)]) -> Any:
        return hub.snapshot(job_id)

    @app.websocket(f"{API_PREFIX}/jobs/{{job_id}}/stream")
    async def job_stream(websocket: WebSocket, job_id: str, token: str | None = None) -> None:
        raw = _bearer(websocket.headers.get("authorization"), token)
        if not token_store.verify_device_token(raw):
            await websocket.close(code=4401)
            return
        job = hub.jobs.get(job_id)
        if not job:
            await websocket.close(code=4404)
            return
        await websocket.accept()
        waiter: asyncio.Queue[str | None] = asyncio.Queue()
        already = list(job["lines"])
        finished = job["status"] == "finished"
        if not finished:
            job["waiters"].append(waiter)
        try:
            for line in already:
                await websocket.send_text(line)
            if finished:
                await websocket.send_text(json.dumps({"event": "done", "code": job["code"]}))
                return
            while True:
                line = await waiter.get()
                if line is None:
                    await websocket.send_text(json.dumps({"event": "done", "code": job["code"]}))
                    break
                await websocket.send_text(line)
        except WebSocketDisconnect:
            return
        finally:
            if waiter in job["waiters"]:
                job["waiters"].remove(waiter)

    @app.get(f"{API_PREFIX}/services")
    def services(_auth: Annotated[dict[str, Any], Depends(require_token)]) -> Any:
        return helper_json(["services"])

    @app.post(f"{API_PREFIX}/services/{{unit}}/{{action}}")
    def service_action(
        unit: str,
        action: str,
        _auth: Annotated[dict[str, Any], Depends(require_token)],
    ) -> Any:
        allowed = {"status", "start", "stop", "restart", "enable", "disable",
                   "enable-start", "disable-stop"}
        if action not in allowed:
            raise HTTPException(status_code=400, detail="unsupported service action")
        if action == "status":
            return helper_text(["service", unit, action])
        return helper_text(["service", unit, action])

    @app.get(f"{API_PREFIX}/services/{{unit}}/journal")
    def journal(
        unit: str,
        _auth: Annotated[dict[str, Any], Depends(require_token)],
        lines: int = 200,
    ) -> Any:
        return helper_text(["journal", unit, "--lines", str(lines)])

    @app.get(f"{API_PREFIX}/config")
    def config_get(_auth: Annotated[dict[str, Any], Depends(require_token)]) -> Any:
        return helper_json(["config-get"])

    @app.put(f"{API_PREFIX}/config")
    def config_set(body: ConfigSetBody, _auth: Annotated[dict[str, Any], Depends(require_token)]) -> Any:
        return helper_text(["config-set", body.key, body.value])

    @app.get(f"{API_PREFIX}/config/ai")
    def ai_get(_auth: Annotated[dict[str, Any], Depends(require_token)]) -> Any:
        return helper_json(["ai-get"])

    @app.put(f"{API_PREFIX}/config/ai")
    def ai_set(body: AiSetBody, _auth: Annotated[dict[str, Any], Depends(require_token)]) -> Any:
        pairs = [f"{key}={value}" for key, value in body.values.items()]
        if not pairs:
            raise HTTPException(status_code=400, detail="no values")
        return helper_text(["ai-set", *pairs])

    @app.get(f"{API_PREFIX}/tools")
    def tools(_auth: Annotated[dict[str, Any], Depends(require_token)]) -> Any:
        return helper_json(["tools"])

    @app.post(f"{API_PREFIX}/tools/run")
    async def tools_run(body: RunBody, _auth: Annotated[dict[str, Any], Depends(require_token)]) -> Any:
        args = ["run", "--menu", body.menu, "--index", body.index]
        if body.confirm:
            args.extend(["--confirm", body.confirm])
        for key, value in body.fields.items():
            args.extend(["--field", f"{key}={value}"])
        job_id = await hub.start(app.state.helper, "run", args)
        return {"job_id": job_id, "stream": f"{API_PREFIX}/jobs/{job_id}/stream"}

    @app.get(f"{API_PREFIX}/updates")
    def updates(_auth: Annotated[dict[str, Any], Depends(require_token)], fetch: bool = False) -> Any:
        args = ["update-check"]
        if fetch:
            args.append("--fetch")
        return helper_json(args)

    @app.post(f"{API_PREFIX}/updates/apply")
    async def updates_apply(_auth: Annotated[dict[str, Any], Depends(require_token)]) -> Any:
        job_id = await hub.start(app.state.helper, "update", ["update"])
        return {"job_id": job_id, "stream": f"{API_PREFIX}/jobs/{job_id}/stream"}

    @app.get(f"{API_PREFIX}/logs")
    def logs(_auth: Annotated[dict[str, Any], Depends(require_token)], name: str = "ansible") -> Any:
        return helper_text(["logs", "--name", name])

    @app.get(f"{API_PREFIX}/menus/{{menu}}")
    def menu(menu: str, _auth: Annotated[dict[str, Any], Depends(require_token)]) -> Any:
        return helper_json(["menu", menu])

    @app.get(f"{API_PREFIX}/docs/{{name}}")
    def docs(name: str, _auth: Annotated[dict[str, Any], Depends(require_token)]) -> PlainTextResponse:
        result = helper_text(["docs", name])
        return PlainTextResponse(result["output"])

    @app.get(f"{API_PREFIX}/tokens")
    def tokens(_auth: Annotated[dict[str, Any], Depends(require_token)]) -> Any:
        return {"tokens": token_store.list_tokens()}

    @app.post(f"{API_PREFIX}/tokens")
    def tokens_create(
        body: TokenCreateBody,
        _auth: Annotated[dict[str, Any], Depends(require_token)],
    ) -> Any:
        return token_store.create_device_token(body.name)

    @app.delete(f"{API_PREFIX}/tokens/{{token_id}}")
    def tokens_revoke(token_id: str, _auth: Annotated[dict[str, Any], Depends(require_token)]) -> Any:
        if not token_store.revoke_token(token_id):
            raise HTTPException(status_code=404, detail="unknown token")
        return {"revoked": token_id}

    @app.get(f"{API_PREFIX}/status")
    def api_status(_auth: Annotated[dict[str, Any], Depends(require_token)]) -> Any:
        return token_store.public_status()

    return app


app = None


def get_app() -> FastAPI:
    global app
    if app is None:
        app = create_app()
    return app


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="RetroNAS API service")
    parser.add_argument("--host", default=None)
    parser.add_argument("--port", type=int, default=None)
    parser.add_argument("--print-openapi", action="store_true")
    args = parser.parse_args(argv)
    application = create_app()
    if args.print_openapi:
        json.dump(application.openapi(), sys.stdout, indent=2)
        sys.stdout.write("\n")
        return 0
    conf = token_store.read_conf()
    host = args.host or conf.get("HOST") or "0.0.0.0"
    port = args.port or int(conf.get("PORT") or 8743)
    tls = conf.get("TLS") not in {"0", "false", "no"}
    cert = conf.get("CERT")
    key = conf.get("KEY")
    import uvicorn
    ssl_kwargs: dict[str, Any] = {}
    if tls:
        if not cert or not Path(cert).is_file() or not key or not Path(key).is_file():
            raise SystemExit("TLS is enabled but the certificate or key is missing")
        ssl_kwargs = {"ssl_certfile": cert, "ssl_keyfile": key}
    uvicorn.run(application, host=host, port=port, **ssl_kwargs)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
