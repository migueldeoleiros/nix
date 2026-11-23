---
name: pi-send
description: Use to message another running pi session (worktree agent, coordinator, peer); preferred over `workmux send` between pi sessions.
---

# pi-send

Between pi sessions use `pi-send <target> <text>` (or pipe text on stdin), not `workmux send`.

- Target: tmux pane id (`%12`) or workmux window/worktree name (`wm-foo`, `foo`).
- Pi targets: message is queued in the target's inbox and arrives labeled `[from <your window>]`. It never touches the target's editor or draft.
- Non-pi targets: falls back to `workmux send`.
- Override sender label with `PI_SEND_FROM`.
- Coordinators: use it to steer or ask worktree agents.
- Workers MUST report back: when a task arrived from another session (message labeled `[from X]` or a return line like `run pi-send X "<summary>"`), finish with `pi-send X "<summary/result/blockers>"`. Report blockers as soon as they occur, not only at the end. Do not wait to be asked.
