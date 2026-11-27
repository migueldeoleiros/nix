---
name: spec-writing
description: Use when persisting, reading, or updating a plan/spec file for planned or active work.
---

# Spec Writing

Specs are durable handoff state between `plan` and `build`. `plan` creates them; `build` updates them.

## Path

`~/.local/share/agent-specs/<project-key>/<slug>.md`

Project key = basename of the parent of the git common dir (same for all worktrees of a repo):

```sh
key=$(basename "$(dirname "$(git rev-parse --path-format=absolute --git-common-dir)")")
mkdir -p ~/.local/share/agent-specs/"$key"
```

Write only under `~/.local/share/agent-specs/`. Never put specs in the repo. Non-git dir -> use basename of cwd.

## Format

```markdown
---
slug: <slug>
project: <name> (<abs path>)
approval_state: draft|approved|in-progress|complete
approved_by: <who/when, if approved>
---

# Objective
# Non-goals
# Constraints
# Relevant files
# Decisions
# Tasks            (stable IDs: A1, A2 or T-001; checkbox + status)
# Risks
# Build handoff    (spec path, parallel tracks, task boundaries, verification)
```

## Rules

- Preserve unknown sections and existing task IDs; IDs never renumber.
- `draft`: not approved for implementation. Explicit user approval -> `approved`. `build` sets `in-progress`, then `complete` after verification.
- `plan` writes after approval or explicit draft request; read the file back to confirm.
- `build` updates status, checkboxes, evidence at merge points and before context compression. Workers return packets; they do not edit specs.
- Specs only; no code/config edits via this skill.
