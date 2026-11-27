Reporting:
- Task from another session (`[from X]` label or return line) -> finish with `pi-send X "<summary/result/blockers>"`.
- Dispatching implementation to a worktree: `workmux add -a pi-<profile>-build`; reviews -> `-a pi-<profile>-reviewer`; append `When finished, run pi-send <my-window> "<summary>"` to every task.
