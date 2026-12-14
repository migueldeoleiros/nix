// Desktop notifications for interactive Pi: blocking UI prompts (including pi-asker, which
// uses ui.custom) and final completion. Skipped in subagents and non-interactive runs.
import { basename } from "node:path";

const NOTIFY_SEND = "@NOTIFY_SEND@";
const GDBUS = "@GDBUS@";
const PROMPT_LABELS = {
  select: "Choose an option",
  confirm: "Confirm an action",
  input: "Enter a response",
  editor: "Edit a response",
  custom: "Respond to the open dialog",
};

function compact(value, limit) {
  if (typeof value !== "string") return "";
  const chars = Array.from(value.replace(/\s+/gu, " ").trim());
  return chars.length > limit ? `${chars.slice(0, limit - 1).join("")}…` : chars.join("");
}

function escapeMarkup(text) {
  return text.replaceAll("&", "&amp;").replaceAll("<", "&lt;").replaceAll(">", "&gt;");
}

export default function (pi) {
  if (process.env.PI_SUBAGENT_ID) return;

  const questions = new Map();
  let active;
  let unsubscribe;

  async function dismiss(kind) {
    if (!active || (kind && active.kind !== kind)) return;
    const { notificationId } = active;
    active = undefined;
    // The user can return before notify-send has handed us the ID.
    const id = await notificationId;
    if (!id) return;
    await pi.exec(GDBUS, [
      "call", "--session", "--dest", "org.freedesktop.Notifications",
      "--object-path", "/org/freedesktop/Notifications",
      "--method", "org.freedesktop.Notifications.CloseNotification", id,
    ], { timeout: 3000 }).catch(() => {});
  }

  const send = (ctx, kind, status, body) => {
    if (ctx.mode !== "tui") return;
    const name = compact(ctx.sessionManager.getSessionName(), 64);
    const folder = compact(basename(ctx.cwd), 48) || ctx.cwd;
    const id = ctx.sessionManager.getSessionId().slice(0, 8);
    const session = name || `${folder} (${id})`;
    void dismiss();
    const notificationId = pi.exec(NOTIFY_SEND, [
      "--print-id", "--app-name=Pi", "--", `${status}: ${session}`, escapeMarkup(body),
    ], { timeout: 3000 }).then(({ code, stdout }) => {
      const printed = stdout.trim();
      return code === 0 && /^[1-9]\d{0,9}$/.test(printed) ? printed : undefined;
    }).catch(() => undefined);
    active = { kind, notificationId };
  };

  pi.on("session_start", (_event, ctx) => {
    if (ctx.mode !== "tui") return;
    unsubscribe = ctx.ui.onTerminalInput((data) => {
      // Focus-out can arrive in terminals that already report focus.
      // Let focus-in and actual interaction dismiss without consuming input.
      if (data && data !== "\x1b[O") void dismiss();
    });
  });
  pi.on("session_shutdown", async () => {
    unsubscribe?.();
    await dismiss();
  });

  // pi-asker uses a custom dialog with no title. Remember the question, but
  // notify only if the dialog actually opens. pi-asker runs calls in order.
  pi.on("tool_execution_start", (event) => {
    if (event.toolName !== "ask_user_question") return;
    const items = event.args?.questions;
    if (!Array.isArray(items)) return;
    const first = compact(items[0]?.question, 170);
    if (first) questions.set(event.toolCallId, items.length > 1 ? `${first} (+${items.length - 1} more)` : first);
  });
  pi.on("tool_execution_end", (event) => { questions.delete(event.toolCallId); });

  pi.on("ui_prompt_start", (event, ctx) => {
    const question = event.kind === "custom" ? questions.values().next().value : undefined;
    const reason = compact(event.title, 190) || question || PROMPT_LABELS[event.kind] || "Respond to the open prompt";
    send(ctx, "prompt", "Input needed", reason);
  });
  pi.on("ui_prompt_end", () => { void dismiss("prompt"); });
  pi.on("input", () => { void dismiss(); });

  pi.on("agent_settled", (event, ctx) => {
    questions.clear();
    if (!event.aborted) send(ctx, "completion", "Run finished", "Ready for your next message.");
  });
}
