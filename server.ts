import { StdioServerTransport } from "@modelcontextprotocol/sdk/server/stdio.js";
import { createMcpServer } from "./lib/mcp-http.ts";

async function run() {
  await createMcpServer("stdio").connect(new StdioServerTransport());
  console.error("Narada MCP server running on stdio");
}

run().catch((err) => {
  console.error("Fatal server error:", err);
  process.exit(1);
});
