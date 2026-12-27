// Local OpenTelemetry OTLP/HTTP JSON receiver (127.0.0.1:4318 only).
//
// PRIVACY INVARIANT:
// Only allow-listed metadata and numeric counters are persisted in `model_calls`.
// Prompt text, responses, file bodies, and unknown attributes are dropped unconditionally.
// Every stored string is capped at 200 characters.

import type { Store } from "./store.ts";

export const DEFAULT_OTEL_PORT = 4318;
export const OTEL_MAX_BODY_BYTES = 10 * 1024 * 1024;
export const OTEL_RETENTION_DAYS = 90;
const MAX_STR = 200;

export const ALLOWED_OTEL_EVENTS = new Set([
  "claude_code.api_request",
  "claude_code.tool_result",
  "codex.api_request",
  "codex.tool_result",
  "gen_ai.chat",
  "gen_ai.execute_tool",
]);

export interface ModelCallRow {
  id: number;
  session_id: string;
  agent: string;
  ts: string;
  model: string;
  input: number;
  output: number;
  cache_read: number;
  cache_write: number;
  cost_usd: number;
  duration_ms: number;
  tool: string;
  kind: string;
}

export const CLAUDE_OTEL_SETTINGS_SNIPPET = JSON.stringify(
  {
    env: {
      CLAUDE_CODE_ENABLE_TELEMETRY: "1",
      OTEL_LOGS_EXPORTER: "otlp",
      OTEL_EXPORTER_OTLP_PROTOCOL: "http/json",
      OTEL_EXPORTER_OTLP_ENDPOINT: "http://127.0.0.1:4318",
    },
  },
  null,
  2,
);

const clip = (val: unknown): string => {
  if (typeof val !== "string" && typeof val !== "number" && typeof val !== "boolean") return "";
  return String(val).replace(/[\u0000-\u001f\u007f]+/g, " ").trim().slice(0, MAX_STR);
};

const toNum = (val: unknown): number => {
  const n = typeof val === "string" ? Number(val) : (typeof val === "number" ? val : NaN);
  return Number.isFinite(n) && n >= 0 ? n : 0;
};

const toInt = (val: unknown): number => Math.round(toNum(val));

function extractAttrMap(attrs: unknown): Record<string, unknown> {
  const out: Record<string, unknown> = {};
  if (!Array.isArray(attrs)) return out;
  for (const entry of attrs) {
    if (!entry || typeof entry !== "object") continue;
    const key = typeof (entry as any).key === "string" ? (entry as any).key : "";
    const v = (entry as any).value;
    if (!key || !v || typeof v !== "object") continue;
    if ("stringValue" in v) out[key] = v.stringValue;
    else if ("intValue" in v) out[key] = v.intValue;
    else if ("doubleValue" in v) out[key] = v.doubleValue;
    else if ("boolValue" in v) out[key] = v.boolValue;
  }
  return out;
}

function nanoToIso(timeUnixNano: unknown, fallbackMs: number): string {
  if (typeof timeUnixNano === "string" || typeof timeUnixNano === "number") {
    const raw = Number(timeUnixNano);
    if (Number.isFinite(raw) && raw > 1e12) {
      const ms = raw > 1e15 ? Math.floor(raw / 1e6) : Math.floor(raw);
      const d = new Date(ms);
      if (Number.isFinite(d.getTime())) return d.toISOString();
    }
  }
  return new Date(fallbackMs).toISOString();
}

function agentFromResource(resourceAttrs: Record<string, unknown>, eventName: string): string {
  const svc = String(resourceAttrs["service.name"] ?? "").toLowerCase();
  if (eventName.startsWith("codex") || svc.includes("codex")) return "codex";
  if (svc.includes("grok")) return "grok";
  if (svc.includes("antigravity") || svc.includes("agy") || svc.includes("gemini")) return "antigravity";
  return "claude-code";
}

function insertCall(
  store: Store,
  row: Omit<ModelCallRow, "id">,
): void {
  store.db
    .query(
      `INSERT INTO model_calls (session_id, agent, ts, model, input, output, cache_read, cache_write, cost_usd, duration_ms, tool, kind)
       VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`,
    )
    .run(
      clip(row.session_id) || "unknown",
      clip(row.agent) || "claude-code",
      clip(row.ts),
      clip(row.model),
      toInt(row.input),
      toInt(row.output),
      toInt(row.cache_read),
      toInt(row.cache_write),
      toNum(row.cost_usd),
      toInt(row.duration_ms),
      clip(row.tool),
      clip(row.kind),
    );
}

/**
 * Ingests an OTLP/HTTP JSON `/v1/logs` payload, storing ONLY allow-listed numeric/metadata fields.
 * Returns the number of rows inserted.
 */
