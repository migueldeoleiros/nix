"""One shared Org tree, path safety, file-level tags and the single list of files
the service may see. `private/` (journal, finances) is never mounted on the agent
host; the directory names below are only a second line of defence."""

from __future__ import annotations

import os
import re
import tempfile
from dataclasses import dataclass, field
from pathlib import Path

TASKS_TAG, AI_TAG = "tasks", "ai"
PROTECTED_TAGS = {TASKS_TAG, AI_TAG}
DEFAULT_EXCLUDED_DIRS = ("private", "journal", "finance", "finances", ".stversions", ".stfolder", ".git")
TMP_SUFFIX = ".orgkb.tmp"
FILETAGS_RE = re.compile(r"^#\+filetags:\s*(.*?)\s*$", re.I)


class AccessError(Exception):
    """Path or file is not allowed for this operation (HTTP 403)."""


class NotFound(Exception):
    pass


def excluded_name(name: str) -> bool:
    """Editor, sync and tool leftovers that must never be indexed, listed or exported."""
    return (
        name.startswith(".")
        or name.startswith("#")
        or name.endswith("#")
        or name.endswith("~")
        or ".sync-conflict-" in name
        or name.endswith(TMP_SUFFIX)
        or not name.endswith(".org")
    )


def file_tags(text: str) -> set[str]:
    """File-level `#+filetags:` from the preamble. Accepts `tasks`, `:tasks:` and `:a:tasks:`."""
    tags: set[str] = set()
    for line in text.split("\n"):
        if line.startswith("*"):
            break
        m = FILETAGS_RE.match(line)
        if m:
            tags |= {t.lower() for t in re.split(r"[\s:]+", m.group(1)) if t}
    return tags


@dataclass
class Vault:
    root: Path
    excluded_dirs: tuple[str, ...] = DEFAULT_EXCLUDED_DIRS
    base: Path = field(init=False)

    def __post_init__(self) -> None:
        self.root.mkdir(parents=True, exist_ok=True)
        self.base = self.root.resolve()

    # ----------------------------------------------------------- enumeration
    def iter_files(self):
        for dirpath, dirnames, filenames in os.walk(self.base):
            dirnames[:] = sorted(d for d in dirnames if d not in self.excluded_dirs and not d.startswith("."))
            for fn in sorted(filenames):
                if excluded_name(fn):
                    continue
                p = Path(dirpath, fn)
                if p.is_symlink() and not self._inside(p.resolve(), self.base):
                    continue
                yield p

    def conflicts(self) -> list[dict]:
        """Syncthing conflict copies, reported (never read or indexed)."""
        out = []
        for dirpath, dirnames, filenames in os.walk(self.base):
            dirnames[:] = [d for d in dirnames if d not in self.excluded_dirs]
            for fn in filenames:
                if ".sync-conflict-" not in fn:
                    continue
                m = re.match(r"^(.*)\.sync-conflict-[^.]*(\..*)?$", fn)
                original = (m.group(1) + (m.group(2) or "")) if m else None
                rel = Path(dirpath, fn).relative_to(self.base)
                out.append({
                    "conflict_copy": str(rel),
                    "active_file": str(rel.with_name(original)) if original else None,
                    "how_to_recover": "Compare both files in Emacs (M-x ediff-files), "
                                      "copy the missing edits into the active file, delete the copy.",
                })
        return sorted(out, key=lambda c: c["conflict_copy"])

    # ------------------------------------------------------------- resolving
    @staticmethod
    def _inside(p: Path, base: Path) -> bool:
        return p == base or base in p.parents

    def resolve(self, ref: str) -> Path:
        """Relative `dir/file.org` -> absolute path, enforcing policy."""
        parts = Path(ref).parts
        if not parts or "\x00" in ref or ".." in parts or os.path.isabs(ref):
            raise AccessError("path traversal rejected")
        if any(p in self.excluded_dirs or p.startswith(".") for p in parts[:-1]):
            raise AccessError("path is in an excluded location")
        if excluded_name(parts[-1]):
            raise AccessError("file name is not an addressable Org file")
        real = (self.base / ref).resolve()
        if not self._inside(real, self.base):
            raise AccessError("path escapes the vault")
        return real

    def rel(self, p: Path) -> str:
        return str(p.relative_to(self.base))


def read_text(p: Path) -> str:
    return p.read_text(encoding="utf-8")


def atomic_write(p: Path, text: str) -> None:
    """Write via temp file + fsync + rename in the same directory.

    The temp name ends in `.orgkb.tmp` so Syncthing ignore rules and the
    service's own scanners can skip it.
    """
    p.parent.mkdir(parents=True, exist_ok=True)
    fd, tmp = tempfile.mkstemp(prefix=f".{p.name}.", suffix=TMP_SUFFIX, dir=p.parent)
    try:
        with os.fdopen(fd, "w", encoding="utf-8", newline="") as f:
            f.write(text)
            f.flush()
            os.fsync(f.fileno())
        if p.exists():
            os.chmod(tmp, p.stat().st_mode & 0o777)
        os.replace(tmp, p)
    except BaseException:
        try:
            os.unlink(tmp)
        except FileNotFoundError:
            pass
        raise
