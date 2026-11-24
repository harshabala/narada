export interface AvSession {
  id: string;
  agent: string;
  project: string | null;
  startedAt: string;
  endedAt: string | null;
  model: string | null;
  inputTokens: number;
  outputTokens: number;
  cacheReadTokens: number;
  cacheWriteTokens: number;
  toolCalls: number | null;
  url: string | null;
}

const TIMEOUT_MS = 10_000;

function run(cmd: string[], env?: Record<string, string | undefined>) {
  return Bun.spawnSync({ cmd, env: env ?? process.env, timeout: TIMEOUT_MS });
}

export function agentsviewStatus(opts: { env?: Record<string, string | undefined> } = {}): {
  installed: boolean;
  version: string | null;
  daemon: boolean;
} {
  try {
    const version = run(["agentsview", "version"], opts.env);
    if (version.exitCode !== 0) return { installed: false, version: null, daemon: false };
    const daemon = run(["agentsview", "daemon", "status"], opts.env);
    const text = version.stdout.toString().trim();
    return { installed: true, version: text || null, daemon: daemon.exitCode === 0 };
  } catch {
    return { installed: false, version: null, daemon: false };
  }
}

export function agentsviewSessions(opts: {
  since: string;
  agent?: string;
  project?: string;
  env?: Record<string, string | undefined>;
}): AvSession[] | null {
  try {
    const cmd = ["agentsview", "session", "list", "--json", "--since", opts.since];
    if (opts.agent) cmd.push("--agent", opts.agent);
    if (opts.project) cmd.push("--project", opts.project);
    const result = run(cmd, opts.env);
    if (result.exitCode !== 0) return null;
    const parsed = JSON.parse(jsonObject(result.stdout.toString())) as unknown;
    const rows = Array.isArray(parsed)
      ? parsed
      : parsed && typeof parsed === "object" && Array.isArray((parsed as { sessions?: unknown }).sessions)
        ? (parsed as { sessions: unknown[] }).sessions
        : null;
    if (!rows) return null;
    return rows.flatMap((row) => {
      const mapped = mapRow(row);
      return mapped ? [mapped] : [];
    });
  } catch {
    return null;
  }
}

function mapRow(row: unknown): AvSession | null {
  if (!row || typeof row !== "object") return null;
  const value = row as Record<string, unknown>;
  if (typeof value.id !== "string") return null;
  return {
    id: value.id,
    agent: typeof value.agent === "string" ? value.agent : "unknown",
    project: typeof value.project === "string" ? value.project : null,
    startedAt: stringField(value, "startedAt", "started_at"),
    endedAt: stringOrNull(value, "endedAt", "ended_at"),
    model: stringOrNull(value, "model"),
    inputTokens: numberOrZero(value.inputTokens ?? value.input_tokens),
    outputTokens: numberOrZero(value.outputTokens ?? value.output_tokens ?? value.total_output_tokens),
    cacheReadTokens: numberOrZero(value.cacheReadTokens ?? value.cache_read_tokens),
    cacheWriteTokens: numberOrZero(value.cacheWriteTokens ?? value.cache_write_tokens),
    toolCalls: typeof value.toolCalls === "number" ? value.toolCalls : typeof value.tool_calls === "number" ? value.tool_calls : null,
    url: stringOrNull(value, "url", "web_url"),
  };
}

function numberOrZero(value: unknown): number {
  return typeof value === "number" ? value : 0;
}

function stringField(value: Record<string, unknown>, ...keys: string[]): string {
  for (const key of keys) if (typeof value[key] === "string") return value[key];
  return "";
}

function stringOrNull(value: Record<string, unknown>, ...keys: string[]): string | null {
  for (const key of keys) if (typeof value[key] === "string") return value[key];
  return null;
}

function jsonObject(text: string): string {
  const start = text.indexOf("{");
  const list = text.indexOf("[");
  const at = start === -1 ? list : list === -1 ? start : Math.min(start, list);
  return at === -1 ? text : text.slice(at);
}
