import assert from "node:assert/strict";
import test from "node:test";

process.env.TMUX_PANE = "%1";
const { default: ext } = await import("../extensions/workmux-waiting.js");

function setup() {
  const handlers = {}, calls = [];
  ext({
    on: (n, f) => { handlers[n] = f; },
    exec: async (cmd, args) => { calls.push(args[1]); return { code: 0 }; },
  });
  return { handlers, calls };
}

test("waiting while question open, working after", async () => {
  const { handlers, calls } = setup();
  await handlers.tool_execution_start({ toolName: "bash", toolCallId: "x" });
  await handlers.tool_execution_start({ toolName: "ask_user_question", toolCallId: "a" });
  await handlers.tool_execution_end({ toolName: "ask_user_question", toolCallId: "a" });
  await handlers.tool_execution_end({ toolName: "bash", toolCallId: "x" });
  assert.deepEqual(calls, ["waiting", "working"]);
});

test("parallel questions resume only after the last", async () => {
  const { handlers, calls } = setup();
  for (const id of ["a", "b"]) await handlers.tool_execution_start({ toolName: "ask_user_question", toolCallId: id });
  await handlers.tool_execution_end({ toolName: "ask_user_question", toolCallId: "a" });
  await handlers.tool_execution_end({ toolName: "ask_user_question", toolCallId: "b" });
  assert.deepEqual(calls, ["waiting", "working"]);
});
