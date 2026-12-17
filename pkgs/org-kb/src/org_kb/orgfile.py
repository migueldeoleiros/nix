"""Constrained, line-preserving Org reader/editor.

Only the pieces the service needs are understood: headings (keyword, title,
tags), a planning line, a property drawer, an event timestamp line, and body
text. Every edit rewrites only the lines it owns. All other lines, including
children, drawers, links and src blocks, are carried through byte for byte.
Anything outside the supported subset raises `Unsupported`.
"""

from __future__ import annotations

import hashlib
import re
from dataclasses import dataclass, field
from datetime import date, datetime, time

KEYWORDS = ("TODO", "PROG", "DONE", "CANCELED")
OPEN_KEYWORDS = ("TODO", "PROG")
DOW = ("Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun")

HEADING_RE = re.compile(r"^(\*+) +(.*?)\s*$")
TAGS_RE = re.compile(r"\s+(:(?:[^\s:]+:)+)$")
PLANNING_RE = re.compile(r"^(\s*)((?:(?:SCHEDULED|DEADLINE|CLOSED):\s*[<\[][^>\]]*[>\]]\s*)+)$")
PLANNING_ITEM_RE = re.compile(r"(SCHEDULED|DEADLINE|CLOSED):\s*([<\[][^>\]]*[>\]])")
PROP_RE = re.compile(r"^\s*:([^\s:]+):\s*(.*?)\s*$")
TS_RE = re.compile(
    r"^([<\[])(\d{4}-\d{1,2}-\d{1,2})(?: [^\W\d_]{2,}\.?)?"  # day name in any locale (mié, Wed)
    r"(?: (\d{1,2}:\d{2})(?:-(\d{1,2}:\d{2}))?)?"
    r"((?: [.+]{1,2}\d+[hdwmy])?(?: -{1,2}\d+[hdwmy])?)([>\]])$"
)
EVENT_LINE_RE = re.compile(r"^\s*(<[^>]*>)(?:--(<[^>]*>))?\s*$")
REPEATER_RE = re.compile(r"^[.+]{1,2}\d+[hdwmy]$")
BLOCK_BEGIN_RE = re.compile(r"^\s*#\+begin_", re.I)
BLOCK_END_RE = re.compile(r"^\s*#\+end_", re.I)
TAG_RE = re.compile(r"^[^\s:]+$")


class Unsupported(ValueError):
    """The requested edit or file content is outside the supported subset."""


def sha(text: str, n: int = 16) -> str:
    return hashlib.sha256(text.encode("utf-8")).hexdigest()[:n]


@dataclass
class Stamp:
    date: str
    start: str | None = None
    end: str | None = None
    suffix: str = ""  # repeater / warning cookies, e.g. " +1w"
    active: bool = True
    raw: str | None = None  # original text: untouched stamps are written back exactly as read

    @property
    def repeater(self) -> str | None:
        for part in self.suffix.split():
            if part[0] in ".+" and REPEATER_RE.match(part):
                return part
        return None

    def render(self) -> str:
        if self.raw is not None:
            return self.raw
        d = date.fromisoformat(self.date)
        out = f"{self.date} {DOW[d.weekday()]}"
        if self.start:
            out += f" {_hhmm(self.start)}"
            if self.end:
                out += f"-{_hhmm(self.end)}"
        out += self.suffix
        return f"<{out}>" if self.active else f"[{out}]"

    def as_dict(self) -> dict:
        return {
            "date": self.date or None,  # None: a timestamp form the service cannot interpret
            "start": self.start,
            "end": self.end,
            "repeat": self.repeater,
        }


def _hhmm(v: str) -> str:
    h, m = v.split(":")
    return f"{int(h):02d}:{int(m):02d}"


def parse_stamp(raw: str) -> Stamp:
    m = TS_RE.match(raw.strip())
    if not m:
        raise Unsupported(f"unsupported timestamp: {raw!r}")
    open_, day, start, end, suffix, _ = m.groups()
    y, mo, d = day.split("-")
    return Stamp(f"{y}-{int(mo):02d}-{int(d):02d}", start and _hhmm(start), end and _hhmm(end),
                 suffix or "", open_ == "<", raw=raw.strip())


