// Fake vendor CLI for tests. NARADA_FAKE_PROTO=acp|claude|agy|codex, NARADA_FAKE_MODE selects behavior.
import { spawn } from "node:child_process";
import * as fs from "node:fs";

const proto = process.env.NARADA_FAKE_PROTO || "claude";
const mode = process.env.NARADA_FAKE_MODE || "ok";
const out = process.env.NARADA_FAKE_OUT;
const record = (o: unknown) => out && fs.appendFileSync(out, JSON.stringify(o) + "\n");
const send = (o: unknown) => process.stdout.write(JSON.stringify(o) + "\n");

record({ kind: "env", env: process.env, argv: process.argv.slice(2), cwd: process.cwd() });
const argv = process.argv.slice(2);
const mcpIdx = argv.indexOf("--mcp-config");
if (mcpIdx >= 0) {
  const p = argv[mcpIdx + 1]!;
  record({ kind: "mcp", path: p, mode: fs.statSync(p).mode & 0o777, body: fs.readFileSync(p, "utf-8") });
}
if (process.env.NARADA_FAKE_PIDFILE) {
  const gc = spawn("sleep", ["300"], { stdio: "ignore" });
  fs.writeFileSync(process.env.NARADA_FAKE_PIDFILE, `${gc.pid}\n${process.pid}\n`);
}
if (mode === "crash") {
  process.stderr.write("fatal: boom ".repeat(1000));
  process.exit(3);
}

const text = (s: string) => ({ type: "assistant", message: { role: "assistant", content: [{ type: "text", text: s }] } });

async function lines(cb: (l: string) => void) {
  let buf = "";
  for await (const c of process.stdin) {
    buf += c.toString();
    let i;
    while ((i = buf.indexOf("\n")) >= 0) {
      cb(buf.slice(0, i));
      buf = buf.slice(i + 1);
    }
  }
  if (buf.trim()) cb(buf);
}

