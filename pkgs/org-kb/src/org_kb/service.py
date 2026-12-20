"""Core operations over one shared Org tree. Org files are authoritative; SQLite holds
only a rebuildable search index (index.db) and the retry journal (ops.db).

Permissions are file-level tags, checked live (under the write lock) on every mutation:
- `tasks`: task tools may add, edit, refile and archive entries in the file. Only the user
  adds or removes this tag.
- `ai`: the file's prose may be rewritten by agents. Agents cannot change either tag.
Everything else is read-only."""

from __future__ import annotations

import fcntl
import json
import re
import sqlite3
import threading
import unicodedata
import uuid
from datetime import date, datetime
from pathlib import Path
from typing import Callable

from . import orgfile
from .index import Index
from .orgfile import Entry, OrgDoc, Stamp, Unsupported, sha
from .vault import (AI_TAG, PROTECTED_TAGS, TASKS_TAG, AccessError, NotFound, Vault, atomic_write,
                    file_tags, read_text)

NS = uuid.UUID("6f1b1c0e-5a0e-4d6e-9a43-0e0c0f6a1b11")
SAVED = "saved_on_server"
SAVED_NOTE = ("Saved to the server's Org file. Not yet confirmed synced to the Emacs machines; "
              "Syncthing delivers it when they are online.")

_WEEKDAYS = ("Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun")


class StaleError(Exception):
    def __init__(self, message: str, current: dict | None = None):
        super().__init__(message)
        self.current = current


class ConflictError(Exception):
    pass


class GoneError(Exception):
    pass


def short_name(ref: str) -> str:
    """`projects/20240707184806-life.org` -> `life` (org-roam timestamp prefix dropped)."""
    return re.sub(r"^\d{10,14}-", "", Path(ref).stem)


def slugify(s: str) -> str:
    s = unicodedata.normalize("NFKD", s).encode("ascii", "ignore").decode()
    return re.sub(r"[^a-z0-9]+", "-", s.lower()).strip("-")[:60] or "note"


def _stamp_in(v) -> Stamp | None:
    """API value -> Stamp. Accepts None, 'YYYY-MM-DD[ HH:MM[-HH:MM]][ +1w]' or a dict."""
    if v is None:
        return None
    if isinstance(v, dict):
        return orgfile.make_stamp(v["date"], v.get("start"), v.get("end"), v.get("repeat"))
    m = re.match(r"^(\d{4}-\d{2}-\d{2})(?: (\d{2}:\d{2})(?:-(\d{2}:\d{2}))?)?(?: ([.+]{1,2}\d+[hdwmy]))?$", v.strip())
    if not m:
        raise Unsupported(f"bad date/time {v!r}; use YYYY-MM-DD[ HH:MM[-HH:MM]][ +1w]")
    return orgfile.make_stamp(*m.groups())


def _entry_dict(ref: str, e: Entry) -> dict:
    return {
        "id": e.id,
        "kind": e.kind,
        "title": e.title,
        "status": e.keyword,
        "tags": e.tags,
        "scheduled": e.planning["SCHEDULED"].as_dict() if "SCHEDULED" in e.planning else None,
        "deadline": e.planning["DEADLINE"].as_dict() if "DEADLINE" in e.planning else None,
        "when": ({**e.event.as_dict(), "until": e.event_until} if e.event else None),
        "location": e.props.get("LOCATION"),
        "closed": e.planning["CLOSED"].render() if "CLOSED" in e.planning else None,
        "file": ref,
        "project": short_name(ref),
        "revision": e.revision,
        "line": e.start + 1,
    }


