import { afterAll, beforeAll, describe, expect, test } from "bun:test";
import { spawn, type ChildProcess } from "node:child_process";
import * as fs from "node:fs";
import * as os from "node:os";
import * as path from "node:path";

const ROOT = path.resolve(import.meta.dir, "..");
const PORT = 4882;
const BASE = `http://127.0.0.1:${PORT}`;

const home = fs.mkdtempSync(path.join(os.tmpdir(), "narada-sse-home-"));
const vault = fs.mkdtempSync(path.join(os.tmpdir(), "narada-sse-vault-"));
const dbPath = path.join(home, "narada.db");

process.env.NARADA_HOME = home;
process.env.OBSIDIAN_VAULT_PATH = vault;
process.env.NARADA_SKIP_VAULT_GIT = "1";
process.env.PORT = String(PORT);

const { getBridgeToken } = await import("./security.ts");
const { Store } = await import("./store.ts");
const token = getBridgeToken();
const authHeaders = { Authorization: `Bearer ${token}` };

let bridge: ChildProcess;

beforeAll(async () => {
  const store = new Store(dbPath);
  store.close();

  const env: Record<string, string> = {
    ...process.env,
    NARADA_HOME: home,
    OBSIDIAN_VAULT_PATH: vault,
    NARADA_SKIP_VAULT_GIT: "1",
    PORT: String(PORT),
    NARADA_SSE_KEEPALIVE_MS: "300",
  } as Record<string, string>;
  delete env.NARADA_DB_PATH;

  bridge = spawn("bun", ["run", "http-server.ts"], { cwd: ROOT, env, stdio: "ignore" });

  for (let i = 0; i < 100; i++) {
    try {
      const res = await fetch(`${BASE}/health`);
      if (res.ok) return;
    } catch {}
    await Bun.sleep(50);
  }
  throw new Error("Bridge failed to start");
});

afterAll(() => {
  try {
    bridge?.kill();
  } catch {}
  try {
    fs.rmSync(home, { recursive: true, force: true });
    fs.rmSync(vault, { recursive: true, force: true });
  } catch {}
});

interface SSEParsedEvent {
  event: string;
  data: string;
}

interface SSEStreamMessage {
  type: "comment" | "event";
  comment?: string;
  event?: string;
  data?: string;
}

