import * as path from "node:path";
import { createExecutor, listExecutors } from "../lib/executor.ts";
import "../lib/executors/index.ts";
import { readGoal, runGoalCheck } from "../lib/goal.ts";
import { PROJECT_NAME_RE } from "../lib/security.ts";
import { newInstanceId, tick, type TickResult } from "../lib/supervisor.ts";
import { openStore } from "../lib/store.ts";
import { createHandoff } from "../lib/vault.ts";

function parseArgs(args: string[]): { project?: string; flags: Record<string, string> } {
  const flags: Record<string, string> = {};
  let project: string | undefined;
  for (let i = 0; i < args.length; i++) {
    const a = args[i]!;
    if (a === "--once") flags.once = "true";
    else if (a.startsWith("--")) flags[a.slice(2)] = args[++i] ?? "";
    else if (project === undefined) project = a;
  }
  return { project, flags };
}

function describe(r: TickResult): string {
  switch (r.action) {
    case "waiting_on_human":
      return `waiting_on_human (${r.reasons.join(", ")})`;
    case "halted":
      return `halted: ${r.reason}`;
    case "busy":
      return `busy (claimed by ${r.owner})`;
    case "cycle":
      return `cycle task=${r.taskId} ${r.aborted ? "aborted" : r.ok ? "ok" : "failed"}: ${r.summary}`;
    default:
      return r.action;
  }
}

export async function superviseMain(args: string[]): Promise<number> {
  const { project, flags } = parseArgs(args);
  if (process.getuid?.() === 0) throw new Error("refusing to run the supervisor as root");
  if (!project || !PROJECT_NAME_RE.test(project)) throw new Error("usage: narada supervise <project> [--root <repo>] [--executor fake|<name>] [--once] [--interval 30]");
  const executor = createExecutor(flags.executor || "fake");
  if (!executor) throw new Error(`unknown executor "${flags.executor}". Registered: ${listExecutors().join(", ")}`);
  const root = path.resolve(flags.root || process.cwd());
  const interval = Math.max(1, Number(flags.interval ?? 30) || 30);
  const once = flags.once === "true";

  const store = openStore();
  const startEventId = (store.db.query("SELECT COALESCE(MAX(id), 0) AS n FROM events WHERE project = ?").get(project) as { n: number }).n;
  const session = { startedAtMs: Date.now(), startEventId };
  const instance = newInstanceId();

  const stop = new AbortController();
  const onSignal = () => stop.abort();
  process.on("SIGINT", onSignal);
  process.on("SIGTERM", onSignal);

  let code = 0;
  while (!stop.signal.aborted) {
    const goal = readGoal(root);
    if (goal.warning) console.error(`supervise: ${goal.warning}`);
    const result = await tick({
      store,
      project,
      root,
      executor,
      goal,
      runGoal: (cmd, cwd) => runGoalCheck(cmd, cwd),
      clock: () => Date.now(),
      session,
      instance,
      signal: stop.signal,
      writeHandoff: (h) => {
        createHandoff({ projectName: h.project, toAgent: h.to, fromAgent: h.from ?? "Supervisor", summary: h.summary, nextSteps: h.nextSteps, notes: h.packet });
      },
    });
    console.log(`[${new Date().toISOString()}] ${project}: ${describe(result)}`);
    if (result.action === "halted") code = 2;
    if (once || result.action === "goal_passed" || result.action === "halted") break;
    await new Promise<void>((resolve) => {
      const t = setTimeout(resolve, interval * 1000);
      stop.signal.addEventListener("abort", () => (clearTimeout(t), resolve()), { once: true });
    });
  }
  process.off("SIGINT", onSignal);
  process.off("SIGTERM", onSignal);
  return code;
}

export const superviseCommand = {
  name: "supervise",
  help: "narada supervise <project> [--root <repo>] [--executor fake|<name>] [--once] [--interval 30]   Drive a project to its goal check",
  async run(args: string[]) {
    const code = await superviseMain(args);
    if (code) process.exit(code);
  },
};

export const supervisorCommand = {
  name: "supervisor",
  help: "narada supervisor <project> [--root <repo>] [--executor fake|<name>] [--once] [--interval 30]   Alias for narada supervise",
  async run(args: string[]) {
    const code = await superviseMain(args);
    if (code) process.exit(code);
  },
};

export const commands = [superviseCommand, supervisorCommand];
export const command = superviseCommand;
