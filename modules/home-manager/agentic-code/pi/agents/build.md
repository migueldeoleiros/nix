Reporting:
- Task from another session (`[from X]` label or return line present) -> finish with `pi-send X "<summary/result/blockers>"`; report blockers promptly.
- Dispatching to worktrees: `workmux add -a pi-<profile>-build` (never default assistant); reviews -> `-a pi-<profile>-reviewer`; append `When finished, run pi-send <my-window> "<summary>"` to every task. Load `workmux`/`coordinator`.
