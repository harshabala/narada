import { Server } from "@modelcontextprotocol/sdk/server/index.js";
import { WebStandardStreamableHTTPServerTransport } from "@modelcontextprotocol/sdk/server/webStandardStreamableHttp.js";
import { CallToolRequestSchema, ListToolsRequestSchema } from "@modelcontextprotocol/sdk/types.js";
import { type Transport, type ToolContext, type ToolResult, callTool, listTools } from "./tools.ts";
import { openStore } from "./store.ts";
import { recordAudit, safeActor, safeProject } from "./audit.ts";

export function createMcpServer(transport: Transport): Server {
  const server = new Server({ name: "narada", version: "1.1.0" }, { capabilities: { tools: {} } });
  const ctx = (): ToolContext => ({ store: openStore(), transport });
  server.setRequestHandler(ListToolsRequestSchema, async () => ({
    tools: listTools(transport).map(({ name, title, description, inputSchema, outputSchema, annotations }) => ({
      name,
      title,
      description,
      inputSchema: inputSchema as { type: "object" },
      ...(outputSchema ? { outputSchema: outputSchema as { type: "object" } } : {}),
      annotations: { title, ...annotations },
    })),
  }));
  server.setRequestHandler(CallToolRequestSchema, async (request) => {
    const { name, arguments: args } = request.params;
    const started = performance.now();
    const result = callTool(name, args, ctx());
    auditToolCall(transport, name, args, result, performance.now() - started);
    return result;
  });
  return server;
}

/** Stateless Streamable HTTP: a fresh server+transport per request, JSON responses, no session ids. Caller must have run guardRequest. */
export async function handleMcpRequest(req: Request): Promise<Response> {
  if (req.method !== "POST") {
    return new Response(JSON.stringify({ error: "method_not_allowed" }), {
      status: 405,
      headers: { "Content-Type": "application/json", Allow: "POST" },
    });
  }
  const transport = new WebStandardStreamableHTTPServerTransport({ sessionIdGenerator: undefined, enableJsonResponse: true });
  const server = createMcpServer("http");
  await server.connect(transport);
  try {
    return await transport.handleRequest(req);
  } finally {
    queueMicrotask(() => void server.close().catch(() => {}));
  }
}

function errorCodeOf(result: ToolResult): string | null {
  if (!result.isError) return null;
  const text = result.content[0]?.text ?? "";
  if (text.startsWith("Unknown tool")) return "unknown_tool";
  if (text.startsWith("Invalid input")) return "invalid_input";
  const m = /^(claim_conflict|claim_expired)\b/.exec(text);
  return m ? m[1]! : "tool_error";
}

/** Metadata only: the tool name (if known), a sanitized project/actor, sizes and timing. Never the arguments. */
function auditToolCall(transport: Transport, name: string, args: unknown, result: ToolResult, ms: number): void {
  try {
    const known = listTools(transport).some((t) => t.name === name);
    const a = (args && typeof args === "object" ? args : {}) as Record<string, unknown>;
    let bytesIn = 0;
    try {
      bytesIn = JSON.stringify(args ?? {}).length;
    } catch {}
    recordAudit({
      transport,
      tool: known ? name : "unknown",
      project: safeProject(a.project),
      actor: a.agent === undefined ? null : safeActor(a.agent),
      ok: !result.isError,
      errorCode: errorCodeOf(result),
      durationMs: ms,
      bytesIn,
      bytesOut: result.content.reduce((n, c) => n + c.text.length, 0),
    });
  } catch {}
}