def opaque_stamp(raw: str) -> Stamp:
    """A timestamp we cannot interpret: kept verbatim, invisible to date logic."""
    return Stamp("", raw=raw.strip(), active=raw.strip().startswith("<"))


def make_stamp(day: str, start: str | None = None, end: str | None = None,
               repeat: str | None = None, active: bool = True) -> Stamp:
    try:
        date.fromisoformat(day)
        for v in (start, end):
            if v:
                time.fromisoformat(v)
    except ValueError as exc:
        raise Unsupported(f"invalid date/time: {exc}") from exc
    if end and not start:
        raise Unsupported("end time needs a start time")
    if start and end and _hhmm(end) <= _hhmm(start):
        raise Unsupported("end time must be after start time (no midnight spans)")
    if repeat and not REPEATER_RE.match(repeat):
        raise Unsupported(f"unsupported repeater: {repeat!r}")
    return Stamp(day, start, end, f" {repeat}" if repeat else "", active)


def clean_tags(tags: list[str] | None) -> list[str]:
    out = []
    for t in tags or []:
        if not TAG_RE.match(t):
            raise Unsupported(f"invalid tag: {t!r}")
        out.append(t)
    return out


def clean_location(loc: str) -> str:
    loc = loc.strip()
    if not loc or "\n" in loc or "\r" in loc:
        raise Unsupported("location must be one non-empty line")
    return loc


def clean_title(title: str) -> str:
    title = title.strip()
    if not title or "\n" in title or "\r" in title:
        raise Unsupported("title must be one non-empty line")
    return title


@dataclass
class Entry:
    start: int
    end: int  # exclusive: next heading of any level, or EOF
    level: int
    keyword: str | None
    title: str
    tags: list[str]
    planning_idx: int | None = None
    planning: dict[str, Stamp] = field(default_factory=dict)
    props_range: tuple[int, int] | None = None  # [:PROPERTIES: line, :END: line]
    props: dict[str, str] = field(default_factory=dict)
    event_idx: int | None = None
    event: Stamp | None = None
    event_until: str | None = None
    lines: list[str] = field(default_factory=list, repr=False)

    @property
    def id(self) -> str | None:
        return self.props.get("ID")

    @property
    def kind(self) -> str | None:
        if self.keyword:
            return "task"
        if self.event or "SCHEDULED" in self.planning:
            return "event"
        return None

    @property
    def revision(self) -> str:
        return sha("\n".join(self.lines[self.start:self.end]))

    @property
    def text(self) -> str:
        return "\n".join(self.lines[self.start:self.end])

    @property
    def repeating(self) -> bool:
        stamps = list(self.planning.values()) + ([self.event] if self.event else [])
        return any(s.repeater for s in stamps)


@dataclass
class OrgDoc:
    lines: list[str]
    preamble_end: int
    title: str | None
    file_props: dict[str, str]
    entries: list[Entry]

    @property
    def file_id(self) -> str | None:
        return self.file_props.get("ID")

    def find(self, entry_id: str) -> Entry | None:
        for e in self.entries:
            if e.id == entry_id:
                return e
        return None

    def text(self) -> str:
        return "\n".join(self.lines)


def _parse_props(lines: list[str], i: int) -> tuple[tuple[int, int], dict[str, str]] | None:
    if i < len(lines) and lines[i].strip().upper() == ":PROPERTIES:":
        props: dict[str, str] = {}
        j = i + 1
        while j < len(lines) and lines[j].strip().upper() != ":END:":
            if HEADING_RE.match(lines[j]) and lines[j].startswith("*"):
                return None  # unterminated drawer
            m = PROP_RE.match(lines[j])
            if m:
                props[m.group(1).upper()] = m.group(2)
            j += 1
        if j < len(lines):
            return (i, j), props
    return None


