# org-kb (pilot)

Org files stay authoritative. This service gives agents a narrow API (and a thin MCP
adapter over it) to search and read shared notes, and to create and edit tasks, events and
agent-authored notes. No headless Emacs on the request path.

Spec: `~/.local/share/agent-specs/nix-config/org-knowledge-base-pilot.md`.
Host wiring: `hosts/asus-laptop/org-kb.nix` (disabled by default).

## One tree, permissions by file tag

The service sees one Org tree (`ORG_KB_ROOT`, e.g. a synced copy of `~/notes` without
`private/`). All of it is readable and searchable. What agents may change depends on the
**file-level** `#+filetags:` (`tasks`, `:tasks:` and `:work:tasks:` all work), checked live
under the write lock on every mutation, for both ends of a move:

| File tag | Agents may |
|---|---|
| `tasks` | add, edit, refile and archive entries (status, dates, location, tags, notes under the task). Prose outside entries and file tags are never touched |
| `ai` | rewrite or append to the note. Created by `create_ai_note`, which always adds `:ai:` |
| neither | read only |

Only the user adds or removes `tasks` and `ai` in Emacs. `update_ai_note` rejects any change
to those two tags, so a note cannot grant itself `tasks` or stop being `ai`, and
`create_ai_note` drops a requested `tasks` tag. Task tools refuse entries in untagged files.
`inbox.org` and `archive.org` (configurable) are the only task files the service creates.
Other task files are named by short name (`life` for `20240707184806-life.org`; the Org-roam timestamp prefix is optional) or path (`projects/garden.org`); an ambiguous
stem or Org ID returns `409` with the candidates.

These checks apply to everything that goes through the API. An agent with direct filesystem
write access can bypass them, so agent harnesses should reach the vault through the MCP only.

Not part of the tree: `private/` (journal, finances) is never mounted on the agent host.
`private`, `journal`, `finance`, `finances`, dotted directories, symlinks that leave the
tree, Syncthing conflict copies (`*.sync-conflict-*`), editor lock/backup files and
`*.orgkb.tmp` are also filtered out of listing, indexing, reading and agenda in one place
(`vault.py`) as a second line of defence.

## API (bearer token, loopback only)

| Call | Purpose |
|---|---|
| `GET /status` | Syncthing conflict copies, root modes |
| `GET /search?q=&limit=` | FTS5 snippets with `ref`, heading, Org ID |
| `GET /read?ref=` | `ref` = path relative to the tree (`projects/x.org`) or an Org ID. Returns text, `revision`, `agent_can_edit` |
| `GET /agenda?status=&project=&start=&end=&q=&archived=` | Structured tasks and events |
| `POST /entries` | Create task or event (`op_id` required) |
| `PATCH /entries/{id}` | Change title, status, tags, scheduled, deadline, when, location, body_append. `base_revision` required, `null` clears dates |
| `POST /entries/{id}/archive` | Move subtree to the archive file (default `archive.org`) |
| `POST /entries/{id}/refile` | Move subtree (children and notes included) to the end of another tasks-tagged file or `inbox`; becomes top-level like `org-refile` |
| `GET /taskfiles` | Tasks-tagged files: name for `file=` (stem, or path if the stem is ambiguous), title, tags, open count |
| `POST /notes`, `PATCH /notes?ref=` | Create `ai` notes / replace / append to notes tagged `ai` |

Errors: `401`, `403 forbidden`, `404`, `409 stale_revision` (includes `current`), `409 conflict`,
`410 gone` (archived), `422 unsupported/invalid`.

### Identity, revisions, retries

- New entries get `:ID:` = uuid5(op_id), so a retry can never create a second one.
- `revision` = hash of an entry's own lines (heading to the next heading) or of a whole AI
  note. Updates re-check it under a file lock right before writing. File mtimes and the
  search index are never used as revisions.
- `op_id` is journaled in `state/ops.db` (`pending` before the Org write, `done` after).
  Same `op_id` + same request returns the stored result (`replayed: true`). Same `op_id`
  with a different request is `409`. After a crash a pending update is finished only if the
  entry still has the base revision, is reported done if it already has the new revision, and is
  reported `superseded` (not replayed) if anything newer exists.
- Statuses: `saved_on_server` (never "synced everywhere"), `superseded`. Rejected writes are
  HTTP errors.

### Supported Org subset

Headings with `TODO/PROG/DONE/CANCELED`, tags, one planning line, a property drawer, an
event timestamp line, free text. Updates rewrite only the lines they own, so children,
drawers, links, src blocks and unknown properties pass through byte for byte. Dates are
local floating time (`YYYY-MM-DD[ HH:MM[-HH:MM]][ +1w]`, no time zones, no midnight spans).
Repeaters are preserved. Day names in any locale (`mié`) and non-padded dates parse. A timestamp form the service cannot interpret is kept verbatim and reported with `date: null`. Multi-day ranges `<a>--<b>` are listed but not editable (`when.until`). `location` is the `:LOCATION:` property, which `org-icalendar`/`org-caldav` export as the calendar location. Marking a repeating task DONE, CRLF files and malformed
timestamps are rejected. Entries get their `:ID:` from the service (API-created) or from
`org-caldav` (Emacs-created, on its next sync). Until then an Emacs-made entry shows up in the
agenda with `id: null` and cannot be edited remotely.

## Sync and conflicts

Syncthing picks a winner per file and keeps the other as `NAME.sync-conflict-DATE-TIME-DEVICE.org`.
Verified with two real Syncthing instances: a server-side reschedule of one task and an offline
Emacs edit of another task in the same file leave the Emacs version active and the
reschedule only in the conflict copy. The service never reads the copy, lists it in `/status`
and attaches `sync_conflicts` to write, search and agenda replies. `emacs/org-kb-conflicts.el`
(proposed for `emacs-conf`) warns inside Emacs. Syncthing folder settings to use:

- `.stignore`: `*.orgkb.tmp`
- Conflict copies are kept until deleted (up to `maxConflicts`, default 10 per file, `-1` unlimited).

Emacs itself refuses to silently overwrite a changed file from a dirty buffer: it asks
before saving (checked in batch mode).

## Run

Environment for `org-kb-api`: `ORG_KB_ROOT`, `ORG_KB_STATE`, `ORG_KB_TOKEN_FILE`, optional
`ORG_KB_INBOX` / `ORG_KB_ARCHIVE` (default `inbox.org` / `archive.org`), `ORG_KB_HOST` / `ORG_KB_PORT`. The MCP adapter (`org-kb-mcp`,
stdio) needs `ORG_KB_TOKEN_FILE` and optional `ORG_KB_URL`, so any harness (OpenClaw, Pi,
OpenCode) can run it as a local stdio server pointed at the API. Tests live outside this repo.
