"""Bounded, device-owned uploads to approved removable volumes only."""

import asyncio
import hashlib
import logging
import msvcrt
import os
import secrets
import shutil
import time
from contextlib import ExitStack, contextmanager, asynccontextmanager
from threading import RLock
import win32file

from fastapi import Depends, Request
from fastapi.concurrency import run_in_threadpool
from pydantic import BaseModel, Field

from desktop.usb.files import fail, opened, safe

CHUNK = 1024 * 1024


def exclusive_temp(path):
    # CREATE_NEW, no sharing. Other writers cannot change the bytes being hashed.
    handle = win32file.CreateFile(path, 0x40000000, 0, None, 1, 0x00200000, None)
    try:
        if win32file.GetFinalPathNameByHandle(handle, 1) != path:
            fail("INVALID_PATH")
        fd = msvcrt.open_osfhandle(handle.Detach(), os.O_BINARY | os.O_WRONLY)
        return os.fdopen(fd, "wb", buffering=0)
    finally:
        if handle:
            handle.Close()


class Target(BaseModel):
    drive: str = Field(min_length=1, max_length=64)
    path: str = Field(default="", max_length=900)
    name: str = Field(min_length=1, max_length=255)


class Start(Target):
    size: int = Field(ge=0, le=2**63 - 1)


class Finish(BaseModel):
    sha256: str = Field(pattern=r"^[a-f0-9]{64}$")


@contextmanager
def destination(root, spec):
    if not safe(spec.name) or any(ord(c) < 32 for c in spec.name):
        fail("INVALID_PATH")
    # Keep every ancestor open without FILE_SHARE_DELETE during path operations.
    with ExitStack() as locks:
        folder = locks.enter_context(opened(root, "", True))
        if spec.path:
            parts = spec.path.split("/")
            if len(parts) > 64 or not all(map(safe, parts)):
                fail("INVALID_PATH")
            for i in range(len(parts)):
                folder = locks.enter_context(
                    opened(root, "/".join(parts[: i + 1]), True)
                )
        target = os.path.join(folder, spec.name)
        if os.path.lexists(target):
            fail("ALREADY_EXISTS", 409)
        yield target


