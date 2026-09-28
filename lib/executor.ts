import type { EventType } from "./store.ts";

export interface ExecutorRunInput {
  project: string;
  taskId: string;
  taskTitle: string;
  claimId: string;
  packet: string;
  cwd: string;
  env: Record<string, string>;
  signal: AbortSignal;
}

export interface ExecutorResult {
  ok: boolean;
  summary: string;
  artifacts?: string[];
}

export interface Executor {
  name: string;
  run(input: ExecutorRunInput, emit: (type: EventType, summary: string, payload?: unknown) => void): Promise<ExecutorResult>;
}

type Emit = (type: EventType, summary: string, payload?: unknown) => void;

export type FakeMode = "ok" | "fail" | "hang";

export class FakeExecutor implements Executor {
  readonly name = "fake";
  constructor(
    private mode: FakeMode = parseMode(process.env.NARADA_FAKE_EXECUTOR_MODE),
    private delayMs: number = Math.max(0, Number(process.env.NARADA_FAKE_EXECUTOR_DELAY_MS) || 0),
  ) {}

  async run(input: ExecutorRunInput, emit: Emit): Promise<ExecutorResult> {
    emit("progress", `fake executor started: ${input.taskTitle}`);
    if (this.mode === "hang") {
      await new Promise<void>((resolve) => {
        if (input.signal.aborted) return resolve();
        input.signal.addEventListener("abort", () => resolve(), { once: true });
      });
      return { ok: false, summary: "fake executor aborted while hanging" };
    }
    if (this.delayMs) await new Promise((r) => setTimeout(r, this.delayMs));
    if (this.mode === "fail") return { ok: false, summary: "fake executor failed as configured" };
    return { ok: true, summary: `fake executor completed: ${input.taskTitle}` };
  }
}

function parseMode(raw: string | undefined): FakeMode {
  return raw === "fail" || raw === "hang" ? raw : "ok";
}

const registry = new Map<string, () => Executor>();

export function registerExecutor(name: string, factory: () => Executor): void {
  registry.set(name, factory);
}

export function listExecutors(): string[] {
  return [...registry.keys()].sort();
}

export function createExecutor(name: string): Executor | null {
  return registry.get(name)?.() ?? null;
}

registerExecutor("fake", () => new FakeExecutor());
