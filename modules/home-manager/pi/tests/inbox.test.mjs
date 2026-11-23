import assert from "node:assert/strict";
import { mkdtemp, rm } from "node:fs/promises";
import { mkdirSync, writeFileSync, existsSync, readdirSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import test from "node:test";
import { execFileSync } from "node:child_process";

const { default: inbox, drain, formatMessage } = await import("../extensions/inbox.js");

function fakePi() {
  const handlers = {}, sent = [];
  return { handlers, sent,
    on: (n, f) => { handlers[n] = f; },
    sendUserMessage: (t, o) => sent.push([t, o]),
    setEditorText: () => assert.fail("editor must not be touched"),
  };
}

test("formats label", () => {
  assert.equal(formatMessage({ from: "wm-a", text: "hi" }), "[from wm-a]\nhi");
  assert.equal(formatMessage({ from: "a]\nb", text: "x" }), "[from a  b]\nx");
});

test("drain delivers in order and deletes", async () => {
  const dir = await mkdtemp(join(tmpdir(), "inbox-"));
  writeFileSync(join(dir, "2.json"), JSON.stringify({ from: "b", text: "two" }));
  writeFileSync(join(dir, "1.json"), JSON.stringify({ from: "a", text: "one" }));
  writeFileSync(join(dir, "pid"), "1");
  const got = [];
  assert.equal(drain(dir, t => got.push(t)), 2);
  assert.deepEqual(got, ["[from a]\none", "[from b]\ntwo"]);
  assert.deepEqual(readdirSync(dir), ["pid"]);
  await rm(dir, { recursive: true });
});

test("extension queues via steer while streaming, never editor", async () => {
  const rt = await mkdtemp(join(tmpdir(), "inbox-rt-"));
  const env = { XDG_RUNTIME_DIR: rt, TMUX_PANE: "%7" };
  const pi = fakePi();
  inbox(pi, env);
  pi.handlers.session_start();
  const dir = join(rt, "pi-inbox", "%7");
  assert.ok(existsSync(join(dir, "pid")));
  pi.handlers.agent_start();
  writeFileSync(join(dir, "1.json"), JSON.stringify({ from: "x", text: "yo" }));
  await new Promise(r => setTimeout(r, 300));
  assert.deepEqual(pi.sent, [["[from x]\nyo", { deliverAs: "steer" }]]);
  pi.handlers.agent_end();
  writeFileSync(join(dir, "2.json"), JSON.stringify({ from: "y", text: "idle" }));
  await new Promise(r => setTimeout(r, 300));
  assert.equal(pi.sent[1][1], undefined);
  pi.handlers.session_shutdown();
  assert.ok(!existsSync(dir));
  await rm(rt, { recursive: true });
});

test("no-op without tmux pane", () => {
  const pi = fakePi();
  inbox(pi, {});
  assert.deepEqual(pi.handlers, {});
});

test("pi-send script writes to live inbox", async () => {
  const rt = await mkdtemp(join(tmpdir(), "inbox-sh-"));
  const dir = join(rt, "pi-inbox", "%9");
  mkdirSync(dir, { recursive: true });
  writeFileSync(join(dir, "pid"), String(process.pid));
  execFileSync("bash", [new URL("../scripts/pi-send.sh", import.meta.url).pathname, "%9", "hello"],
    { env: { ...process.env, XDG_RUNTIME_DIR: rt, PI_SEND_FROM: "me", TMUX_PANE: "" } });
  const files = readdirSync(dir).filter(n => n.endsWith(".json"));
  const got = [];
  drain(dir, t => got.push(t));
  assert.equal(files.length, 1);
  assert.deepEqual(got, ["[from me]\nhello"]);
  await rm(rt, { recursive: true });
});

test("auto done notice: sent once, skipped if reported, never for notices", async () => {
  const rt = await mkdtemp(join(tmpdir(), "inbox-n-"));
  const env = { XDG_RUNTIME_DIR: rt, TMUX_PANE: "%5" };
  const notes = [];
  const pi = fakePi();
  inbox(pi, env, (to, text) => notes.push([to, text]));
  pi.handlers.session_start();
  const dir = join(rt, "pi-inbox", "%5");
  const put = (n, from, text) => writeFileSync(join(dir, n + ".json"), JSON.stringify({ from, text }));
  put(1, "wm-a", "do it"); put(2, "wm-a", "again"); put(3, "wm-b", "x"); put(4, "wm-c", "[auto-notice] done");
  await new Promise(r => setTimeout(r, 300));
  pi.handlers.tool_call({ input: { command: "pi-send b 'report'" } });
  pi.handlers.agent_end();
  assert.equal(notes.length, 1);
  assert.equal(notes[0][0], "wm-a");
  assert.ok(notes[0][1].startsWith("[auto-notice]"));
  pi.handlers.agent_end();
  assert.equal(notes.length, 1);
  pi.handlers.session_shutdown();
  await rm(rt, { recursive: true });
});