class Uploads:
    def __init__(self, state):
        self.state = state
        self.jobs = {}
        self.lock = RLock()

    def access(self, token, drive):
        row = self.state.db.lookup(token)
        if not row:
            fail("AUTHENTICATION_REQUIRED", 401)
        root = self.state.root(drive)
        if not self.state.writable(drive, row[0]):
            fail("WRITE_DENIED", 403)
        return root, row[0]

    def folder(self, spec, token):
        root, _ = self.access(token, spec.drive)
        with destination(root, spec) as target:
            os.mkdir(target)
        self.state.event("files.changed", drive=spec.drive)
        return {"created": True}

    def start(self, spec, token):
        with self.lock:
            root, owner = self.access(token, spec.drive)
            if len(self.jobs) >= 4:
                fail("BUSY", 503)
            if (
                self.state.volumes.get(spec.drive, {}).get("fs", "").upper()
                in ("FAT", "FAT32")
                and spec.size >= 2**32
            ):
                fail("FILE_TOO_LARGE", 413)
            key = secrets.token_hex(16)
            with destination(root, spec) as target:
                reserved = sum(
                    j["spec"].size - j["offset"]
                    for j in self.jobs.values()
                    if j["root"] == root
                )
                if (
                    spec.size + reserved
                    > shutil.disk_usage(os.path.dirname(target)).free
                ):
                    fail("INSUFFICIENT_STORAGE", 507)
                temp = os.path.join(os.path.dirname(target), ".aevor-" + key + ".part")
                stream = exclusive_temp(temp)
            self.jobs[key] = dict(
                spec=spec,
                root=root,
                owner=owner,
                stream=stream,
                temp=temp,
                offset=0,
                digest=hashlib.sha256(),
                touched=time.monotonic(),
                identity=os.fstat(stream.fileno()).st_ino,
            )
            self.state.active[key] = ("↑ " + spec.name, 0, spec.size)
            self.state.event(
                "transfer.started",
                drive=spec.drive,
                file=spec.name,
                direction="upload",
            )
            return dict(id=key, offset=0, chunk=CHUNK)

    def job(self, key, token):
        job = self.jobs.get(key)
        if not job or self.state.db.lookup(token) != (job["owner"],):
            fail("UPLOAD_NOT_FOUND", 404)
        root, _ = self.access(token, job["spec"].drive)
        if root != job["root"]:
            fail("USB_NOT_CONNECTED", 404)
        job["touched"] = time.monotonic()
        return job

    def append(self, key, token, offset, data):
        with self.lock:
            j = self.job(key, token)
            spec = j["spec"]
            if j["offset"] != offset or offset + len(data) > spec.size:
                fail("INVALID_OFFSET", 409)
            try:
                if j["stream"].write(data) != len(data):
                    fail("TRANSFER_INTERRUPTED", 503)
            except Exception:
                self.drop(key)
                raise
            j["digest"].update(data)
            j["offset"] += len(data)
            self.state.active[key] = ("↑ " + spec.name, j["offset"], spec.size)
            return dict(offset=j["offset"])

    def complete(self, key, token, digest):
        with self.lock:
            j = self.job(key, token)
            spec = j["spec"]
            success = False
            try:
                if j["offset"] != spec.size or j["digest"].hexdigest() != digest:
                    fail("CHECKSUM_MISMATCH", 409)
                with destination(j["root"], spec) as target:
                    os.fsync(j["stream"].fileno())
                    j["stream"].close()
                    stat = os.lstat(j["temp"])
                    if (
                        stat.st_ino != j["identity"]
                        or stat.st_size != spec.size
                        or stat.st_file_attributes & 1024
                    ):
                        fail("FILE_CHANGED", 409)
                    self.job(key, token)
                    # Windows rename fails if the destination appeared during transfer.
                    os.rename(j["temp"], target)
                    success = True
                self.state.event("files.changed", drive=spec.drive, file=spec.name)
                return dict(size=spec.size, sha256=digest)
            finally:
                self.drop(key, success)

    def drop(self, key, success=False):
        j = self.jobs.pop(key)
        self.state.active.pop(key, None)
        spec = j["spec"]
        self.state.event(
            "transfer.completed" if success else "transfer.failed",
            drive=spec.drive,
            file=spec.name,
            direction="upload",
        )
        if success:
            return
        try:
            j["stream"].close()
            if self.state.volumes.get(spec.drive, {}).get("root") == j["root"]:
                with opened(j["root"], spec.path, True):
                    if os.lstat(j["temp"]).st_ino == j["identity"]:
                        os.unlink(j["temp"])
        except Exception as exc:
            logging.warning("Temporary upload unavailable: %s", type(exc).__name__)

    def sweep(self, shutdown=False):
        with self.lock:
            for key, j in list(self.jobs.items()):
                drive = j["spec"].drive
                if (
                    shutdown
                    or time.monotonic() - j["touched"] > 180
                    or not self.state.writable(drive, j["owner"])
                ):
                    self.drop(key)

    @asynccontextmanager
    async def lifespan(self, app):
        async def monitor():
            while True:
                await asyncio.sleep(2)
                if self.jobs:
                    await run_in_threadpool(self.sweep)

        task = asyncio.create_task(monitor())
        try:
            yield
        finally:
            task.cancel()
            await asyncio.gather(task, return_exceptions=True)
            await run_in_threadpool(self.sweep, True)

    def register(self, app, base, auth):
        route = base + "/uploads/{key}"

        @app.post(base + "/folders")
        def folder(spec: Target, token=Depends(auth)):
            return self.folder(spec, token)

        @app.post(base + "/uploads")
        def start(spec: Start, token=Depends(auth)):
            return self.start(spec, token)

        @app.get(route)
        def status(key: str, token=Depends(auth)):
            with self.lock:
                return dict(offset=self.job(key, token)["offset"])

        @app.put(route)
        async def chunk(key: str, offset: int, request: Request, token=Depends(auth)):
            length = request.headers.get("content-length", "")
            if not length.isdigit() or not 0 < int(length) <= CHUNK:
                fail("INVALID_LENGTH", 413)
            try:
                data = await asyncio.wait_for(request.body(), 30)
            except asyncio.TimeoutError:
                fail("TRANSFER_INTERRUPTED", 408)
            if len(data) != int(length):
                fail("INVALID_LENGTH")
            return await run_in_threadpool(self.append, key, token, offset, data)

        @app.post(route + "/complete")
        def complete(key: str, result: Finish, token=Depends(auth)):
            return self.complete(key, token, result.sha256)

        @app.delete(route)
        def cancel(key: str, token=Depends(auth)):
            with self.lock:
                self.job(key, token)
                self.drop(key)
                return dict(cancelled=True)
