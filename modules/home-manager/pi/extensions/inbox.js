import { mkdirSync, writeFileSync, readdirSync, readFileSync, unlinkSync, rmSync, watch, existsSync } from "node:fs";
import { join } from "node:path";
import { tmpdir } from "node:os";
import { execFile } from "node:child_process";

export const NOTICE_MARK = "[auto-notice]";
export const isNotice = text => String(text ?? "").trimStart().startsWith(NOTICE_MARK);

export function inboxRoot(env = process.env) {
  return join(env.XDG_RUNTIME_DIR || tmpdir(), "pi-inbox");
}

export function formatMessage(msg) {
  const from = String(msg.from || "unknown").replace(/[\]\r\n]/g, " ").trim() || "unknown";
  return `[from ${from}]\n${String(msg.text ?? "")}`;
}

// Drain *.json files in dir (sorted), deliver each via queued user message, delete.
export function drain(dir, deliver) {
  let names;
  try { names = readdirSync(dir).filter(n => n.endsWith(".json")).sort(); } catch { return 0; }
  let count = 0;
  for (const name of names) {
    const file = join(dir, name);
    let msg;
    try { msg = JSON.parse(readFileSync(file, "utf8")); } catch { continue; }
    try { unlinkSync(file); } catch { continue; }
    deliver(formatMessage(msg), msg);
    count++;
  }
  return count;
}

const norm = l => String(l).replace(/^wm-/, "");
export function sendsTo(command, label) {
  const c = String(command ?? "");
  if (!/\bpi-send\b/.test(c)) return false;
  const l = norm(label);
  return c.includes(label) || c.includes(l) || c.includes("wm-" + l);
}

export default function (pi, env = process.env, send = (to, text) => execFile("pi-send", [to, text], () => {})) {
  const pane = env.TMUX_PANE;
  if (!pane) return;
  const dir = join(inboxRoot(env), pane);
  let watcher, timer, idle = true;

  const senders = new Set(); // non-notice senders awaiting a done notice
  const reported = new Set(); // senders pi-sent to during this turn
  const deliver = (text, msg) => {
    if (msg && !isNotice(msg.text) && msg.from) senders.add(String(msg.from));
    // Queued: steer while streaming, immediate turn when idle. Never writes to the editor.
    pi.sendUserMessage(text, idle ? undefined : { deliverAs: "steer" });
  };
  const pump = () => drain(dir, deliver);

  pi.on("agent_start", () => { idle = false; });
  pi.on("tool_call", event => {
    const cmd = event?.input?.command;
    if (!cmd) return;
    for (const s of senders) if (sendsTo(cmd, s)) reported.add(s);
  });
  pi.on("agent_end", () => {
    idle = true;
    const todo = [...senders].filter(s => !reported.has(s));
    senders.clear(); reported.clear();
    for (const s of todo) {
      try { send(s, `${NOTICE_MARK} done: finished my turn on your last message; no explicit report was sent.`); } catch {}
    }
  });
  pi.on("session_start", () => {
    mkdirSync(dir, { recursive: true });
    writeFileSync(join(dir, "pid"), String(process.pid));
    try { watcher = watch(dir, pump); } catch {}
    timer = setInterval(pump, 2000);
    timer.unref?.();
    pump();
  });
  pi.on("session_shutdown", () => {
    watcher?.close(); clearInterval(timer);
    if (existsSync(dir)) rmSync(dir, { recursive: true, force: true });
  });
}
