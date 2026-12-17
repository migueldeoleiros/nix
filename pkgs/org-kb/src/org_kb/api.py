"""HTTP API. Binds to loopback by default; one bearer token; no CORS."""

from __future__ import annotations

import hmac
import os
from pathlib import Path
from typing import Literal, Optional

from fastapi import Depends, FastAPI, Header, HTTPException, Request
from fastapi.responses import JSONResponse
from pydantic import BaseModel, ConfigDict

from .orgfile import Unsupported
from .service import ConflictError, GoneError, Service, StaleError
from .vault import AccessError, NotFound, Vault

Stampish = Optional[str | dict]


class NewEntry(BaseModel):
    model_config = ConfigDict(extra="forbid")
    op_id: str
    kind: Literal["task", "event"] = "task"
    title: str
    file: str = "inbox"
    status: str = "TODO"
    scheduled: Stampish = None
    deadline: Stampish = None
    when: Stampish = None
    location: Optional[str] = None
    tags: Optional[list[str]] = None
    body: Optional[str] = None


class EntryPatch(BaseModel):
    model_config = ConfigDict(extra="forbid")
    op_id: str
    base_revision: str
    title: Optional[str] = None
    status: Optional[str] = None
    tags: Optional[list[str]] = None
    scheduled: Stampish = None
    deadline: Stampish = None
    when: Stampish = None
    location: Optional[str] = None
    body_append: Optional[str] = None


class Archive(BaseModel):
    model_config = ConfigDict(extra="forbid")
    op_id: str
    base_revision: str


class Refile(BaseModel):
    model_config = ConfigDict(extra="forbid")
    op_id: str
    base_revision: str
    file: str


class NewNote(BaseModel):
    model_config = ConfigDict(extra="forbid")
    op_id: str
    title: str
    body: str = ""
    tags: Optional[list[str]] = None


class NotePatch(BaseModel):
    model_config = ConfigDict(extra="forbid")
    op_id: str
    base_revision: str
    content: Optional[str] = None
    append: Optional[str] = None


def create_app(service: Service, token: str) -> FastAPI:
    app = FastAPI(title="org-kb", docs_url=None, redoc_url=None, openapi_url=None)

    def auth(authorization: str = Header(default="")) -> None:
        sent = authorization.removeprefix("Bearer ").strip()
        if not token or not hmac.compare_digest(sent.encode(), token.encode()):
            raise HTTPException(401, "bad or missing bearer token")

    def err(status: int, code: str, message: str, **extra) -> JSONResponse:
        return JSONResponse({"error": {"code": code, "message": message, **extra}}, status_code=status)

    @app.exception_handler(HTTPException)
    async def _http(_: Request, e: HTTPException):
        return err(e.status_code, "unauthorized" if e.status_code == 401 else "error", str(e.detail))

    @app.exception_handler(AccessError)
    async def _access(_: Request, e: AccessError):
        return err(403, "forbidden", str(e))

    @app.exception_handler(NotFound)
    async def _nf(_: Request, e: NotFound):
        return err(404, "not_found", str(e))

    @app.exception_handler(StaleError)
    async def _stale(_: Request, e: StaleError):
        return err(409, "stale_revision", str(e), current=e.current)

    @app.exception_handler(ConflictError)
    async def _conflict(_: Request, e: ConflictError):
        return err(409, "conflict", str(e))

    @app.exception_handler(GoneError)
    async def _gone(_: Request, e: GoneError):
        return err(410, "gone", str(e))

    @app.exception_handler(Unsupported)
    async def _unsupported(_: Request, e: Unsupported):
        return err(422, "unsupported", str(e))

    @app.exception_handler(ValueError)
    async def _value(_: Request, e: ValueError):
        return err(422, "invalid", str(e))

    @app.get("/healthz")
    def healthz():
        return {"ok": True}

    @app.get("/status", dependencies=[Depends(auth)])
    def status():
        return service.status()

    @app.get("/search", dependencies=[Depends(auth)])
    def search(q: str, limit: int = 10):
        return service._warn({"results": service.search(q, limit)})

    @app.get("/read", dependencies=[Depends(auth)])
    def read(ref: str):
        return service.read(ref)

    @app.get("/agenda", dependencies=[Depends(auth)])
    def agenda(status: Optional[str] = None, project: Optional[str] = None, start: Optional[str] = None,
               end: Optional[str] = None, q: Optional[str] = None, archived: bool = False):
        st = [s for s in status.split(",") if s] if status else None
        return service._warn({"entries": service.agenda(status=st, project=project, start=start, end=end, q=q, archived=archived)})

    @app.post("/entries", dependencies=[Depends(auth)])
    def create_entry(body: NewEntry):
        return service.create_entry(**body.model_dump())

    @app.patch("/entries/{entry_id}", dependencies=[Depends(auth)])
    def update_entry(entry_id: str, body: EntryPatch):
        d = body.model_dump()
        changes = {k: d[k] for k in body.model_fields_set
                   if k not in ("op_id", "base_revision")}
        return service.update_entry(op_id=body.op_id, entry_id=entry_id,
                                    base_revision=body.base_revision, changes=changes)

    @app.post("/entries/{entry_id}/archive", dependencies=[Depends(auth)])
    def archive_entry(entry_id: str, body: Archive):
        return service.archive_entry(op_id=body.op_id, entry_id=entry_id, base_revision=body.base_revision)

    @app.post("/entries/{entry_id}/refile", dependencies=[Depends(auth)])
    def refile_entry(entry_id: str, body: Refile):
        return service.refile_entry(op_id=body.op_id, entry_id=entry_id,
                                    base_revision=body.base_revision, file=body.file)

    @app.get("/taskfiles", dependencies=[Depends(auth)])
    def taskfiles():
        return {"files": service.list_task_files()}

    @app.post("/notes", dependencies=[Depends(auth)])
    def create_note(body: NewNote):
        return service.create_note(**body.model_dump())

    @app.patch("/notes", dependencies=[Depends(auth)])
    def update_note(ref: str, body: NotePatch):
        return service.update_note(op_id=body.op_id, ref=ref, base_revision=body.base_revision,
                                   content=body.content, append=body.append)

    return app


def app_from_env() -> FastAPI:
    token = Path(os.environ["ORG_KB_TOKEN_FILE"]).read_text().strip()
    vault = Vault(Path(os.environ["ORG_KB_ROOT"]))
    service = Service(vault, Path(os.environ["ORG_KB_STATE"]),
                      inbox=os.environ.get("ORG_KB_INBOX", "inbox.org"),
                      archive=os.environ.get("ORG_KB_ARCHIVE", "archive.org"))
    return create_app(service, token)


def main() -> None:
    import uvicorn

    uvicorn.run(
        app_from_env(),
        host=os.environ.get("ORG_KB_HOST", "127.0.0.1"),
        port=int(os.environ.get("ORG_KB_PORT", "8765")),
        log_level="info",
    )