export function ingestOtlpLogs(store: Store, body: unknown, nowMs = Date.now()): number {
  if (!body || typeof body !== "object") return 0;
  const resourceLogs = (body as any).resourceLogs;
  if (!Array.isArray(resourceLogs)) return 0;
  let count = 0;

  for (const rl of resourceLogs) {
    if (!rl || typeof rl !== "object") continue;
    const resAttrs = extractAttrMap((rl as any).resource?.attributes);
    const scopeLogs = (rl as any).scopeLogs;
    if (!Array.isArray(scopeLogs)) continue;

    for (const sl of scopeLogs) {
      if (!sl || typeof sl !== "object") continue;
      const records = (sl as any).logRecords;
      if (!Array.isArray(records)) continue;

      for (const rec of records) {
        if (!rec || typeof rec !== "object") continue;
        const attrs = extractAttrMap((rec as any).attributes);
        const eventName = clip(attrs["event.name"] ?? (rec as any).body?.stringValue);
        if (!ALLOWED_OTEL_EVENTS.has(eventName)) continue;

        const kind = eventName.includes("tool") ? "tool_result" : "api_request";
        insertCall(store, {
          session_id: clip(attrs["session.id"] ?? resAttrs["session.id"] ?? "unknown"),
          agent: agentFromResource(resAttrs, eventName),
          ts: nanoToIso((rec as any).timeUnixNano, nowMs),
          model: clip(attrs["model"]),
          input: toInt(attrs["input_tokens"]),
          output: toInt(attrs["output_tokens"]),
          cache_read: toInt(attrs["cache_read_tokens"]),
          cache_write: toInt(attrs["cache_creation_tokens"]),
          cost_usd: toNum(attrs["cost_usd"]),
          duration_ms: toInt(attrs["duration_ms"]),
          tool: clip(attrs["tool_name"]),
          kind,
        });
        count++;
      }
    }
  }
  return count;
}

/**
 * Ingests an OTLP/HTTP JSON `/v1/traces` payload, keeping only allow-listed span metadata and token counts.
 */
export function ingestOtlpTraces(store: Store, body: unknown, nowMs = Date.now()): number {
  if (!body || typeof body !== "object") return 0;
  const resourceSpans = (body as any).resourceSpans;
  if (!Array.isArray(resourceSpans)) return 0;
  let count = 0;

  for (const rs of resourceSpans) {
    if (!rs || typeof rs !== "object") continue;
    const resAttrs = extractAttrMap((rs as any).resource?.attributes);
    const scopeSpans = (rs as any).scopeSpans;
    if (!Array.isArray(scopeSpans)) continue;

    for (const ss of scopeSpans) {
      if (!ss || typeof ss !== "object") continue;
      const spans = (ss as any).spans;
      if (!Array.isArray(spans)) continue;

      for (const span of spans) {
        if (!span || typeof span !== "object") continue;
        const attrs = extractAttrMap((span as any).attributes);
        const spanName = clip((span as any).name);
        const opName = clip(attrs["gen_ai.operation.name"]);
        const isTool = opName === "execute_tool" || spanName.includes("tool");
        const startNano = Number((span as any).startTimeUnixNano);
        const endNano = Number((span as any).endTimeUnixNano);
        const durationMs =
          Number.isFinite(startNano) && Number.isFinite(endNano) && endNano >= startNano
            ? Math.round((endNano - startNano) / 1e6)
            : toInt(attrs["duration_ms"]);

        insertCall(store, {
          session_id: clip(attrs["session.id"] ?? attrs["gen_ai.conversation.id"] ?? (span as any).traceId ?? "unknown"),
          agent: agentFromResource(resAttrs, spanName),
          ts: nanoToIso((span as any).startTimeUnixNano, nowMs),
          model: clip(attrs["gen_ai.request.model"] ?? attrs["gen_ai.response.model"] ?? attrs["model"]),
          input: toInt(attrs["gen_ai.usage.input_tokens"] ?? attrs["input_tokens"]),
          output: toInt(attrs["gen_ai.usage.output_tokens"] ?? attrs["output_tokens"]),
          cache_read: toInt(attrs["gen_ai.usage.cache_read_input_tokens"] ?? attrs["cache_read_tokens"]),
          cache_write: toInt(attrs["gen_ai.usage.cache_creation_input_tokens"] ?? attrs["cache_creation_tokens"]),
          cost_usd: toNum(attrs["cost_usd"]),
          duration_ms: durationMs,
          tool: clip(attrs["gen_ai.tool.name"] ?? attrs["tool_name"] ?? (isTool ? spanName : "")),
          kind: isTool ? "tool_result" : "api_request",
        });
        count++;
      }
    }
  }
  return count;
}