class Service:
    def __init__(self, vault: Vault, state_dir: Path, clock: Callable[[], datetime] = datetime.now,
                 inbox: str = "inbox.org", archive: str = "archive.org"):
        self.vault = vault
        self.clock = clock
        self.inbox, self.archive = inbox, archive
        state_dir.mkdir(parents=True, exist_ok=True)
        self.index = Index(state_dir / "index.db", vault)
        self._ops = sqlite3.connect(state_dir / "ops.db", check_same_thread=False)
        self._ops.execute(
            "CREATE TABLE IF NOT EXISTS ops(op_id TEXT PRIMARY KEY, kind TEXT, hash TEXT, state TEXT, "
            "plan TEXT, response TEXT, created TEXT)"
        )
        self._ops.commit()
        self._tlock = threading.RLock()
        self._lockfile = open(state_dir / "write.lock", "a+")
        self.crash_hook: Callable[[str], None] | None = None  # tests only

    # ------------------------------------------------------------ locking
    def _locked(self):
        svc = self

        class _L:
            def __enter__(s):
                svc._tlock.acquire()
                fcntl.flock(svc._lockfile, fcntl.LOCK_EX)

            def __exit__(s, *a):
                fcntl.flock(svc._lockfile, fcntl.LOCK_UN)
                svc._tlock.release()

        return _L()

    # --------------------------------------------------------- permissions
    def _live(self, ref: str) -> tuple[Path, str | None]:
        p = self.vault.resolve(ref)
        return p, (read_text(p) if p.is_file() else None)

    def _require(self, ref: str, text: str | None, tag: str) -> None:
        if text is None or tag not in file_tags(text):
            what = {TASKS_TAG: "task entries may only be changed in files tagged `tasks`",
                    AI_TAG: "agents may only edit the prose of notes tagged `ai`"}[tag]
            raise AccessError(f"{ref}: {what}. Only the user changes file tags; "
                              "create a linked ai note or ask the user.")

    def _is_archive(self, ref: str) -> bool:
        return ref == self.archive

    # --------------------------------------------------------------- reads
    def _warn(self, resp: dict) -> dict:
        """Attach unresolved Syncthing conflicts so every reply reminds the caller (and user)."""
        found = self.vault.conflicts()
        if found:
            resp["sync_conflicts"] = [c["conflict_copy"] for c in found]
            resp["sync_conflicts_note"] = ("Syncthing set aside a conflicting copy of these files. Edits in the copy "
                                           "are missing from the agenda until the user merges them. Tell the user.")
        return resp

    def status(self) -> dict:
        self.index.refresh()
        return {
            "rules": {"read": "everything shared", "task tools": "files tagged `tasks`",
                      "prose edits": "notes tagged `ai`", "tags": "only the user changes file tags"},
            "inbox": self.inbox, "archive": self.archive,
            "conflicts": self.vault.conflicts(),
            "note": "Conflict copies are left by Syncthing when a file changed on two machines. "
                    "Tell the user if any are listed.",
        }

    def search(self, query: str, limit: int = 10) -> list[dict]:
        return self.index.search(query, limit)

    def _resolve_ref(self, ref: str) -> tuple[str, str | None]:
        """Path (`dir/x.org`) or Org ID -> (file ref, id-or-None)."""
        if ref.endswith(".org"):
            return ref, None
        hits = self.index.find_id(ref)
        if not hits:
            raise NotFound(f"no note or entry with id {ref!r}")
        refs = sorted({h["ref"] for h in hits})
        if len(refs) > 1:
            raise ConflictError(f"id {ref!r} is ambiguous, it appears in: {refs}")
        return refs[0], ref

    def read(self, ref: str) -> dict:
        path_ref, ident = self._resolve_ref(ref)
        p, text = self._live(path_ref)
        if text is None:
            raise NotFound(f"no such file {path_ref!r}")
        tags = file_tags(text)
        out = {"ref": path_ref, "agent_can_edit": {"tasks": TASKS_TAG in tags, "prose": AI_TAG in tags}}
        if ident:
            doc = orgfile.parse(text)
            e = doc.find(ident)
            if e:
                end = orgfile.subtree_end(doc, e)
                out.update(section=True, id=ident, text="\n".join(doc.lines[e.start:end]), revision=e.revision)
                return out
        out.update(section=False, text=text, revision=sha(text))
        return out

    def agenda(self, *, status: list[str] | None = None, project: str | None = None,
               start: str | None = None, end: str | None = None, q: str | None = None,
               archived: bool = False) -> list[dict]:
        wanted = set(status) if status else set(orgfile.OPEN_KEYWORDS)
        lo = date.fromisoformat(start) if start else None
        hi = date.fromisoformat(end) if end else None
        out = []
        for ref in self.index.task_files():
            if self._is_archive(ref) and not archived:
                continue
            if project and project not in (Path(ref).stem, short_name(ref), ref):
                continue
            try:
                doc = orgfile.parse(read_text(self.vault.resolve(ref)))
            except (Unsupported, UnicodeDecodeError, OSError):
                continue
            for e in doc.entries:
                if e.kind is None:
                    continue
                if e.kind == "task" and e.keyword not in wanted:
                    continue
                if q and q.lower() not in e.title.lower():
                    continue
                d = _entry_dict(ref, e)
                if lo or hi:
                    days = [date.fromisoformat(x["date"]) for x in (d["scheduled"], d["deadline"], d["when"]) if x and x["date"]]
                    if not any((not lo or x >= lo) and (not hi or x <= hi) for x in days):
                        continue
                out.append(d)
        key = lambda d: min([x["date"] for x in (d["scheduled"], d["deadline"], d["when"]) if x and x["date"]] or ["9999"])
        return sorted(out, key=key)

    def list_task_files(self) -> list[dict]:
        refs = self.index.task_files()
        stems: dict[str, int] = {}
        for r in refs:
            stems[short_name(r)] = stems.get(short_name(r), 0) + 1
        out = []
        for ref in refs:
            try:
                text = read_text(self.vault.resolve(ref))
                doc = orgfile.parse(text)
            except (Unsupported, UnicodeDecodeError, OSError):
                continue
            stem = short_name(ref)
            open_ = sum(1 for e in doc.entries if e.kind == "event" or e.keyword in orgfile.OPEN_KEYWORDS)
            out.append({"file": stem if stems[stem] == 1 else ref, "ref": ref, "title": doc.title,
                        "tags": sorted(file_tags(text)), "open_entries": open_,
                        "inbox": ref == self.inbox, "archive": self._is_archive(ref)})
        return out

    # ------------------------------------------------------------- op core
    def _mutate(self, op_id: str, kind: str, params: dict, plan, apply, recover) -> dict:
        if not op_id or len(op_id) > 128:
            raise Unsupported("op_id is required (1-128 chars); reuse it when retrying")
        h = sha(json.dumps([kind, params], sort_keys=True, default=str), 32)
        with self._locked():
            row = self._ops.execute("SELECT hash, state, plan, response FROM ops WHERE op_id=?", (op_id,)).fetchone()
            if row:
                if row[0] != h:
                    raise ConflictError("op_id was already used for a different request")
                if row[1] == "done":
                    return {**json.loads(row[3]), "replayed": True}
                resp = recover(json.loads(row[2]))
            else:
                pl = plan()
                self._ops.execute(
                    "INSERT INTO ops VALUES(?,?,?,?,?,?,?)",
                    (op_id, kind, h, "pending", json.dumps(pl), None, self.clock().isoformat()),
                )
                self._ops.commit()
                try:
                    if self.crash_hook:
                        self.crash_hook("before_apply")
                    resp = apply(pl)
                except (StaleError, ConflictError, Unsupported, AccessError, NotFound, GoneError):
                    # raised before any file was touched: forget the attempt
                    self._ops.execute("DELETE FROM ops WHERE op_id=?", (op_id,))
                    self._ops.commit()
                    raise
            if self.crash_hook:
                self.crash_hook("after_apply")
            resp = {"replayed": False, **resp}
            if "sync_conflicts" not in resp:
                self._warn(resp)
            self._ops.execute("UPDATE ops SET state='done', response=? WHERE op_id=?", (json.dumps(resp), op_id))
            self._ops.commit()
            return resp

    # ----------------------------------------------------- task locating
    def _designated(self, ref: str) -> bool:
        return ref in (self.inbox, self.archive)

    def _task_file(self, name: str, *, allow_inbox_create: bool) -> str:
        """User-facing file name -> canonical ref of an existing tasks-tagged file."""
        if name in ("archive", self.archive, short_name(self.archive)):
            raise Unsupported("the archive is not a destination; use the archive tool")
        if name in ("inbox", self.inbox):
            ref = self.inbox
        elif name.endswith(".org") or "/" in name:
            ref = name
        else:
            matches = [r for r in self.index.task_files() if name in (Path(r).stem, short_name(r))]
            if not matches:
                raise NotFound(f"no task file named {name!r}; see list_task_files")
            if len(matches) > 1:
                raise ConflictError(f"{name!r} is ambiguous, use one of: {matches}")
            ref = matches[0]
        if self._is_archive(ref):
            raise Unsupported("the archive is not a destination; use the archive tool")
        p, text = self._live(ref)
        if text is None:
            if ref == self.inbox and allow_inbox_create:
                return ref
            raise NotFound(f"task file {ref!r} does not exist; the user creates task files")
        self._require(ref, text, TASKS_TAG)
        return ref

    def _locate(self, entry_id: str) -> tuple[str, Path, OrgDoc, Entry]:
        refs = sorted({h["ref"] for h in self.index.find_id(entry_id)})
        found = []
        for ref in refs:
            p, text = self._live(ref)
            if text is None:
                continue
            doc = orgfile.parse(text)
            e = doc.find(entry_id)
            if e:
                found.append((ref, p, text, doc, e))
        if not found:
            raise NotFound(f"no task or event with id {entry_id!r}")
        if len(found) > 1:
            raise ConflictError(f"id {entry_id!r} is ambiguous, it appears in: {[f[0] for f in found]}")
        ref, p, text, doc, e = found[0]
        self._require(ref, text, TASKS_TAG)
        return ref, p, doc, e

    @staticmethod
    def _file_header(title: str) -> str:
        return f":PROPERTIES:\n:ID:       {uuid.uuid4()}\n:END:\n#+title: {title}\n#+filetags: :tasks:\n"

    def _append_lines(self, p: Path, lines: list[str], header_title: str) -> None:
        text = read_text(p) if p.exists() else self._file_header(header_title)
        if text and not text.endswith("\n"):
            text += "\n"
        atomic_write(p, text + "\n".join(lines) + "\n")

    def _response(self, ref: str, entry_id: str, **extra) -> dict:
        doc = orgfile.parse(read_text(self.vault.resolve(ref)))
        e = doc.find(entry_id)
        out = {"status": SAVED, "note": SAVED_NOTE}
        out.update(extra)
        if e:
            out["entry"] = _entry_dict(ref, e)
            out["id"], out["revision"] = e.id, e.revision
        return out

    # --------------------------------------------------------- task writes
    def create_entry(self, *, op_id: str, kind: str = "task", title: str, file: str = "inbox",
                     status: str = "TODO", scheduled=None, deadline=None, when=None, location: str | None = None,
                     tags: list[str] | None = None, body: str | None = None) -> dict:
        params = dict(kind=kind, title=title, file=file, status=status, scheduled=scheduled,
                      deadline=deadline, when=when, location=location, tags=tags, body=body)

        def plan():
            if kind not in ("task", "event"):
                raise Unsupported("kind must be 'task' or 'event'")
            ref = self._task_file(file, allow_inbox_create=True)
            sched, dl, wh = _stamp_in(scheduled), _stamp_in(deadline), _stamp_in(when)
            if kind == "event":
                if not wh:
                    raise Unsupported("events need `when`")
                if sched or dl or status != "TODO":
                    raise Unsupported("events use `when` only (no status/scheduled/deadline)")
                keyword = None
            else:
                if wh:
                    raise Unsupported("tasks use scheduled/deadline, not `when`")
                if status not in orgfile.KEYWORDS:
                    raise Unsupported(f"unknown status {status!r}")
                keyword = status
            eid = str(uuid.uuid5(NS, op_id))
            lines = orgfile.new_entry_lines(
                entry_id=eid, title=title, keyword=keyword, tags=tags or [], scheduled=sched,
                deadline=dl, when=wh, body=body, location=location,
                created=self.clock().strftime("[%Y-%m-%d %a %H:%M]"),
            )
            orgfile.parse("\n".join(lines))  # must round-trip
            return {"ref": ref, "id": eid, "lines": lines, "file_title": short_name(ref).replace("-", " ").title()}

        def apply(pl):
            p, text = self._live(pl["ref"])
            if text is not None:
                self._require(pl["ref"], text, TASKS_TAG)
                if orgfile.parse(text).find(pl["id"]):
                    return self._response(pl["ref"], pl["id"])
            elif pl["ref"] != self.inbox:
                raise NotFound(f"task file {pl['ref']!r} no longer exists")
            self._append_lines(p, pl["lines"], pl["file_title"])
            return self._response(pl["ref"], pl["id"])

        return self._mutate(op_id, "create_entry", params, plan, apply, apply)

    def update_entry(self, *, op_id: str, entry_id: str, base_revision: str, changes: dict) -> dict:
        params = dict(entry_id=entry_id, base_revision=base_revision, changes=changes)

        def decode(ch: dict) -> dict:
            out = dict(ch)
            for k in ("scheduled", "deadline", "when"):
                if k in out:
                    out[k] = _stamp_in(out[k])
            return out

        def plan():
            ref, p, doc, e = self._locate(entry_id)
            if self._is_archive(ref):
                raise GoneError("entry is archived and cannot be updated")
            if e.revision != base_revision:
                raise StaleError("entry changed since you read it", _entry_dict(ref, e))
            if not changes:
                raise Unsupported("no changes given")
            unknown = set(changes) - {"title", "status", "tags", "scheduled", "deadline", "when",
                                      "location", "body_append"}
            if unknown:
                raise Unsupported(f"unsupported fields: {sorted(unknown)}")
            new_text = orgfile.apply_update(doc, e, decode(changes), self.clock())
            new_e = orgfile.parse(new_text).find(entry_id)
            assert new_e is not None
            return {"ref": ref, "id": entry_id, "base_rev": e.revision, "new_rev": new_e.revision,
                    "changes": changes}

        def apply(pl):
            p, text = self._live(pl["ref"])
            self._require(pl["ref"], text, TASKS_TAG)
            doc = orgfile.parse(text)
            e = doc.find(pl["id"])
            if e is None:
                raise StaleError("entry disappeared before it could be saved")
            if e.revision != pl["base_rev"]:
                raise StaleError("entry changed while saving", _entry_dict(pl["ref"], e))
            atomic_write(p, orgfile.apply_update(doc, e, decode(pl["changes"]), self.clock()))
            return self._response(pl["ref"], pl["id"])

        def recover(pl):
            # Crash between the Org write and the journal update. Never replay over newer edits.
            try:
                ref, p, doc, e = self._locate(pl["id"])
            except NotFound:
                return {"status": "superseded", "note": "Entry no longer exists; update was not replayed."}
            if e.revision == pl["new_rev"]:
                return self._response(ref, pl["id"])
            if e.revision == pl["base_rev"]:
                return apply(pl)
            return {"status": "superseded", "entry": _entry_dict(ref, e),
                    "note": "Entry changed after this update was attempted; it was not replayed. Re-read and retry."}

        return self._mutate(op_id, "update_entry", params, plan, apply, recover)

    def archive_entry(self, *, op_id: str, entry_id: str, base_revision: str) -> dict:
        params = dict(entry_id=entry_id, base_revision=base_revision)

        def plan():
            ref, p, doc, e = self._locate(entry_id)
            if self._is_archive(ref):
                raise GoneError("entry is already archived")
            if e.revision != base_revision:
                raise StaleError("entry changed since you read it", _entry_dict(ref, e))
            return {"ref": ref, "id": entry_id}

        def apply(pl):
            return self._move(pl, self.archive, "Archive", archive=True)

        return self._mutate(op_id, "archive_entry", params, plan, apply, apply)

    def refile_entry(self, *, op_id: str, entry_id: str, base_revision: str, file: str) -> dict:
        """Move an entry (with children and notes) to the end of another task file."""
        params = dict(entry_id=entry_id, base_revision=base_revision, file=file)

        def plan():
            dst_ref = self._task_file(file, allow_inbox_create=True)
            ref, p, doc, e = self._locate(entry_id)
            if self._is_archive(ref):
                raise GoneError("entry is archived and cannot be refiled")
            if ref == dst_ref:
                raise Unsupported("entry is already in that file")
            if e.revision != base_revision:
                raise StaleError("entry changed since you read it", _entry_dict(ref, e))
            return {"ref": ref, "id": entry_id, "dst": dst_ref, "title": short_name(dst_ref).replace("-", " ").title()}

        def apply(pl):
            return self._move(pl, pl["dst"], pl["title"], archive=False)

        return self._mutate(op_id, "refile_entry", params, plan, apply, apply)

    def _move(self, pl: dict, dst_ref: str, dst_title: str, *, archive: bool) -> dict:
        """Idempotent two-step move: copy to destination, then remove from source.

        Both files' `tasks` tags are checked live first. Safe to re-run after a crash at
        any point (an entry that is in both files is simply removed from the source)."""
        src_ref = pl["ref"]
        src, src_text = self._live(src_ref)
        dst, dst_text = self._live(dst_ref)
        src_doc = orgfile.parse(src_text) if src_text is not None else None
        se = src_doc.find(pl["id"]) if src_doc else None
        if se is not None:
            self._require(src_ref, src_text, TASKS_TAG)
        if dst_text is not None:
            self._require(dst_ref, dst_text, TASKS_TAG)
        elif not self._designated(dst_ref):
            raise NotFound(f"task file {dst_ref!r} does not exist")
        dst_doc = orgfile.parse(dst_text) if dst_text is not None else None
        if not (dst_doc and dst_doc.find(pl["id"])):
            if se is None:
                raise NotFound("entry is gone")
            end = orgfile.subtree_end(src_doc, se)
            lines = list(src_doc.lines[se.start:end])
            if archive and se.props_range:
                b = se.props_range[1] - se.start
                lines[b:b] = [f":ARCHIVE_TIME: {self.clock().strftime('%Y-%m-%d %a %H:%M')}",
                              f":ARCHIVE_FILE: {src_ref}"]
            if not archive and se.level != 1:
                delta = 1 - se.level  # refiled entries become top-level, like org-refile
                for sub in [x for x in src_doc.entries if se.start <= x.start < end]:
                    i = sub.start - se.start
                    lines[i] = "*" * max(1, sub.level + delta) + lines[i][sub.level:]
            self._append_lines(dst, lines, dst_title)
            if self.crash_hook:
                self.crash_hook("between_archive_steps")
        if se is not None:
            end = orgfile.subtree_end(src_doc, se)
            del src_doc.lines[se.start:end]
            atomic_write(src, src_doc.text())
        return self._response(dst_ref, pl["id"])

    # --------------------------------------------------------- note writes
    def create_note(self, *, op_id: str, title: str, body: str = "", tags: list[str] | None = None) -> dict:
        params = dict(title=title, body=body, tags=tags)

        def plan():
            t = orgfile.clean_title(title)
            extra = [x for x in orgfile.clean_tags(tags) if x.lower() not in PROTECTED_TAGS]
            tg = [AI_TAG] + extra
            nid = str(uuid.uuid5(NS, op_id))
            now = self.clock()  # single reading for filename and header dates
            stamp = now.strftime("%Y%m%d%H%M%S")
            # Emacs %u: inactive date-only timestamp (no time), as in the org-roam capture template.
            day = f"[{now:%Y-%m-%d} {_WEEKDAYS[now.weekday()]}]"
            name, n = f"{stamp}-{slugify(t)}", 1
            while (self.vault.base / f"{name}.org").exists():
                n += 1
                name = f"{stamp}-{slugify(t)}-{n}"
            content = (f":PROPERTIES:\n:ID:       {nid}\n:END:\n#+title: {t}\n"
                       f"#+date: {day}\n#+hugo_section: notes\n#+hugo_lastmod: {day}\n#+hugo_tags: noexport\n"
                       f"#+filetags: :{':'.join(tg)}:\n")
            if body:
                content += "\n" + body.rstrip("\n") + "\n"
            orgfile.parse(content)
            return {"ref": f"{name}.org", "id": nid, "content": content}

        def apply(pl):
            p, text = self._live(pl["ref"])
            if text is not None:
                if orgfile.parse(text).file_id != pl["id"]:
                    raise ConflictError("note file name collision")
            else:
                atomic_write(p, pl["content"])
                text = pl["content"]
            return {"status": SAVED, "note": SAVED_NOTE, "ref": pl["ref"], "id": pl["id"], "revision": sha(text)}

        return self._mutate(op_id, "create_note", params, plan, apply, apply)

    def update_note(self, *, op_id: str, ref: str, base_revision: str,
                    content: str | None = None, append: str | None = None) -> dict:
        params = dict(ref=ref, base_revision=base_revision, content=content, append=append)

        def plan():
            if (content is None) == (append is None):
                raise Unsupported("give exactly one of `content` or `append`")
            path_ref, _ = self._resolve_ref(ref)
            p, old = self._live(path_ref)
            if old is None:
                raise NotFound(f"no such note {path_ref!r}")
            self._require(path_ref, old, AI_TAG)
            if sha(old) != base_revision:
                raise StaleError("note changed since you read it", {"ref": path_ref, "revision": sha(old)})
            new = content if content is not None else old.rstrip("\n") + "\n" + append.rstrip("\n") + "\n"
            if not new.endswith("\n"):
                new += "\n"
            old_doc, new_doc = orgfile.parse(old), orgfile.parse(new)
            if not old_doc.file_id or new_doc.file_id != old_doc.file_id:
                raise Unsupported("the note's top-level :ID: property must be kept")
            if file_tags(new) & PROTECTED_TAGS != file_tags(old) & PROTECTED_TAGS:
                raise Unsupported("the `ai` and `tasks` file tags cannot be changed by agents")
            return {"ref": path_ref, "base_rev": sha(old), "new_rev": sha(new), "new": new}

        def apply(pl):
            p, text = self._live(pl["ref"])
            self._require(pl["ref"], text, AI_TAG)
            if sha(text) != pl["base_rev"]:
                raise StaleError("note changed while saving", {"ref": pl["ref"], "revision": sha(text)})
            atomic_write(p, pl["new"])
            return {"status": SAVED, "note": SAVED_NOTE, "ref": pl["ref"], "revision": pl["new_rev"]}

        def recover(pl):
            p, text = self._live(pl["ref"])
            cur = sha(text or "")
            if cur == pl["new_rev"]:
                return {"status": SAVED, "note": SAVED_NOTE, "ref": pl["ref"], "revision": cur}
            if cur == pl["base_rev"]:
                return apply(pl)
            return {"status": "superseded", "ref": pl["ref"], "revision": cur,
                    "note": "Note changed after this update was attempted; it was not replayed."}

        return self._mutate(op_id, "update_note", params, plan, apply, recover)
