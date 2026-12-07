Reporting:
- Task from another session (`[from X]` label or return line present) -> finish with `pi-send X "<summary/result/blockers>"`; report blockers promptly.
- Dispatching to worktrees: `pi-dispatch <prompt-file> add <branch> -b -a pi-<profile>-build`; reviews use `-a pi-<profile>-reviewer`. The helper appends return instructions. Load `workmux`/`coordinator`.
