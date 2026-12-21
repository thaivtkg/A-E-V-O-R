import re, mimetypes
from fastapi import HTTPException
from fastapi.responses import StreamingResponse
from desktop.usb.files import opened, tag, fail
from starlette.concurrency import run_in_threadpool
import secrets


def bounds(value, size):
    if value is None:
        return 0, size - 1
    m = re.fullmatch(r"bytes=(\d{0,20})-(\d{0,20})", value)
    if m and any(m.groups()):
        a, b = m.groups()
        start = int(a) if a else max(0, size - int(b))
        end = min(size - 1, int(b)) if a and b else size - 1
        if 0 <= start <= end:
            return start, end
    raise HTTPException(
        416, "INVALID_RANGE", headers={"Content-Range": f"bytes */{size}"}
    )


class Transfer(StreamingResponse):
    async def __call__(self, *args, **kwargs):
        try:
            await super().__call__(*args, **kwargs)
        finally:
            self.finish()


def download(state, t, drive, path, request):
    root = state.root(drive)
    if not state.slots.acquire(False):
        fail("BUSY", 503)
    cm = opened(root, path)
    try:
        f = cm.__enter__()
    except BaseException:
        state.slots.release()
        raise
    key = secrets.token_hex(6)
    done = False

    def finish():
        try:
            cm.__exit__(None, None, None)
        finally:
            state.slots.release()
            with state.lock:
                if state.active.pop(key, None) is not None:
                    state.event(
                        "transfer.completed" if done else "transfer.failed",
                        drive=drive,
                        file=path.rsplit("/", 1)[-1],
                        direction="download",
                    )

    try:
        etag, size = tag(f)
        if request.headers.get("if-match", etag) != etag:
            fail("FILE_CHANGED", 412)
        r = request.headers.get("range")
        if request.headers.get("if-range", etag) != etag:
            r = None
        start, end = bounds(r, size)
        f.seek(start)
        headers = {
            "ETag": etag,
            "Accept-Ranges": "bytes",
            "Content-Length": str(end - start + 1),
            "Cache-Control": "no-store",
            "X-Content-Type-Options": "nosniff",
        }
        if r:
            headers["Content-Range"] = f"bytes {start}-{end}/{size}"

        async def body():
            nonlocal done
            left = end - start + 1
            while left:
                # Headers have already been sent. A truncated stream must close
                # the socket, never append an HTTP error body to the file.
                try:
                    if not state.db.lookup(t) or state.root(drive) != root:
                        raise RuntimeError("TRANSFER_INTERRUPTED")
                    data = await run_in_threadpool(f.read, min(524288, left))
                except (HTTPException, OSError):
                    raise RuntimeError("TRANSFER_INTERRUPTED") from None
                if not data:
                    raise RuntimeError("TRANSFER_INTERRUPTED")
                left -= len(data)
                state.active[key] = (path, end - start + 1 - left, end - start + 1)
                yield data
            done = True

        state.active[key] = (path, 0, end - start + 1)
        state.event(
            "transfer.started",
            drive=drive,
            file=path.rsplit("/", 1)[-1],
            direction="download",
        )
        response = Transfer(
            body(),
            206 if r else 200,
            headers,
            media_type=mimetypes.guess_type(path)[0] or "application/octet-stream",
        )
        response.finish = finish
        return response
    except BaseException:
        finish()
        raise
