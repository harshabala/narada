import { describe, expect, test } from "bun:test";
import { mkdtempSync, writeFileSync, chmodSync } from "node:fs";
import { tmpdir } from "node:os";
import path from "node:path";
import { agentsviewSessions, agentsviewStatus } from "./agentsview.ts";

const sample = {
  id: "av-1",
  agent: "claude-code",
  project: "Narada",
  startedAt: "2026-11-24T00:00:00Z",
  endedAt: null,
  model: "redacted",
  inputTokens: 10,
  outputTokens: 2,
  cacheReadTokens: 3,
  cacheWriteTokens: 1,
  toolCalls: 4,
  url: null,
};

function fakeBin(script: string): string {
  const dir = mkdtempSync(path.join(tmpdir(), "av-"));
  const file = path.join(dir, "agentsview");
  writeFileSync(file, script);
  chmodSync(file, 0o755);
  return dir;
}

describe("agentsview", () => {
  test("maps a json session and treats a failed command as unavailable", () => {
    const ok = fakeBin(`#!/bin/sh
echo '${JSON.stringify([sample])}'
`);
    const mapped = agentsviewSessions({ since: "2026-11-01", env: { PATH: `${ok}:${process.env.PATH}` } });
    expect(mapped).toEqual([sample]);

    const fail = fakeBin(`#!/bin/sh
exit 1
`);
    expect(agentsviewSessions({ since: "2026-11-01", env: { PATH: `${fail}:${process.env.PATH}` } })).toBeNull();

    const live = fakeBin(`#!/bin/sh
echo '${JSON.stringify({ sessions: [{ id: "av-1", agent: "opencode", project: "redacted", started_at: "2026-11-24T00:00:00Z", ended_at: null, web_url: "http://127.0.0.1:8080/sessions/x", total_output_tokens: 12, first_message: "secret prompt" }] })}'
`);
    const liveMapped = agentsviewSessions({ since: "2026-11-01", env: { PATH: `${live}:${process.env.PATH}` } });
    expect(liveMapped?.[0]?.startedAt).toBe("2026-11-24T00:00:00Z");
    expect(liveMapped?.[0]?.outputTokens).toBe(12);
    expect(liveMapped?.[0]?.url).toBe("http://127.0.0.1:8080/sessions/x");
    expect(JSON.stringify(liveMapped)).not.toContain("secret prompt");
  });

  test("reports missing and times out", () => {
    expect(agentsviewStatus({ env: { PATH: "/nonexistent" } }).installed).toBe(false);
    const slow = fakeBin(`#!/bin/sh
sleep 15
`);
    const started = Date.now();
    expect(agentsviewSessions({ since: "2026-11-01", env: { PATH: `${slow}:${process.env.PATH}` } })).toBeNull();
    expect(Date.now() - started).toBeLessThan(11_000);
  }, 15_000);
});
