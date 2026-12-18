// /goal <objective> | pause | resume | clear
// Persisted state (per-branch custom entries) is separate from live authorization: only an explicit
// /goal set or resume arms automatic continuation. Reopen, branch change, abort, wait, failures disarm.
// Reviewer text never reaches the tool-enabled agent; only its verdict controls continuation.

export const ENTRY = "goal-state";
export const MAX_CONTINUATIONS = 20; // per activation (set or resume)
export const REVIEW_TIMEOUT_MS = 45_000; // Escape cannot cancel the review: Pi has no active run signal at agent_before_settle
const MAX_OBJECTIVE = 4000;
const MAX_MESSAGES = 16;
const MAX_PART_CHARS = 3000;
const MAX_TRANSCRIPT_CHARS = 40_000;

export const REVIEW_SYSTEM = [
  "You review progress on a coding-agent goal. You have no tools and cannot change anything.",
  "Judge only from the objective and the transcript excerpt. Do not trust claims of success that the transcript does not support.",
  'Reply with one JSON object and nothing else: {"verdict":"achieved"|"continue"|"wait","reason":"<one sentence>","next":"<one concrete next step, only for continue>"}.',
  '"achieved": the objective is demonstrably complete.',
  '"continue": more work is possible without the user and the agent is not stuck.',
  '"wait": the agent needs user input, a decision, a credential, or is blocked or repeating itself.',
].join("\n");

// Latest goal-state on the active branch; "cleared" and absent both mean no goal.
export function goalFromBranch(branch) {
  let goal = null;
  for (const e of branch ?? []) {
    if (e?.type !== "custom" || e.customType !== ENTRY || !e.data) continue;
    goal = e.data.status === "cleared" ? null : e.data;
  }
  return goal;
}

export function parseCommand(args) {
  const text = String(args ?? "").trim();
  if (!text) return { kind: "status" };
  const word = text.toLowerCase();
  if (word === "pause" || word === "resume" || word === "clear") return { kind: word };
  return { kind: "set", objective: text.slice(0, MAX_OBJECTIVE) };
}

export function parseVerdict(text) {
  const raw = String(text ?? "");
  const start = raw.indexOf("{");
  const end = raw.lastIndexOf("}");
  if (start < 0 || end <= start) return null;
  try {
    const v = JSON.parse(raw.slice(start, end + 1));
    if (!["achieved", "continue", "wait"].includes(v?.verdict)) return null;
    return { verdict: v.verdict, reason: String(v.reason ?? "").slice(0, 500), next: String(v.next ?? "").slice(0, 1000) };
  } catch { return null; }
}

function partText(content) {
  if (typeof content === "string") return content;
  return (Array.isArray(content) ? content : []).map(p => {
    if (p?.type === "text") return p.text;
    if (p?.type === "toolCall") return `[tool call ${p.name} ${JSON.stringify(p.arguments ?? {})}]`;
    return "";
  }).filter(Boolean).join("\n");
}

export function renderTranscript(messages) {
  const clip = s => (s.length > MAX_PART_CHARS ? `${s.slice(0, MAX_PART_CHARS)}…[truncated]` : s);
  const lines = (messages ?? []).slice(-MAX_MESSAGES).map(m => `## ${m.role}\n${clip(partText(m.content))}`);
  let out = lines.join("\n\n");
  if (out.length > MAX_TRANSCRIPT_CHARS) out = out.slice(-MAX_TRANSCRIPT_CHARS);
  return out;
}

export function lastAssistant(messages) {
  for (let i = (messages?.length ?? 0) - 1; i >= 0; i--) if (messages[i]?.role === "assistant") return messages[i];
  return null;
}

const kickoff = goal => `Work toward this goal until it is complete:\n\n${goal.objective}\n\nWhen you believe it is done, say what you verified. If you need input from me, ask.`;
const newId = () => `${Date.now().toString(36)}-${Math.random().toString(36).slice(2, 8)}`;

