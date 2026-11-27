import assert from "node:assert/strict";
import { mkdtempSync, mkdirSync, readFileSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import test from "node:test";
import { register } from "node:module";

// Stub the pi-tui peer dependency, which is only present inside pi.
register("data:text/javascript," + encodeURIComponent(`
export async function resolve(s, c, n) {
  if (s === "@earendil-works/pi-tui") return { url: "data:text/javascript,export const parseColor=(c)=>c;", shortCircuit: true };
  return n(s, c);
}`));

const dir = mkdtempSync(join(tmpdir(), "role-"));
mkdirSync(join(dir, "prompts"));
writeFileSync(join(dir, "roles.json"), JSON.stringify(["assistant", "build"]));
writeFileSync(join(dir, "role-models.json"), JSON.stringify({ build: { provider: "p", modelId: "m" } }));
for (const r of ["assistant", "build"]) writeFileSync(join(dir, "prompts", r + ".md"), r + " prompt");
process.env.PI_CODING_AGENT_DIR = dir;
for (const k of ["PI_SUBAGENT_CHILD", "PI_SUBAGENT_AGENT", "PI_SUBAGENT_SESSION", "PI_SUBAGENT_ID"]) delete process.env[k];
const { default: ext } = await import("../extensions/role-switch.js");

async function start(piRole, branch = []) {
  if (piRole === undefined) delete process.env.PI_ROLE; else process.env.PI_ROLE = piRole;
  const h = {}, notes = [], entries = [], models = [];
  const pi = {
    registerCommand() {}, registerShortcut() {},
    on: (n, f) => { h[n] = f; },
    appendEntry: (t, d) => entries.push([t, d]),
    setModel: async (m) => { models.push(m.id); return true; },
    setThinkingLevel() {},
  };
  ext(pi);
  let status;
  const ctx = {
    sessionManager: { getBranch: () => branch },
    modelRegistry: { getAvailable: () => [{ provider: "p", id: "m" }] },
    ui: { notify: (m, l) => notes.push([m, l]), setStatus: (_k, v) => { status = v; }, theme: { style: (t) => t } },
  };
  await h.session_start({}, ctx);
  const ev = await h.before_agent_start({ systemPrompt: "base" });
  return { notes, entries, models, status, prompt: ev.systemPrompt };
}

test("PI_ROLE valid applies prompt, model, persists", async () => {
  const r = await start("build");
  assert.match(r.prompt, /Active primary role: build/);
  assert.deepEqual(r.models, ["m"]);
  assert.deepEqual(r.entries, [["nix-primary-role", { role: "build" }]]);
});

test("PI_ROLE invalid falls back with notify", async () => {
  const r = await start("nope");
  assert.match(r.prompt, /Active primary role: assistant/);
  assert.equal(r.notes.length, 1);
  assert.equal(r.models.length, 0);
});

test("saved role wins over PI_ROLE; unset keeps default", async () => {
  const saved = [{ type: "custom", customType: "nix-primary-role", data: { role: "assistant" } }];
  assert.match((await start("build", saved)).prompt, /role: assistant/);
  assert.match((await start(undefined)).prompt, /role: assistant/);
});

test("fresh session applies the default role's model; resumed sessions keep theirs", async () => {
  const file = join(dir, "role-models.json");
  const original = readFileSync(file, "utf8");
  writeFileSync(file, JSON.stringify({ assistant: { provider: "p", modelId: "m" } }));
  try {
    const fresh = await start(undefined);
    assert.deepEqual(fresh.models, ["m"]);
    assert.deepEqual(fresh.entries, [["nix-primary-role", { role: "assistant" }]]);
    // Pi writes model/thinking entries before session_start; still a new session.
    const bootstrap = [{ type: "model_change" }, { type: "thinking_level_change" }];
    assert.deepEqual((await start(undefined, bootstrap)).models, ["m"]);
    const resumed = await start(undefined, [...bootstrap, { type: "message" }]);
    assert.deepEqual(resumed.models, []);
    assert.deepEqual(resumed.entries, []);
  } finally {
    writeFileSync(file, original);
  }
});

test("subagent child skipped", async () => {
  process.env.PI_SUBAGENT_CHILD = "1";
  const h = {};
  ext({ on: (n) => { h[n] = 1; }, registerCommand() { h.c = 1; }, registerShortcut() {} });
  delete process.env.PI_SUBAGENT_CHILD;
  assert.deepEqual(h, {});
});