def parse(text: str) -> OrgDoc:
    if "\r" in text:
        raise Unsupported("CRLF files are not supported")
    lines = text.split("\n")
    heads: list[int] = []
    in_block = False
    for i, line in enumerate(lines):
        if BLOCK_BEGIN_RE.match(line):
            in_block = True
        elif BLOCK_END_RE.match(line):
            in_block = False
        elif not in_block and line.startswith("*") and HEADING_RE.match(line):
            heads.append(i)
    preamble_end = heads[0] if heads else len(lines)

    title = None
    for line in lines[:preamble_end]:
        m = re.match(r"^#\+title:\s*(.*?)\s*$", line, re.I)
        if m:
            title = m.group(1)
            break
    file_props: dict[str, str] = {}
    pp = _parse_props(lines, 0)
    if pp:
        file_props = pp[1]

    entries = []
    for n, h in enumerate(heads):
        end = heads[n + 1] if n + 1 < len(heads) else len(lines)
        m = HEADING_RE.match(lines[h])
        assert m
        level, rest = len(m.group(1)), m.group(2)
        tags: list[str] = []
        tm = TAGS_RE.search(rest)
        if tm:
            tags = [t for t in tm.group(1).split(":") if t]
            rest = rest[: tm.start()]
        keyword = None
        for kw in KEYWORDS:
            if rest == kw or rest.startswith(kw + " "):
                keyword, rest = kw, rest[len(kw):].strip()
                break
        e = Entry(h, end, level, keyword, rest, tags, lines=lines)
        i = h + 1
        if i < end:
            pm = PLANNING_RE.match(lines[i])
            if pm:
                e.planning_idx = i
                for k, v in PLANNING_ITEM_RE.findall(pm.group(2)):
                    try:
                        e.planning[k] = parse_stamp(v)
                    except Unsupported:
                        e.planning[k] = opaque_stamp(v)
                i += 1
        got = _parse_props(lines, i) if i < end else None
        if got:
            e.props_range, e.props = got
            i = got[0][1] + 1
        # event stamp: first non-blank line after the drawer, a lone active timestamp
        j = i
        while j < end and not lines[j].strip():
            j += 1
        if j < end:
            em = EVENT_LINE_RE.match(lines[j])
            if em:
                try:
                    e.event = parse_stamp(em.group(1))
                    e.event_idx = j
                    e.event_until = em.group(2)  # `<a>--<b>` multi-day range: listed, not editable
                except Unsupported:
                    pass
        entries.append(e)
    return OrgDoc(lines, preamble_end, title, file_props, entries)


# ---------------------------------------------------------------- rendering


def render_heading(level: int, keyword: str | None, title: str, tags: list[str]) -> str:
    out = "*" * level + " "
    if keyword:
        out += keyword + " "
    out += title
    if tags:
        out += " :" + ":".join(tags) + ":"
    return out


def render_planning(planning: dict[str, Stamp], indent: str = "") -> str | None:
    parts = [f"{k}: {planning[k].render()}" for k in ("SCHEDULED", "DEADLINE", "CLOSED") if k in planning]
    return indent + " ".join(parts) if parts else None


def new_entry_lines(
    *, entry_id: str, title: str, keyword: str | None, tags: list[str],
    scheduled: Stamp | None, deadline: Stamp | None, when: Stamp | None,
    body: str | None, level: int = 1, created: str | None = None,
    location: str | None = None,
) -> list[str]:
    out = [render_heading(level, keyword, clean_title(title), clean_tags(tags))]
    planning = {}
    if scheduled:
        planning["SCHEDULED"] = scheduled
    if deadline:
        planning["DEADLINE"] = deadline
    p = render_planning(planning)
    if p:
        out.append(p)
    out += [":PROPERTIES:", f":ID:       {entry_id}"]
    if created:
        out.append(f":CREATED:  {created}")
    if location:
        out.append(f":LOCATION: {clean_location(location)}")
    out.append(":END:")
    if when:
        out.append(when.render())
    if body:
        for line in body.rstrip("\n").split("\n"):
            if line.startswith("*"):
                line = " " + line  # never let body text become a heading
            out.append(line)
    return out