if (proto === "acp") {
  let permWaiting: { promptId: number } | null = null;
  const finish = (id: number, stopReason: string) => send({ jsonrpc: "2.0", id, result: { stopReason } });
  const update = (u: unknown) => send({ jsonrpc: "2.0", method: "session/update", params: { sessionId: "s1", update: u } });
  await lines((l) => {
    const m = JSON.parse(l);
    if (m.method === "initialize") send({ jsonrpc: "2.0", id: m.id, result: { protocolVersion: 1, agentCapabilities: {} } });
    else if (m.method === "session/new") {
      record({ kind: "session/new", params: m.params });
      send({ jsonrpc: "2.0", id: m.id, result: { sessionId: "s1" } });
    } else if (m.method === "session/prompt") {
      record({ kind: "prompt", params: m.params });
      if (mode === "hang") return;
      if (mode === "permission") {
        permWaiting = { promptId: m.id };
        send({
          jsonrpc: "2.0",
          id: "perm1",
          method: "session/request_permission",
          params: {
            sessionId: "s1",
            toolCall: { toolCallId: "t1", title: "Write secret.txt", kind: process.env.NARADA_FAKE_KIND || "edit" },
            options: [
              { optionId: "yes", name: "Allow", kind: "allow_once" },
              { optionId: "no", name: "Reject", kind: "reject_once" },
            ],
          },
        });
        return;
      }
      if (mode === "many") {
        for (let i = 0; i < 100; i++) {
          update({ sessionUpdate: "agent_message_chunk", content: { type: "text", text: `chunk ${i} SECRET-BODY ` } });
          update({ sessionUpdate: "tool_call", title: `tool ${i}`, kind: "read" });
        }
      } else if (mode === "malformed") {
        process.stdout.write("this is not json\n{\"jsonrpc\":\"2.0\",\"method\":\"sessio\n");
        process.stdout.write("x".repeat(3 * 1024 * 1024) + "\n");
      }
      update({ sessionUpdate: "agent_message_chunk", content: { type: "text", text: "all done" } });
      finish(m.id, "end_turn");
    } else if (m.id === "perm1" && permWaiting) {
      const sel = m.result?.outcome?.optionId;
      if (sel === "yes") {
        update({ sessionUpdate: "agent_message_chunk", content: { type: "text", text: "edited" } });
        finish(permWaiting.promptId, "end_turn");
      } else finish(permWaiting.promptId, "cancelled");
    } else if (m.method === "session/cancel") {
      record({ kind: "cancel" });
      if (permWaiting && mode === "permission") finish(permWaiting.promptId, "cancelled");
    }
  });
} else if (proto === "codex") {
  // codex `exec --json` wire format (verified against codex-cli 0.142). Prompt arrives on stdin.
  const input: string[] = [];
  const started = lines((l) => input.push(l));
  record({ kind: "stdin-start" });
  if (mode === "hang") await new Promise(() => {});
  await Promise.race([started, new Promise((r) => setTimeout(r, 300))]);
  record({ kind: "stdin", lines: input });
  if (mode === "replay") {
    process.stdout.write(fs.readFileSync(process.env.NARADA_FAKE_REPLAY!, "utf-8"));
    process.exit(Number(process.env.NARADA_FAKE_EXIT ?? 1));
  }
  send({ type: "thread.started", thread_id: "th1" });
  send({ type: "turn.started" });
  send({ type: "item.completed", item: { id: "w", type: "error", message: "non-fatal warning" } });
  if (mode === "many") {
    for (let i = 0; i < 100; i++) {
      send({ type: "item.started", item: { id: `c${i}`, type: "command_execution", command: `ls ${i}` } });
      send({ type: "item.completed", item: { id: `m${i}`, type: "agent_message", text: `chunk ${i} SECRET-BODY` } });
    }
  }
  if (mode === "login") {
    send({ type: "turn.failed", error: { message: "401 Unauthorized: please run codex login" } });
    process.exit(1);
  }
  if (mode === "noresult") process.exit(0);
  send({ type: "item.started", item: { id: "f", type: "file_change", changes: [{ path: "a.ts", kind: "update" }] } });
  send({ type: "item.completed", item: { id: "f", type: "file_change", changes: [{ path: "a.ts", kind: "update" }] } });
  send({ type: "item.completed", item: { id: "m", type: "agent_message", text: "task complete: ok" } });
  send({ type: "turn.completed", usage: { input_tokens: 1, output_tokens: 1 } });
} else if (proto === "agy") {
  // agy's real event-based stream-json wire format (verified against the real binary; not
  // the Claude Code Agent SDK shape). Input: {"event":"user","message":{...}}. Output:
  // {"event":"init"|"step_update"|"result", ...}.
  const input: string[] = [];
  const started = lines((l) => input.push(l));
  record({ kind: "stdin-start" });
  if (mode === "hang") await new Promise(() => {});
  await Promise.race([started, new Promise((r) => setTimeout(r, 300))]);
  record({ kind: "stdin", lines: input });
  send({ event: "init", conversation_id: "agy1", init: { cwd: process.cwd(), tools: [], permission_mode: "request-review" } });
  if (mode === "many") {
    for (let i = 0; i < 100; i++) {
      send({ event: "step_update", step_update: { step_index: i, state: "ACTIVE", step_type: "agent_response", text_delta: `chunk ${i} SECRET-BODY ` } });
      send({ event: "step_update", step_update: { step_index: i, state: "DONE", step_type: "tool", tool_name: "view_file" } });
    }
  }
  if (mode === "malformed") {
    process.stdout.write("garbage\n{\"event\":\"step\n");
    process.stdout.write("x".repeat(3 * 1024 * 1024) + "\n");
  }
  send({ event: "step_update", step_update: { step_index: 0, state: "DONE", step_type: "agent_response", text_delta: "working" } });
  if (mode === "noresult") process.exit(0);
  if (mode === "permission") {
    send({ event: "result", result: { status: "SUCCESS", response: "could not write", denied_actions: [{ action: "write_file", display_name: "WriteToFile" }] } });
  } else if (mode === "error") {
    send({ event: "result", result: { status: "ERROR", response: "", error: "ran out of turns" } });
    process.exit(1);
  } else send({ event: "result", result: { status: "SUCCESS", response: "task complete: ok" } });
} else {
  // claude stream-json (Claude Code Agent SDK wire format)
  const input: string[] = [];
  const started = lines((l) => input.push(l));
  record({ kind: "stdin-start" });
  if (mode === "hang") await new Promise(() => {});
  await Promise.race([started, new Promise((r) => setTimeout(r, 300))]);
  record({ kind: "stdin", lines: input });
  send({ type: "system", subtype: "init", session_id: "x" });
  if (mode === "many") {
    for (let i = 0; i < 100; i++) {
      send({ type: "assistant", message: { content: [{ type: "text", text: `chunk ${i} SECRET-BODY` }, { type: "tool_use", name: "Read", input: { file_path: "/x" } }] } });
    }
  }
  if (mode === "malformed") {
    process.stdout.write("garbage\n{\"type\":\"assist\n");
    process.stdout.write("x".repeat(3 * 1024 * 1024) + "\n");
  }
  send(text("working"));
  if (mode === "noresult") process.exit(0);
  if (mode === "permission") {
    send({ type: "result", subtype: "success", is_error: false, result: "could not write", permission_denials: [{ tool_name: "Write", tool_use_id: "t", tool_input: {} }] });
  } else if (mode === "error") {
    send({ type: "result", subtype: "error_max_turns", is_error: true, result: "ran out of turns" });
    process.exit(1);
  } else send({ type: "result", subtype: "success", is_error: false, result: "task complete: ok", permission_denials: [] });
}
