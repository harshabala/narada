import { Server } from "@modelcontextprotocol/sdk/server/index.js";
import { WebStandardStreamableHTTPServerTransport } from "@modelcontextprotocol/sdk/server/webStandardStreamableHttp.js";
import { CallToolRequestSchema, ListToolsRequestSchema } from "@modelcontextprotocol/sdk/types.js";
import { type Transport, type ToolContext, callTool, listTools } from "./tools.ts";
import { openStore } from "./store.ts";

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
    return callTool(name, args, ctx());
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