describe("SSE /api/events connection and keepalive", () => {
  test("requires bearer token authentication", async () => {
    const res = await fetch(`${BASE}/api/events`);
    expect(res.status).toBe(401);
  });

  test("connects with bearer token and streams keepalives, heartbeats, and posted events < 1 s", async () => {
    const res = await fetch(`${BASE}/api/events`, { headers: authHeaders });
    expect(res.status).toBe(200);
    expect(res.headers.get("content-type")).toContain("text/event-stream");

    const reader = res.body!.getReader();
    const decoder = new TextDecoder();
    let buffer = "";

    const messages: SSEStreamMessage[] = [];
    let currentEvent = "";
    let currentData = "";

    const readNextMessages = async (timeoutMs = 3000): Promise<void> => {
      const deadline = Date.now() + timeoutMs;
      while (Date.now() < deadline) {
        const readPromise = reader.read();
        const timeoutPromise = new Promise<{ done: true; value: undefined }>((resolve) =>
          setTimeout(() => resolve({ done: true, value: undefined }), Math.max(50, deadline - Date.now())),
        );
        const { done, value } = await Promise.race([readPromise, timeoutPromise]);
        if (value) {
          buffer += decoder.decode(value, { stream: true });
          const lines = buffer.split("\n");
          buffer = lines.pop() ?? "";

          for (const line of lines) {
            const trimmed = line.trim();
            if (trimmed.startsWith(":")) {
              messages.push({ type: "comment", comment: trimmed.slice(1).trim() });
            } else if (trimmed.startsWith("event:")) {
              currentEvent = trimmed.slice(6).trim();
            } else if (trimmed.startsWith("data:")) {
              currentData = trimmed.slice(5).trim();
            } else if (trimmed === "" && (currentEvent || currentData)) {
              messages.push({ type: "event", event: currentEvent || "message", data: currentData });
              currentEvent = "";
              currentData = "";
            }
          }
        }
        if (
          messages.some((m) => m.type === "comment" && m.comment === "keepalive") &&
          messages.some((m) => m.type === "event" && m.event === "heartbeat")
        ) {
          return;
        }
      }
    };

    await readNextMessages(4000);

    const hasKeepaliveComment = messages.some((m) => m.type === "comment" && m.comment === "keepalive");
    expect(hasKeepaliveComment).toBe(true);

    const heartbeats = messages.filter((m) => m.type === "event" && m.event === "heartbeat");
    expect(heartbeats.length).toBeGreaterThanOrEqual(1);

    const firstHb = JSON.parse(heartbeats[0]!.data!);
    expect(typeof firstHb.seq).toBe("number");
    expect(typeof firstHb.time).toBe("string");
    expect(Number.isFinite(Date.parse(firstHb.time))).toBe(true);

    if (heartbeats.length > 1) {
      const secondHb = JSON.parse(heartbeats[1]!.data!);
      expect(secondHb.seq).toBeGreaterThan(firstHb.seq);
    }

    // Now append an event from another process/connection and verify delivery in < 1 s
    const postStarted = Date.now();
    const externalStore = new Store(dbPath);
    externalStore.appendEvent({
      project: "sse-proj",
      actor: "ext-writer",
      type: "progress",
      summary: "fast delivery test",
    });
    externalStore.close();

    let storeEventReceived = false;
    let deliveryElapsed = 0;
    const deadline = Date.now() + 2000;

    while (Date.now() < deadline && !storeEventReceived) {
      const { value } = await reader.read();
      if (value) {
        buffer += decoder.decode(value, { stream: true });
        const lines = buffer.split("\n");
        buffer = lines.pop() ?? "";
        for (const line of lines) {
          const trimmed = line.trim();
          if (trimmed.startsWith("event:")) {
            currentEvent = trimmed.slice(6).trim();
          } else if (trimmed.startsWith("data:")) {
            currentData = trimmed.slice(5).trim();
          } else if (trimmed === "" && (currentEvent || currentData)) {
            if (currentEvent === "store_event") {
              deliveryElapsed = Date.now() - postStarted;
              storeEventReceived = true;
              break;
            }
            currentEvent = "";
            currentData = "";
          }
        }
      }
    }

    expect(storeEventReceived).toBe(true);
    expect(deliveryElapsed).toBeLessThan(1000);

    await reader.cancel();
  });

  test(
    "stream stays open past Bun's 10 s default idle timeout",
    async () => {
      const res = await fetch(`${BASE}/api/events`, { headers: authHeaders });
      expect(res.status).toBe(200);

      const reader = res.body!.getReader();
      const decoder = new TextDecoder();
      let buffer = "";

      const start = Date.now();
      let lastHeartbeatSeq = 0;
      let heardPast10s = false;
      let curEvent = "";

      // Stay connected for 11.5 seconds (past the 10s default idle timeout)
      while (Date.now() - start < 11500) {
        const { done, value } = await reader.read();
        if (done) break;
        if (value) {
          buffer += decoder.decode(value, { stream: true });
          const lines = buffer.split("\n");
          buffer = lines.pop() ?? "";
          for (const line of lines) {
            const trimmed = line.trim();
            if (trimmed.startsWith("event:")) {
              curEvent = trimmed.slice(6).trim();
            } else if (trimmed.startsWith("data:")) {
              if (curEvent === "heartbeat") {
                try {
                  const parsed = JSON.parse(trimmed.slice(5).trim());
                  if (typeof parsed.seq === "number") {
                    lastHeartbeatSeq = parsed.seq;
                    if (Date.now() - start >= 10200) {
                      heardPast10s = true;
                    }
                  }
                } catch {}
              }
            } else if (trimmed === "") {
              curEvent = "";
            }
          }
        }
      }

      const elapsed = Date.now() - start;
      expect(elapsed).toBeGreaterThanOrEqual(11000);
      expect(heardPast10s).toBe(true);
      expect(lastHeartbeatSeq).toBeGreaterThan(0);

      await reader.cancel();
    },
    { timeout: 20000 },
  );
});
