import { createHash } from "node:crypto";
import * as fs from "node:fs";
import * as path from "node:path";
import { openStore, type EventType } from "./store.ts";
import {
  DASHBOARD_FILE,
  DEFAULT_VAULT_PATH,
  canonicalizeAgent,
  eventTypeForStatus,
  getProjectDir,
  listProjects,
  parseTimestamp,
} from "./vault.ts";

export interface ParsedFeedEntry {
  ts: string;
  actor: string;
  type: EventType;
  summary: string;
  header: string;
}

export function parseDashboardFeed(content: string): ParsedFeedEntry[] {
  const out: ParsedFeedEntry[] = [];
  for (const block of content.split(/\r?\n(?=### \[)/).slice(1)) {
    const lines = block.split(/\r?\n/);
    const first = lines[0] ?? "";
    const head = /^### \[([^\]]+)\] - (.*)$/.exec(first);
    if (!head || !head[1] || head[2] === undefined) continue;
    const when = parseTimestamp(head[1]);
    if (!when) continue;
    const milestone = /^- \*\*Milestone\/Task:\*\* (.*)$/m.exec(block)?.[1]?.trim() ?? "";
    const handoff = /^🤝 Handoff from (.+) to (.+)$/.exec(head[2]);
    if (handoff) {
      out.push({ ts: when.toISOString(), actor: canonicalizeAgent(handoff[1] ?? ""), type: "handoff", summary: milestone, header: first });
      continue;
    }
    const agentStatus = /^(.*) \(([a-z_]+)\)$/.exec(head[2]);
    if (!agentStatus) continue;
    out.push({
      ts: when.toISOString(),
      actor: canonicalizeAgent(agentStatus[1] ?? ""),
      type: eventTypeForStatus(agentStatus[2] ?? ""),
      summary: milestone,
      header: first,
    });
  }
  return out;
}

export function importVault(opts: { vaultPath?: string; dryRun?: boolean } = {}): {
  projects: number;
  parsed: number;
  inserted: number;
  deduped: number;
} {
  const vaultPath = opts.vaultPath ?? DEFAULT_VAULT_PATH;
  let parsed = 0;
  let inserted = 0;
  let deduped = 0;
  const projects = listProjects(vaultPath);
  for (const p of projects) {
    const dash = path.join(getProjectDir(p.name, vaultPath), DASHBOARD_FILE);
    if (!fs.existsSync(dash)) continue;
    for (const entry of parseDashboardFeed(fs.readFileSync(dash, "utf-8"))) {
      parsed++;
      if (opts.dryRun) continue;
      const digest = createHash("sha1").update(`${entry.header}|${entry.summary}`).digest("hex").slice(0, 10);
      const res = openStore().appendEvent({
        project: p.name,
        actor: entry.actor,
        type: entry.type,
        summary: entry.summary,
        payload: { imported: true },
        clientEventId: `import:${p.name}:${entry.ts}:${digest}`,
        ts: entry.ts,
      });
      if (res.deduped) deduped++;
      else inserted++;
    }
  }
  return { projects: projects.length, parsed, inserted, deduped };
}
