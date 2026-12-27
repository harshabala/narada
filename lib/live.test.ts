import { describe, expect, test } from "bun:test";
import { LiveEventHub, hookPayloadToLiveEvent } from "./live.ts";
import { Store } from "./store.ts";

describe("LiveEventHub (R1, R3, R7 privacy)", () => {
  test("never persists live prompt or thinking text to SQLite", () => {
    const store = new Store(":memory:");
    const hub = new LiveEventHub();
    const secretPrompt = "TOP_SECRET_USER_PROMPT_998123";
    const secretThought = "INTERNAL_THINKING_SUMMARY_445566";

    hub.ingest(
      {
        agent: "claude-code",
        session_id: "s1",
        project: "Narada",
        kind: "session_start",
        text: secretPrompt,
      },
      { store },
    );
    hub.ingest(
      {
        agent: "claude-code",
        session_id: "s1",
        project: "Narada",
        kind: "prompt",
        text: secretPrompt,
      },
      { store },
    );
    hub.ingest(
      {
        agent: "claude-code",
        session_id: "s1",
        project: "Narada",
        kind: "thinking",
        text: secretThought,
      },
      { store },
    );
    hub.ingest(
      {
        agent: "claude-code",
        session_id: "s1",
        project: "Narada",
        kind: "waiting",
        tool: "Bash",
        target: "bun test",
        text: secretPrompt,
      },
      { store },
    );

    const events = store.listEvents({ project: "Narada" });
    const serialized = JSON.stringify(events);
    expect(serialized).not.toContain(secretPrompt);
    expect(serialized).not.toContain(secretThought);
    expect(events.length).toBe(2); // session_start + waiting only

    const snap = hub.snapshot({ project: "Narada" });
    expect(snap.length).toBe(1);
    expect(snap[0]!.prompt).toBe(secretPrompt);
    expect(snap[0]!.thinking).toBe(secretThought);
    expect(snap[0]!.waiting).toBe(true);
    store.close();
  });

  test("caps events at 500 per session and evicts after TTL", () => {
    const hub = new LiveEventHub(5, 1_000);
    for (let i = 0; i < 10; i++) {
      hub.ingest(
        { agent: "grok", session_id: "g1", project: "Subsume", kind: "step_start", tool: "Read", target: `file-${i}.ts` },
        { nowMs: 100 },
      );
    }
    expect(hub.snapshot({ nowMs: 200 })[0]!.events.length).toBe(5);
    expect(hub.snapshot({ nowMs: 2_000 }).length).toBe(0);
  });

  test("normalizes TodoWrite plan and per-step model", () => {
    const ev = hookPayloadToLiveEvent("claude-code", {
      hook_event_name: "PreToolUse",
      session_id: "c1",
      model: "gemini-4-hydrogen",
      tool_name: "TodoWrite",
      tool_input: {
        todos: [
          { content: "Read export flow", status: "completed" },
          { content: "Fix button state", status: "in_progress" },
        ],
      },
    });
    expect(ev?.kind).toBe("plan");
    expect(ev?.model).toBe("gemini-4-hydrogen");
    expect(ev?.plan?.items.length).toBe(2);
    expect(ev?.plan?.items[0]!.state).toBe("done");
    expect(ev?.plan?.items[1]!.state).toBe("in_progress");
  });

  test("sorts waiting sessions ahead of working ones and tracks Fog of War paths", () => {
    const hub = new LiveEventHub();
    hub.ingest({ agent: "grok", session_id: "g1", project: "A", kind: "step_start", tool: "Edit", target: "lib/store.ts" });
    hub.ingest({ agent: "claude-code", session_id: "c1", project: "B", kind: "waiting", tool: "Bash", target: "bun test" });
    const snap = hub.snapshot();
    expect(snap[0]!.session_id).toBe("c1");
    expect(snap[1]!.edited_paths).toContain("lib/store.ts");
  });
});
