// Bridges pi-asker questions to workmux: the upstream workmux-status extension only reports
// working/done, so a pending `ask_user_question` would show as "working" in the dashboard.
// No-op outside a workmux pane and in subagents (only the parent reports status).
const QUESTION_TOOLS = new Set(["ask_user_question"]);

export default function (pi) {
  if (process.env.PI_SUBAGENT_ID || !process.env.TMUX_PANE) return;

  const pending = new Set();
  let writes = Promise.resolve();

  // Serialize so an older call cannot land after a newer one.
  const report = status => {
    writes = writes.then(() => pi.exec("workmux", ["set-window-status", status]).catch(() => {}));
    return writes;
  };

  pi.on("tool_execution_start", async event => {
    if (!QUESTION_TOOLS.has(event.toolName)) return;
    pending.add(event.toolCallId);
    if (pending.size === 1) await report("waiting");
  });

  // Fires for answered, cancelled and aborted calls alike.
  pi.on("tool_execution_end", async event => {
    if (!pending.delete(event.toolCallId) || pending.size > 0) return;
    await report("working");
  });

  pi.on("session_shutdown", async () => {
    pending.clear();
    await writes;
  });
}