def apply_update(doc: OrgDoc, entry: Entry, changes: dict, now: datetime) -> str:
    """Return new file text with `changes` applied to `entry` only.

    Supported keys: title, status, tags, scheduled, deadline, when, location, body_append.
    Stamps are `Stamp | None` (None clears). Raises Unsupported otherwise.
    """
    lines = list(doc.lines)
    keyword, title, tags = entry.keyword, entry.title, list(entry.tags)
    planning = dict(entry.planning)
    event = entry.event

    if "title" in changes:
        title = clean_title(changes["title"])
    if "tags" in changes:
        tags = clean_tags(changes["tags"])
    if "status" in changes:
        if entry.kind != "task":
            raise Unsupported("status can only change on tasks")
        if changes["status"] not in KEYWORDS:
            raise Unsupported(f"unknown status {changes['status']!r}")
        keyword = changes["status"]
    if "scheduled" in changes:
        _set(planning, "SCHEDULED", changes["scheduled"])
    if "deadline" in changes:
        _set(planning, "DEADLINE", changes["deadline"])
    if "when" in changes:
        if entry.kind != "event" or entry.event is None:
            raise Unsupported("`when` only applies to events with a timestamp line")
        if entry.event_until:
            raise Unsupported("multi-day date ranges cannot be edited here; edit them in Emacs")
        if changes["when"] is None:
            raise Unsupported("an event's time cannot be cleared")
        event = changes["when"]

    if "status" in changes:
        if keyword == "DONE" and entry.keyword != "DONE":
            if entry.repeating or any(s.repeater for s in planning.values()):
                raise Unsupported("completing repeating tasks is not supported")
            planning["CLOSED"] = Stamp(now.strftime("%Y-%m-%d"), now.strftime("%H:%M"), active=False)
        elif keyword != "DONE":
            planning.pop("CLOSED", None)

    # Work bottom-up so earlier indexes stay valid.
    if "body_append" in changes and changes["body_append"]:
        extra = [(" " + l if l.startswith("*") else l) for l in changes["body_append"].rstrip("\n").split("\n")]
        last = entry.end
        while last > entry.start + 1 and not lines[last - 1].strip():
            last -= 1
        lines[last:last] = extra
    if "when" in changes and entry.event_idx is not None:
        lines[entry.event_idx] = event.render() if event else lines[entry.event_idx]

    if "location" in changes:
        loc = changes["location"]
        loc = None if loc is None else clean_location(loc)
        if entry.props_range:
            a, b = entry.props_range
            idx = next((i for i in range(a + 1, b) if re.match(r"^\s*:LOCATION:", lines[i], re.I)), None)
            if loc is None:
                if idx is not None:
                    del lines[idx]
            elif idx is not None:
                lines[idx] = f":LOCATION: {loc}"
            else:
                lines.insert(b, f":LOCATION: {loc}")
        elif loc is not None:
            at = (entry.planning_idx if entry.planning_idx is not None else entry.start) + 1
            lines[at:at] = [":PROPERTIES:", f":LOCATION: {loc}", ":END:"]

    old_planning = render_planning(entry.planning)
    new_planning = render_planning(planning)
    if new_planning != old_planning:
        if entry.planning_idx is not None:
            indent = re.match(r"^\s*", lines[entry.planning_idx]).group(0)
            if new_planning is None:
                del lines[entry.planning_idx]
            else:
                lines[entry.planning_idx] = indent + new_planning.lstrip()
        elif new_planning is not None:
            lines.insert(entry.start + 1, new_planning)

    new_heading = render_heading(entry.level, keyword, title, tags)
    if (keyword, title, tags) != (entry.keyword, entry.title, entry.tags):
        lines[entry.start] = new_heading
    return "\n".join(lines)


def _set(planning: dict[str, Stamp], key: str, value: Stamp | None) -> None:
    if value is None:
        planning.pop(key, None)
    else:
        planning[key] = value


def subtree_end(doc: OrgDoc, entry: Entry) -> int:
    """Exclusive end of entry including child headings."""
    end = entry.end
    for e in doc.entries:
        if e.start >= entry.end:
            if e.level <= entry.level:
                break
            end = e.end
    return end