export default function (pi, env = process.env) {
  if (env.PI_SUBAGENT_ID) return;

  // Live authorization, in memory only. Never restored from the session file.
  let armed = null; // goal id allowed to continue automatically
  let generation = 0; // bumped on every disarm; invalidates in-flight reviews
  let lastDigest = "";
  let reviewing = false;

  const disarm = () => { armed = null; generation++; lastDigest = ""; };
  const save = data => pi.appendEntry(ENTRY, { ...data, updatedAt: Date.now() });
  const current = ctx => goalFromBranch(ctx.sessionManager.getBranch());
  const say = (ctx, text, level = "info") => { if (ctx.hasUI) ctx.ui.notify(text, level); };
  const status = (ctx, g) => ctx.ui?.setStatus?.("goal", !g || g.status === "achieved" ? undefined
    : g.status === "active" && armed !== g.id ? "goal: active (idle, /goal resume to rearm)" : `goal: ${g.status}`);
  const describe = g => g
    ? `Goal (${g.status}${g.status === "active" && armed !== g.id ? ", not armed" : ""}): ${g.objective}${g.reason ? `\nLast review: ${g.reason}` : ""}`
    : "No goal set. Use /goal <objective>.";
  const busy = ctx => !ctx.isIdle() || ctx.hasPendingMessages();

  pi.registerCommand("goal", {
    description: "Set a goal and keep working until a reviewer confirms it: /goal <objective> | pause | resume | clear",
    getArgumentCompletions: prefix => {
      const items = ["pause", "resume", "clear"].filter(w => w.startsWith(prefix)).map(w => ({ value: w, label: w }));
      return items.length ? items : null;
    },
    handler: async (args, ctx) => {
      const cmd = parseCommand(args);
      const g = current(ctx);
      if (cmd.kind === "status") return say(ctx, describe(g));
      if (cmd.kind === "clear") {
        disarm();
        if (g) save({ ...g, status: "cleared" });
        status(ctx, null);
        return say(ctx, g ? "Goal cleared." : "No goal to clear.");
      }
      if (cmd.kind === "pause") {
        disarm();
        if (!g || g.status !== "active") return say(ctx, g ? `Goal is ${g.status}.` : "No goal to pause.", "warning");
        save({ ...g, status: "paused" });
        status(ctx, { ...g, status: "paused" });
        return say(ctx, "Goal paused.");
      }
      // set / resume start a run, so refuse while anything is running or queued: no stale kickoff.
      if (busy(ctx)) return say(ctx, "Agent is busy. Wait until it is idle, then run /goal again.", "warning");
      if (cmd.kind === "resume") {
        if (!g || g.status === "achieved" || (g.status === "active" && armed === g.id)) {
          return say(ctx, !g ? "No goal to resume." : g.status === "achieved" ? "Goal already achieved." : "Goal is already armed.", "warning");
        }
        disarm();
        const next = { ...g, status: "active", continuations: 0, reason: undefined };
        save(next);
        armed = next.id;
        status(ctx, next);
        say(ctx, "Goal resumed.");
        return pi.sendUserMessage(kickoff(next));
      }
      disarm();
      const goal = { id: newId(), objective: cmd.objective, status: "active", continuations: 0 };
      save(goal);
      armed = goal.id;
      status(ctx, goal);
      say(ctx, `Goal set: ${goal.objective}`);
      pi.sendUserMessage(kickoff(goal));
    },
  });

  // Display only. Reopen and branch changes revoke authorization and never start a run.
  const revoke = (_e, ctx) => { disarm(); status(ctx, current(ctx)); };
  pi.on("session_start", revoke);
  pi.on("session_tree", revoke);
  pi.on("session_shutdown", () => disarm());

  // Abort (Escape): persist paused so the next run needs an explicit resume.
  pi.on("agent_settled", (event, ctx) => {
    if (!event.aborted) return;
    const g = current(ctx);
    const wasArmed = g && armed === g.id;
    disarm();
    if (wasArmed && g.status === "active") {
      save({ ...g, status: "paused", reason: "aborted" });
      status(ctx, { ...g, status: "paused" });
    }
  });

  pi.on("agent_before_settle", async (event, ctx) => {
    const goal = current(ctx);
    if (!goal || goal.status !== "active" || armed !== goal.id) return;
    if (event.outcome !== "completed") { disarm(); return; }
    if (reviewing) return;
    const last = lastAssistant(event.context?.llmMessages);
    if (!last || last.stopReason === "error" || last.stopReason === "aborted") { disarm(); return; }

    const stop = (reason, level = "warning", why = reason) => {
      disarm();
      say(ctx, `Goal paused: ${reason}`, level);
      return { entries: [...event.entries, { type: "custom", customType: ENTRY, data: { ...goal, status: "paused", reason: why, updatedAt: Date.now() } }] };
    };
    // Unrelated input already queued: the user is steering. Stop and require an explicit resume.
    const queued = () => stop("new input is queued. Use /goal resume to rearm.", "info", "paused: new input queued");
    if (ctx.hasPendingMessages()) return queued();
    if ((goal.continuations ?? 0) >= MAX_CONTINUATIONS) return stop(`reached ${MAX_CONTINUATIONS} automatic continuations. Use /goal resume to allow more.`);
    if (!ctx.model) return stop("no model available for review.");

    const gen = generation;
    const leaf = ctx.sessionManager.getLeafId?.();
    reviewing = true;
    let verdict = null;
    let failure = "";
    try {
      const signal = AbortSignal.any([...(ctx.signal ? [ctx.signal] : []), AbortSignal.timeout(REVIEW_TIMEOUT_MS)]);
      const reply = await ctx.modelRegistry.complete(ctx.model, {
        systemPrompt: REVIEW_SYSTEM,
        messages: [{
          role: "user", timestamp: Date.now(),
          content: [{ type: "text", text: `Objective:\n${goal.objective}\n\nTranscript excerpt (most recent last):\n${renderTranscript(event.context?.llmMessages)}` }],
        }],
      }, { signal, maxTokens: 400 });
      if (reply.stopReason === "error" || reply.stopReason === "aborted") failure = reply.errorMessage || reply.stopReason;
      else verdict = parseVerdict(partText(reply.content));
      if (!verdict && !failure) failure = "unparseable reviewer reply";
    } catch (error) {
      failure = error?.message ?? String(error);
    } finally {
      reviewing = false;
    }

    // Recheck authorization after the await: activation, branch and queued input may have changed.
    const now = current(ctx);
    if (gen !== generation || armed !== goal.id || !now || now.id !== goal.id || now.status !== "active"
      || ctx.signal?.aborted || ctx.sessionManager.getLeafId?.() !== leaf) {
      return; // stale or interrupted: propose nothing (agent_settled/revoke already handled disarm)
    }
    if (ctx.hasPendingMessages()) return queued();
    if (!verdict) return stop(`review failed (${failure}). Use /goal resume to retry.`, "warning", `review failed: ${failure}`);

    if (verdict.verdict === "achieved") {
      disarm();
      say(ctx, `Goal achieved: ${verdict.reason}`);
      status(ctx, null);
      return { entries: [...event.entries, { type: "custom", customType: ENTRY, data: { ...goal, status: "achieved", reason: verdict.reason, updatedAt: Date.now() } }] };
    }
    if (verdict.verdict === "wait") return stop(`waiting on you: ${verdict.reason}. Use /goal resume when ready.`, "info", `waiting: ${verdict.reason}`);

    const digest = partText(last.content).slice(-500);
    if (digest && digest === lastDigest) return stop("the agent repeated itself without progress.");
    lastDigest = digest;

    const next = { ...goal, continuations: (goal.continuations ?? 0) + 1, reason: verdict.reason, updatedAt: Date.now() };
    return {
      entries: [
        ...event.entries,
        { type: "custom", customType: ENTRY, data: next },
        {
          // Fixed text plus the user's own objective. Reviewer output is never forwarded.
          type: "custom_message", customType: "goal-continue", display: true,
          content: `Goal not yet complete (${next.continuations}/${MAX_CONTINUATIONS}). Objective: ${goal.objective}\nContinue working toward it. If you need my input, ask instead of guessing.`,
        },
      ],
      continue: true,
    };
  });
}
