"""Thin MCP adapter. No Org logic, storage or permission checks: it only calls the
HTTP API with the same bearer token and surfaces its errors."""

from __future__ import annotations

import os
import time
import uuid
from pathlib import Path
from typing import Any, Callable

import httpx
from mcp.server.mcpserver import MCPServer
from mcp.server.mcpserver.exceptions import ToolError

INSTRUCTIONS = (
    "Tools for the user's Org knowledge base. Everything shared is readable. Notes are the user's own "
    "unless tagged `ai`: never edit them. Task tools only work in files tagged `tasks`; only the user "
    "changes file tags. Write tasks, events and agent notes only through the tools here. Writes report "
    "`saved_on_server`, which is not the same as synced to the user's computers. "
    "Updates need the `revision` from your last read; on `stale_revision` re-read and retry. "
    "If `kb_status` lists conflicts, tell the user."
)


class ApiError(ToolError):
    pass


def make_server(client: httpx.Client | Callable[[], httpx.Client]) -> MCPServer:
    mcp = MCPServer("org-kb", instructions=INSTRUCTIONS)

    def http() -> httpx.Client:
        return client() if callable(client) else client

    def call(method: str, path: str, *, retry: bool = False, **kw) -> Any:
        last: Exception | None = None
        for attempt in range(3 if retry else 1):
            try:
                r = http().request(method, path, **kw)
            except httpx.TransportError as exc:  # same op_id is resent: the API makes it safe
                last = exc
                time.sleep(0.2 * (attempt + 1))
                continue
            if r.status_code >= 400:
                try:
                    detail = r.json().get("error", r.json())
                except ValueError:
                    detail = r.text
                raise ApiError(f"{r.status_code}: {detail}")
            return r.json()
        raise ApiError(f"org-kb API unreachable: {last}")

    def opid(v: str | None) -> str:
        return v or str(uuid.uuid4())

    @mcp.tool()
    def kb_status() -> dict:
        """Sync conflicts (Syncthing conflict copies) and root permissions."""
        return call("GET", "/status")

    @mcp.tool()
    def search_notes(query: str, limit: int = 10) -> dict:
        """Full-text search over human notes, agent notes and task files. Returns snippets with refs and IDs."""
        return call("GET", "/search", params={"q": query, "limit": limit})

    @mcp.tool()
    def read_note(ref: str) -> dict:
        """Read a file (path relative to the vault, e.g. `projects/x.org`) or a section/entry by Org ID.
        Returns text, revision and what agents may edit there."""
        return call("GET", "/read", params={"ref": ref})

    @mcp.tool()
    def list_agenda(status: str | None = None, project: str | None = None, start: str | None = None,
                    end: str | None = None, query: str | None = None, include_archived: bool = False) -> dict:
        """Structured tasks and events. status: comma list (default TODO,PROG). Dates YYYY-MM-DD. project = task file name."""
        return call("GET", "/agenda", params={k: v for k, v in dict(
            status=status, project=project, start=start, end=end, q=query, archived=include_archived or None).items()
            if v is not None})

    @mcp.tool()
    def list_task_files() -> dict:
        """Task files you can add to or refile into: name (`file` argument), title, tags, open entry count."""
        return call("GET", "/taskfiles")

    @mcp.tool()
    def create_task(title: str, file: str = "inbox", scheduled: str | None = None, deadline: str | None = None,
                    tags: list[str] | None = None, body: str | None = None, op_id: str | None = None) -> dict:
        """Add a TODO. Dates: 'YYYY-MM-DD[ HH:MM[-HH:MM]][ +1w]' (local time). `file` is a name from list_task_files (a project or category file); 'inbox' by default."""
        return call("POST", "/entries", retry=True, json=dict(
            op_id=opid(op_id), kind="task", title=title, file=file, scheduled=scheduled,
            deadline=deadline, tags=tags, body=body))

    @mcp.tool()
    def create_event(title: str, when: str, file: str = "inbox", location: str | None = None,
                     tags: list[str] | None = None, body: str | None = None, op_id: str | None = None) -> dict:
        """Add a calendar event. `when`: 'YYYY-MM-DD[ HH:MM[-HH:MM]][ +1w]' in local time (no time zones).
        `location` is stored as the entry's LOCATION property (shown in the calendar)."""
        return call("POST", "/entries", retry=True, json=dict(
            op_id=opid(op_id), kind="event", title=title, file=file, when=when, location=location,
            tags=tags, body=body))

    @mcp.tool()
    def update_entry(entry_id: str, base_revision: str, changes: dict, op_id: str | None = None) -> dict:
        """Change a task/event. `changes` keys: title, status (TODO|PROG|DONE|CANCELED), tags, scheduled, deadline,
        when, location, body_append. Use null to clear scheduled/deadline/location. base_revision comes from list_agenda/read_note."""
        return call("PATCH", f"/entries/{entry_id}", retry=True,
                    json=dict(op_id=opid(op_id), base_revision=base_revision, **changes))

    @mcp.tool()
    def archive_entry(entry_id: str, base_revision: str, op_id: str | None = None) -> dict:
        """Move a task/event to the archive file (still shown in the user's agenda)."""
        return call("POST", f"/entries/{entry_id}/archive", retry=True,
                    json=dict(op_id=opid(op_id), base_revision=base_revision))

    @mcp.tool()
    def refile_entry(entry_id: str, base_revision: str, file: str, op_id: str | None = None) -> dict:
        """Move a task/event (with its children and notes) to another existing task file (a project or category file,
        or 'inbox'). `file` is a name from list_task_files."""
        return call("POST", f"/entries/{entry_id}/refile", retry=True,
                    json=dict(op_id=opid(op_id), base_revision=base_revision, file=file))

    @mcp.tool()
    def create_ai_note(title: str, body: str = "", tags: list[str] | None = None, op_id: str | None = None) -> dict:
        """Create an Org note tagged :ai: in the shared vault. Link to the user's notes with [[id:...]]."""
        return call("POST", "/notes", retry=True, json=dict(op_id=opid(op_id), title=title, body=body, tags=tags))

    @mcp.tool()
    def update_ai_note(ref: str, base_revision: str, content: str | None = None, append: str | None = None,
                       op_id: str | None = None) -> dict:
        """Replace (`content`, full file, keep the top :ID: and file tags) or extend (`append`) a note that is
        tagged `ai`. Other notes are read-only: create a linked ai note instead."""
        return call("PATCH", "/notes", retry=True, params={"ref": ref},
                    json=dict(op_id=opid(op_id), base_revision=base_revision, content=content, append=append))

    return mcp


def main() -> None:
    token = Path(os.environ["ORG_KB_TOKEN_FILE"]).read_text().strip()
    url = os.environ.get("ORG_KB_URL", "http://127.0.0.1:8765")
    client = httpx.Client(base_url=url, headers={"Authorization": f"Bearer {token}"}, timeout=15)
    make_server(client).run("stdio")
