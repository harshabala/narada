export const command = {
  name: "mcp",
  help: "narada mcp                                              Run the stdio MCP server (same as `narada --mcp`)",
  async run(): Promise<void> {
    await import("../server.ts");
  },
};