export function listModelCalls(
  store: Store,
  opts?: { sessionId?: string; limit?: number },
): ModelCallRow[] {
  const limit = Math.min(Math.max(Math.floor(opts?.limit ?? 100), 1), 1000);
  if (opts?.sessionId) {
    return store.db
      .query("SELECT * FROM model_calls WHERE session_id = ? ORDER BY ts DESC, id DESC LIMIT ?")
      .all(opts.sessionId, limit) as ModelCallRow[];
  }
  return store.db
    .query("SELECT * FROM model_calls ORDER BY ts DESC, id DESC LIMIT ?")
    .all(limit) as ModelCallRow[];
}

export function countModelCalls(store: Store): number {
  const row = store.db.query("SELECT COUNT(*) AS n FROM model_calls").get() as { n: number } | null;
  return row?.n ?? 0;
}

export function pruneOldModelCalls(store: Store, nowMs = Date.now(), retentionDays = OTEL_RETENTION_DAYS): number {
  const cutoff = new Date(nowMs - retentionDays * 24 * 60 * 60 * 1000).toISOString();
  const res = store.db.query("DELETE FROM model_calls WHERE ts < ?").run(cutoff);
  return res.changes;
}

export function isLoopbackHost(hostHeader: string | null): boolean {
  if (!hostHeader) return true;
  const host = hostHeader.trim().toLowerCase().replace(/^\[/, "").replace(/\].*$/, "").split(":")[0] ?? "";
  return host === "127.0.0.1" || host === "localhost" || host === "::1";
}

export function handleOtlpRequest(
  req: Request,
  store: Store,
  remoteIp?: string | null,
): Promise<Response> | Response {
  const ip = (remoteIp ?? "").trim();
  if (ip && ip !== "127.0.0.1" && ip !== "::1" && ip !== "::ffff:127.0.0.1") {
    return new Response(JSON.stringify({ error: "loopback_only" }), {
      status: 403,
      headers: { "Content-Type": "application/json" },
    });
  }
  const url = new URL(req.url);
  if (!isLoopbackHost(req.headers.get("host") ?? url.host)) {
    return new Response(JSON.stringify({ error: "forbidden_host" }), {
      status: 403,
      headers: { "Content-Type": "application/json" },
    });
  }
  if (req.method === "GET" && url.pathname === "/health") {
    return new Response(JSON.stringify({ name: "narada-otel", status: "active", calls: countModelCalls(store) }), {
      status: 200,
      headers: { "Content-Type": "application/json" },
    });
  }

  if (req.method !== "POST" || (url.pathname !== "/v1/logs" && url.pathname !== "/v1/traces" && url.pathname !== "/v1/metrics")) {
    return new Response(JSON.stringify({ error: "not_found" }), {
      status: 404,
      headers: { "Content-Type": "application/json" },
    });
  }

  const contentLength = Number(req.headers.get("content-length") ?? 0);
  if (contentLength > OTEL_MAX_BODY_BYTES) {
    return new Response(JSON.stringify({ error: "payload_too_large" }), {
      status: 413,
      headers: { "Content-Type": "application/json" },
    });
  }

  return (async () => {
    const rawText = await req.text();
    if (Buffer.byteLength(rawText, "utf8") > OTEL_MAX_BODY_BYTES) {
      return new Response(JSON.stringify({ error: "payload_too_large" }), {
        status: 413,
        headers: { "Content-Type": "application/json" },
      });
    }
    let parsed: unknown;
    try {
      parsed = JSON.parse(rawText);
    } catch {
      return new Response(JSON.stringify({ error: "invalid_json" }), {
        status: 400,
        headers: { "Content-Type": "application/json" },
      });
    }
    const stored =
      url.pathname === "/v1/logs"
        ? ingestOtlpLogs(store, parsed)
        : url.pathname === "/v1/traces"
          ? ingestOtlpTraces(store, parsed)
          : 0; // `/v1/metrics` accepted cleanly as no-op for exporters that push both
    return new Response(JSON.stringify({ partialSuccess: {}, stored }), {
      status: 200,
      headers: { "Content-Type": "application/json" },
    });
  })();
}

export interface OtelServerState {
  listening: boolean;
  port: number;
  error: string | null;
}

export function startOtelServer(
  getStore: () => Store,
  port: number = Number(process.env.NARADA_OTEL_PORT ?? DEFAULT_OTEL_PORT),
): OtelServerState {
  if (!Number.isInteger(port) || port <= 0) {
    return { listening: false, port: DEFAULT_OTEL_PORT, error: "disabled" };
  }
  try {
    Bun.serve({
      port,
      hostname: "127.0.0.1",
      fetch(req, server) {
        const ip = server.requestIP(req)?.address ?? null;
        return handleOtlpRequest(req, getStore(), ip);
      },
    });
    console.log(`Narada OTLP receiver running on http://127.0.0.1:${port}`);
    return { listening: true, port, error: null };
  } catch (err: any) {
    const msg = err?.message || String(err);
    console.warn(`Narada OTLP receiver could not bind 127.0.0.1:${port}: ${msg}`);
    return { listening: false, port, error: msg };
  }
}
