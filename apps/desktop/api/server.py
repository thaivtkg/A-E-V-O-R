import asyncio, ipaddress, io, time, os, threading
import logging
import traceback
from fastapi import FastAPI, Depends, Request, WebSocket, Query, HTTPException
from fastapi.responses import Response, JSONResponse
from fastapi.exceptions import RequestValidationError
from pydantic import BaseModel, Field
from typing import Literal
from PIL import Image
from collections import OrderedDict
import pywintypes
from desktop.usb.files import opened, listing, info, tag, fail, checked
from transfers.http import download
from transfers.uploads import Uploads


class Pair(BaseModel):
    code: str = Field(max_length=100)
    name: str = Field(min_length=1, max_length=80)


def allowed(host):
    return any(
        ipaddress.ip_address(host) in ipaddress.ip_network(net)
        for net in (
            "127.0.0.0/8",
            "192.168.0.0/16",
            "10.0.0.0/8",
            "172.16.0.0/12",
            "169.254.0.0/16",
        )
    )


def bearer(r):
    v = r.headers.get("authorization", "")
    return v[7:] if v.startswith("Bearer ") else ""


def create(state):
    uploads = Uploads(state)
    app = FastAPI(
        docs_url=None, redoc_url=None, openapi_url=None, lifespan=uploads.lifespan
    )
    base = "/api/v1"
    cache = OrderedDict()
    guard = threading.Lock()

    @app.middleware("http")
    async def local(r, call):
        if not allowed(r.client.host):
            return JSONResponse({"detail": "PERMISSION_DENIED"}, 403)
        if r.method == "POST" and (
            not r.headers.get("content-length", "").isdigit()
            or int(r.headers["content-length"]) > 2048
        ):
            return JSONResponse({"detail": "INVALID_BODY"}, 413)
        try:
            return await call(r)
        except Exception as error:
            stack = traceback.extract_tb(error.__traceback__)
            location = " > ".join(
                f"{os.path.basename(frame.filename)}:{frame.name}:{frame.lineno}"
                for frame in stack[-6:]
            )
            logging.error(
                "HTTP %s failed: %s at %s",
                r.url.path.rsplit("/", 1)[-1],
                type(error).__name__,
                location,
            )
            return JSONResponse({"detail": "INTERNAL_ERROR"}, 500)

    @app.exception_handler(RequestValidationError)
    async def validation(r, e):
        return JSONResponse({"detail": "INVALID_REQUEST"}, 422)

    @app.exception_handler(OSError)
    @app.exception_handler(pywintypes.error)
    async def disk(r, e):
        if isinstance(e, FileExistsError):
            return JSONResponse({"detail": "ALREADY_EXISTS"}, 409)
        if getattr(e, "winerror", 0) in (39, 112) or getattr(e, "errno", 0) == 28:
            return JSONResponse({"detail": "INSUFFICIENT_STORAGE"}, 507)
        if getattr(e, "winerror", 0) in (2, 3):
            return JSONResponse({"detail": "FILE_NOT_FOUND"}, 404)
        return JSONResponse({"detail": "PERMISSION_DENIED"}, 403)

    def auth(r: Request):
        t = bearer(r)
        state.authenticate(r.client.host, t)
        return t

    uploads.register(app, base, auth)

    @app.get(base + "/health")
    def health():
        return state.health

    @app.post(base + "/pair")
    def pair(p: Pair, r: Request):
        return dict(token=state.authenticate(r.client.host, code=p.code, name=p.name))

    @app.post(base + "/auth/refresh")
    def refresh(t=Depends(auth)):
        return dict(token=state.db.rotate(t))

    @app.get(base + "/devices")
    def devices(t=Depends(auth)):
        return state.db.devices()

    @app.get(base + "/status")
    def status(t=Depends(auth)):
        return dict(**state.health, paused=state.paused, drives=drives(t))

    @app.get(base + "/drives")
    def drives(t=Depends(auth)):
        return state.drives((state.db.lookup(t) or [None])[0])

    @app.get(base + "/files/search")
    @app.get(base + "/files")
    def files(
        drive: str,
        path: str = "",
        q: str = "",
        sort: Literal["name", "modified", "size"] = "name",
        offset: int = Query(0, ge=0),
        limit: int = Query(100, ge=1, le=300),
        t=Depends(auth),
    ):
        root = state.root(drive)
        result = listing(root, path, q, sort, offset, limit)
        # A successful listing must not depend on an optional second metadata read.
        try:
            modified = os.stat(checked(root, path)).st_mtime_ns
        except OSError:
            state.root(drive)
            return result
        with state.lock:
            state.root(drive)
            if len(state.watched) >= 32:
                state.watched.pop(next(iter(state.watched)))
            state.watched[drive, path] = (
                modified,
                time.monotonic(),
            )
        return result

    @app.get(base + "/files/info")
    def metadata(drive: str, path: str, t=Depends(auth)):
        return info(state.root(drive), path)

    @app.get(base + "/files/download")
    @app.get(base + "/files/stream")
    def stream(r: Request, drive: str, path: str, t=Depends(auth)):
        return download(state, t, drive, path, r)

    @app.get(base + "/files/thumbnail")
    def thumbnail(drive: str, path: str, t=Depends(auth)):
        with guard, opened(state.root(drive), path) as f:
            k = (drive, path, tag(f)[0])
            if k not in cache:
                f.seek(0)
                with Image.open(f, formats=["JPEG", "PNG", "WEBP", "GIF"]) as im:
                    if im.width * im.height > 24000000:
                        fail("IMAGE_TOO_LARGE", 413)
                    im.thumbnail((200, 200))
                    buf = io.BytesIO()
                    im.convert("RGB").save(buf, "JPEG")
                    if len(cache) >= 128:
                        cache.popitem(last=False)
                    cache[k] = buf.getvalue()
            return Response(cache[k], media_type="image/jpeg")

    @app.websocket(base + "/events")
    async def events(ws: WebSocket):
        t = bearer(ws)
        if not allowed(ws.client.host):
            return await ws.close()
        try:
            state.authenticate(ws.client.host, t)
        except HTTPException:
            return await ws.close()
        await ws.accept()
        state.clients += 1
        state.event("server.connected")
        seq = state.serial
        try:
            await ws.send_json(dict(type="server.connected"))
            while state.db.lookup(t):
                with state.lock:
                    batch = [e for e in state.history if e["seq"] > seq]
                for e in batch:
                    await ws.send_json(e)
                    seq = e["seq"]
                try:
                    if (await asyncio.wait_for(ws.receive(), 0.4))[
                        "type"
                    ] == "websocket.disconnect":
                        return
                except asyncio.TimeoutError:
                    continue
            await ws.close(code=4001)
        finally:
            state.clients -= 1
            state.event("server.disconnected")

    return app
