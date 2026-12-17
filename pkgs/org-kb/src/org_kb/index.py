"""Rebuildable SQLite FTS5 search index over the agent-readable tree."""

from __future__ import annotations

import re
import sqlite3
import threading
from pathlib import Path

from . import orgfile
from .vault import TASKS_TAG, Vault, file_tags, read_text

VERSION = 2
SCHEMA = """
CREATE TABLE IF NOT EXISTS files(
  ref TEXT PRIMARY KEY, mtime_ns INTEGER, size INTEGER, file_id TEXT, title TEXT, tags TEXT);
CREATE VIRTUAL TABLE IF NOT EXISTS sections USING fts5(
  ref UNINDEXED, heading, entry_id UNINDEXED, tags, body, tokenize='unicode61 remove_diacritics 2');
"""


class Index:
    def __init__(self, db_path: Path, vault: Vault):
        self.vault = vault
        self.db_path = db_path
        db_path.parent.mkdir(parents=True, exist_ok=True)
        self._lock = threading.RLock()
        self.db = sqlite3.connect(db_path, check_same_thread=False)
        self.db.row_factory = sqlite3.Row
        if self.db.execute("PRAGMA user_version").fetchone()[0] != VERSION:  # index is rebuildable
            self.db.executescript("DROP TABLE IF EXISTS files; DROP TABLE IF EXISTS sections;")
            self.db.execute(f"PRAGMA user_version={VERSION}")
        self.db.executescript(SCHEMA)

    def rebuild(self) -> None:
        with self._lock:
            self.db.executescript("DELETE FROM files; DELETE FROM sections;")
            self.refresh()

    def refresh(self) -> None:
        """Cheap stat-based sync: picks up API writes and Syncthing arrivals."""
        with self._lock:
            seen: dict[str, tuple[Path, int, int]] = {}
            for p in self.vault.iter_files():
                st = p.stat()
                seen[self.vault.rel(p)] = (p, st.st_mtime_ns, st.st_size)
            known = {r["ref"]: (r["mtime_ns"], r["size"]) for r in self.db.execute("SELECT * FROM files")}
            for ref in set(known) - set(seen):
                self._drop(ref)
            for ref, (p, mt, size) in seen.items():
                if known.get(ref) != (mt, size):
                    self._index_file(ref, p, mt, size)
            self.db.commit()

    def _drop(self, ref: str) -> None:
        self.db.execute("DELETE FROM files WHERE ref=?", (ref,))
        self.db.execute("DELETE FROM sections WHERE ref=?", (ref,))

    def _index_file(self, ref: str, p: Path, mt: int, size: int) -> None:
        self._drop(ref)
        try:
            text = read_text(p)
            doc = orgfile.parse(text)
        except (orgfile.Unsupported, UnicodeDecodeError, OSError):
            return  # unreadable files simply stay out of the index
        tags = " ".join(sorted(file_tags(text)))
        self.db.execute("INSERT INTO files VALUES(?,?,?,?,?,?)", (ref, mt, size, doc.file_id, doc.title, tags))
        pre = "\n".join(doc.lines[: doc.preamble_end])
        self.db.execute(
            "INSERT INTO sections(ref, heading, entry_id, tags, body) VALUES(?,?,?,?,?)",
            (ref, doc.title or Path(ref).stem, doc.file_id, "", pre),
        )
        for e in doc.entries:
            body = "\n".join(doc.lines[e.start + 1: e.end])
            self.db.execute(
                "INSERT INTO sections(ref, heading, entry_id, tags, body) VALUES(?,?,?,?,?)",
                (ref, e.title, e.id, " ".join(e.tags), body),
            )

    def task_files(self) -> list[str]:
        """Files whose indexed file-level tags include `tasks` (callers re-check live before writing)."""
        with self._lock:
            self.refresh()
            rows = self.db.execute("SELECT ref, tags FROM files ORDER BY ref").fetchall()
        return [r["ref"] for r in rows if TASKS_TAG in r["tags"].split()]

    def search(self, query: str, limit: int = 10) -> list[dict]:
        tokens = re.findall(r"\w+", query, flags=re.UNICODE)
        if not tokens:
            return []
        match = " ".join(f'"{t}"' for t in tokens)
        with self._lock:
            self.refresh()
            rows = self.db.execute(
                "SELECT ref, heading, entry_id, tags, snippet(sections, 4, '[', ']', '…', 24) AS snip, "
                "bm25(sections, 0, 4.0, 0, 2.0, 1.0) AS score "
                "FROM sections WHERE sections MATCH ? ORDER BY score LIMIT ?",
                (match, max(1, min(limit, 50))),
            ).fetchall()
        return [
            {"ref": r["ref"], "heading": r["heading"], "id": r["entry_id"],
             "tags": r["tags"].split(), "snippet": r["snip"]}
            for r in rows
        ]

    def find_id(self, ident: str) -> list[dict]:
        """Org ID (file-level or entry-level) -> file ref(s)."""
        with self._lock:
            self.refresh()
            rows = self.db.execute(
                "SELECT ref, heading, entry_id FROM sections WHERE entry_id = ?", (ident,)
            ).fetchall()
        return [{"ref": r["ref"], "heading": r["heading"], "id": r["entry_id"]} for r in rows]
