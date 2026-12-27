import { describe, expect, test } from "bun:test";
import { handleOtlpRequest, ingestOtlpLogs, ingestOtlpTraces, listModelCalls, pruneOldModelCalls } from "./otel.ts";
import { Store } from "./store.ts";

describe("local OTLP receiver (127.0.0.1:4318, numbers only)", () => {
  test("ingests api_request and tool_result with exact numeric values", () => {
    const store = new Store(":memory:");
    try {
      const payload = {
        resourceLogs: [
          {
            resource: {
              attributes: [{ key: "service.name", value: { stringValue: "claude-code" } }],
            },
            scopeLogs: [
              {
                logRecords: [
                  {
                    timeUnixNano: "1766750000000000000",
                    attributes: [
                      { key: "event.name", value: { stringValue: "claude_code.api_request" } },
                      { key: "session.id", value: { stringValue: "s_123" } },
                      { key: "model", value: { stringValue: "claude-sonnet-4" } },
                      { key: "input_tokens", value: { intValue: 1200 } },
                      { key: "output_tokens", value: { intValue: 350 } },
                      { key: "cache_read_tokens", value: { intValue: 800 } },
                      { key: "cache_creation_tokens", value: { intValue: 100 } },
                      { key: "cost_usd", value: { doubleValue: 0.012 } },
                      { key: "duration_ms", value: { intValue: 1420 } },
                    ],
                  },
                  {
                    timeUnixNano: "1766750002000000000",
                    attributes: [
                      { key: "event.name", value: { stringValue: "claude_code.tool_result" } },
                      { key: "session.id", value: { stringValue: "s_123" } },
                      { key: "tool_name", value: { stringValue: "Edit" } },
                      { key: "duration_ms", value: { intValue: 45 } },
                    ],
                  },
                ],
              },
            ],
          },
        ],
      };

      expect(ingestOtlpLogs(store, payload)).toBe(2);
      const rows = listModelCalls(store, { sessionId: "s_123" });
      expect(rows.length).toBe(2);
      const api = rows.find((r) => r.kind === "api_request")!;
      expect(api.input).toBe(1200);
      expect(api.output).toBe(350);
      expect(api.cache_read).toBe(800);
      expect(api.cache_write).toBe(100);
      expect(api.cost_usd).toBeCloseTo(0.012, 6);
      expect(api.duration_ms).toBe(1420);
      const tool = rows.find((r) => r.kind === "tool_result")!;
      expect(tool.tool).toBe("Edit");
      expect(tool.duration_ms).toBe(45);
    } finally {
      store.close();
    }
  });

  test("drops 5000-char prompt attribute and caps all stored strings at 200 chars", () => {
    const store = new Store(":memory:");
    try {
      const secretPrompt = "SECRET_PROMPT_".repeat(400);
      ingestOtlpLogs(store, {
        resourceLogs: [
          {
            resource: { attributes: [] },
            scopeLogs: [
              {
                logRecords: [
                  {
                    attributes: [
                      { key: "event.name", value: { stringValue: "claude_code.api_request" } },
                      { key: "session.id", value: { stringValue: "s_cap" } },
                      { key: "model", value: { stringValue: "m".repeat(500) } },
                      { key: "prompt", value: { stringValue: secretPrompt } },
                      { key: "input_tokens", value: { intValue: 10 } },
                    ],
                  },
                ],
              },
            ],
          },
        ],
      });
      const rows = listModelCalls(store);
      expect(rows.length).toBe(1);
      expect(JSON.stringify(rows)).not.toContain("SECRET_PROMPT_");
      expect(rows[0]!.model.length).toBe(200);
    } finally {
      store.close();
    }
  });

  test("ingests OTLP /v1/traces gen_ai spans and prunes 90d+ rows", () => {
    const store = new Store(":memory:");
    try {
      const stored = ingestOtlpTraces(store, {
        resourceSpans: [
          {
            resource: { attributes: [{ key: "service.name", value: { stringValue: "antigravity" } }] },
            scopeSpans: [
              {
                spans: [
                  {
                    name: "execute_tool",
                    traceId: "tr1",
                    startTimeUnixNano: "1766750000000000000",
                    endTimeUnixNano: "1766750000250000000",
                    attributes: [
                      { key: "gen_ai.operation.name", value: { stringValue: "execute_tool" } },
                      { key: "gen_ai.tool.name", value: { stringValue: "read_file" } },
                      { key: "gen_ai.usage.input_tokens", value: { intValue: 500 } },
                    ],
                  },
                ],
              },
            ],
          },
        ],
      });
      expect(stored).toBe(1);
      const row = listModelCalls(store)[0]!;
      expect(row.agent).toBe("antigravity");
      expect(row.tool).toBe("read_file");
      expect(row.duration_ms).toBe(250);
      expect(pruneOldModelCalls(store, Date.parse("2027-06-01T00:00:00Z"), 90)).toBe(1);
    } finally {
      store.close();
    }
  });

  test("rejects non-JSON with 400 and non-loopback requests with 403", async () => {
    const store = new Store(":memory:");
    try {
      const badJson = await handleOtlpRequest(
        new Request("http://127.0.0.1:4318/v1/logs", { method: "POST", body: "not-json" }),
        store,
        "127.0.0.1",
      );
      expect(badJson.status).toBe(400);

      const nonLoopback = await handleOtlpRequest(
        new Request("http://127.0.0.1:4318/v1/logs", { method: "POST", body: "{}" }),
        store,
        "192.168.1.44",
      );
      expect(nonLoopback.status).toBe(403);

      const badHost = await handleOtlpRequest(
        new Request("http://evil.example:4318/v1/logs", { method: "POST", body: "{}" }),
        store,
        "127.0.0.1",
      );
      expect(badHost.status).toBe(403);
      expect(listModelCalls(store).length).toBe(0);
    } finally {
      store.close();
    }
  });
});
