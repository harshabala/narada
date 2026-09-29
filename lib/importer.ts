import { createHash } from "node:crypto";
import * as fs from "node:fs";
import * as path from "node:path";
import { GENERATED_MARKER, IMPORT_SCHEMA, feedEntry, handoffBlock, timelineHeader, toEntry } from "./projection.ts";
import { openStore, type EventRow, type EventType, type Store } from "./store.ts";
import {
  DASHBOARD_FILE,
  DEFAULT_VAULT_PATH,
  HANDOFF_FILE,
  TIMELINE_FILE,
  eventTypeForStatus,
  formatTimestamp,
  getProjectDir,
  listProjects,
  normalizeStatus,
  parseTimestamp,
  withFileLockSync,
} from "./vault.ts";

const sha1 = (s: string) => createHash("sha1").update(s).digest("hex").slice(0, 12);

/* ------------------------------------------------------------------ dashboard */

export interface DashEntry {
  raw: string;
  stamp: string;
  agent: string;
  kind: "status" | "handoff";
  status: string;
  milestone: string;
  label: string;
  summary: string;
  blockers: string;
  files: string[];
  to: string;
  nextSteps: string;
}

const FIELD_RE = /^- \*\*(Milestone\/Task|Summary|PM Summary|Blockers \/ Risks|Files Touched|Next Steps):\*\*(?: (.*))?$/;
const HEAD_RE = /^### \[([^\]]+)\] - (.*)$/;

function parseFields(lines: string[]): Map<string, string> {
  const out = new Map<string, string>();
  let key: string | null = null;
  let buf: string[] = [];
  const flush = () => {
    if (key !== null && !out.has(key)) out.set(key, buf.join("\n").replace(/\s+$/, ""));
  };
  for (const line of lines) {
    const m = FIELD_RE.exec(line.replace(/\r$/, ""));
    if (m) {
      flush();
      key = m[1]!;
      buf = [m[2] ?? ""];
    } else if (key !== null) {
      buf.push(line.replace(/\r$/, ""));
    }
  }
  flush();
  return out;
}

function blockStarts(content: string, re: RegExp): number[] {
  const out: number[] = [];
  for (const m of content.matchAll(re)) out.push(m.index!);
  return out;
}

/**
 * Parses dashboard feed entries (newest first). A block that does not parse is folded into the neighbouring entry's verbatim
 * text rather than dropped, so nothing in the feed is ever lost.
 */
export function parseDashboard(content: string): { focus: string | null; entries: DashEntry[] } {
  const focus = /## 🎯 Active Focus\r?\n([^\n\r]+)/.exec(content)?.[1]?.trim() || null;
  const starts = blockStarts(content, /^### \[/gm);
  type Seg = { start: number; end: number; parsed: Omit<DashEntry, "raw"> | null };
  const segs: Seg[] = starts.map((s, i) => {
    const end = i + 1 < starts.length ? starts[i + 1]! : content.length;
    const lines = content.slice(s, end).split(/\n/);
    const head = HEAD_RE.exec((lines[0] ?? "").replace(/\r$/, ""));
    if (!head || !parseTimestamp(head[1]!)) return { start: s, end, parsed: null };
    const f = parseFields(lines.slice(1));
    const handoff = /^🤝 Handoff from (.+) to (.+)$/.exec(head[2]!);
    if (handoff) {
      return {
        start: s,
        end,
        parsed: {
          stamp: head[1]!,
          agent: handoff[1]!.trim(),
          kind: "handoff",
          status: "in_progress",
          milestone: f.get("Milestone/Task") ?? "",
          label: "Summary",
          summary: "",
          blockers: "None",
          files: [],
          to: handoff[2]!.trim(),
          nextSteps: f.get("Next Steps") ?? "",
        },
      };
    }
    const as = /^(.*) \(([a-z_]+)\)$/.exec(head[2]!);
    if (!as) return { start: s, end, parsed: null };
    const label = f.has("PM Summary") ? "PM Summary" : "Summary";
    const filesRaw = f.get("Files Touched");
    const files = filesRaw ? filesRaw.replace(/^`/, "").replace(/`$/, "").split("`, `").filter(Boolean) : [];
    return {
      start: s,
      end,
      parsed: {
        stamp: head[1]!,
        agent: as[1]!.trim() || "PM",
        kind: "status",
        status: as[2]!,
        milestone: f.get("Milestone/Task") ?? "",
        label,
        summary: f.get(label) ?? f.get("Milestone/Task") ?? "",
        blockers: f.get("Blockers / Risks") ?? "None",
        files,
        to: "",
        nextSteps: "",
      },
    };
  });
  // fold unparseable segments into the previous parsed one (or the next when none precedes)
  const merged: { start: number; end: number; parsed: Omit<DashEntry, "raw"> }[] = [];
  let carry: number | null = null;
  for (const seg of segs) {
    if (seg.parsed) {
      merged.push({ start: carry ?? seg.start, end: seg.end, parsed: seg.parsed });
      carry = null;
    } else if (merged.length) merged[merged.length - 1]!.end = seg.end;
    else carry = carry ?? seg.start;
  }
  const entries = merged.map((m) => ({ ...m.parsed, raw: content.slice(m.start, m.end).replace(/\s+$/, "") }));
  return { focus, entries };
}

export interface ParsedFeedEntry {
  ts: string;
  actor: string;
  type: EventType;
  summary: string;
  header: string;
}

/** Headline view of parseDashboard for callers that only need the shape of each entry. */
export function parseDashboardFeed(content: string): ParsedFeedEntry[] {
  return parseDashboard(content).entries.map((e) => ({
    ts: (parseTimestamp(e.stamp) ?? new Date(0)).toISOString(),
    actor: e.agent,
    type: e.kind === "handoff" ? "handoff" : eventTypeForStatus(normalizeStatus(e.status)),
    summary: e.milestone,
    header: e.raw.split("\n")[0]!.replace(/\r$/, ""),
  }));
}

/* ------------------------------------------------------------------- handoff */

export interface HandoffBlock {
  raw: string;
  stamp: string;
  from: string;
  to: string;
  accomplished: string;
  nextSteps: string;
  notes: string;
  /** false for the "awaiting initial agent" template that init writes. */
  active: boolean;
  fieldsOk: boolean;
}

function stripSeparator(block: string): string {
  return block.replace(/\s+$/, "").replace(/\n---$/, "").replace(/\s+$/, "");
}

function parseHandoffBlock(raw: string): HandoffBlock {
  const status = /^> \*\*Status:\*\* (.*?)\s*$/m.exec(raw)?.[1] ?? "";
  const from = /^> \*\*Handed off by:\*\* (.*?)\s*$/m.exec(raw)?.[1];
  const to = /^> \*\*Intended for:\*\* (.*?)\s*$/m.exec(raw)?.[1];
  const stamp = /^> \*\*Timestamp:\*\* `([^`]*)`/m.exec(raw)?.[1];
  const sections =
    /### What was accomplished\r?\n([\s\S]*?)\r?\n\r?\n### Next Actionable Steps\r?\n([\s\S]*?)\r?\n\r?\n### Technical Notes & Environment\r?\n([\s\S]*)$/.exec(
      raw,
    );
  return {
    raw,
    stamp: stamp ?? "",
    from: from ?? "PM",
    to: to ?? "Unknown",
    accomplished: sections?.[1] ?? "",
    nextSteps: sections?.[2] ?? "",
    notes: (sections?.[3] ?? "None").replace(/\s+$/, ""),
    active: status.includes("ACTIVE HANDOFF"),
    fieldsOk: Boolean(from && to && stamp && sections),
  };
}

/** Active block first, then archived blocks in file order (newest first). */
export function parseHandoffFile(content: string): HandoffBlock[] {
  const out: HandoffBlock[] = [];
  const archiveAt = content.indexOf("## 📜 Handoff Archive");
  const activeAt = content.indexOf("# 🤝 Active Agent Handoff");
  if (activeAt !== -1) {
    const end = archiveAt !== -1 && archiveAt > activeAt ? archiveAt : content.length;
    out.push(parseHandoffBlock(stripSeparator(content.slice(activeAt, end))));
  }
  if (archiveAt !== -1) {
    for (const m of content.slice(archiveAt).matchAll(/<details>\s*<summary>[^\n]*<\/summary>\r?\n\r?\n([\s\S]*?)\r?\n<\/details>/g)) {
      out.push(parseHandoffBlock(stripSeparator(m[1]!)));
    }
  }
  return out;
}

/* ------------------------------------------------------------------ timeline */

export interface TimelineEntry {
  raw: string;
  stamp: string;
  agent: string;
  caption: string;
  alt: string;
  image: string;
  normal: boolean;
}

const TL_HEAD_RE = /^## (\d{4}-\d{2}-\d{2} \d{2}:\d{2}) — (.+?)\s*$/;

export function parseTimeline(content: string): { header: string; entries: TimelineEntry[] } {
  const starts = blockStarts(content, /^## /gm);
  type Seg = { start: number; end: number; head: RegExpExecArray | null };
  const segs: Seg[] = starts.map((s, i) => {
    const end = i + 1 < starts.length ? starts[i + 1]! : content.length;
    return { start: s, end, head: TL_HEAD_RE.exec(content.slice(s, end).split("\n")[0]!.replace(/\r$/, "")) };
  });
  const firstParsed = segs.findIndex((s) => s.head);
  if (firstParsed === -1) return { header: content.replace(/\s+$/, ""), entries: [] };
  const merged: { start: number; end: number; head: RegExpExecArray }[] = [];
  for (const seg of segs.slice(firstParsed)) {
    if (seg.head) merged.push({ start: seg.start, end: seg.end, head: seg.head });
    else merged[merged.length - 1]!.end = seg.end;
  }
  const header = content.slice(0, merged[0]!.start).replace(/\s+$/, "");
  const entries = merged.map((m) => {
    const raw = content.slice(m.start, m.end).replace(/\s+$/, "");
    const img = /^!\[([^\]]*)\]\(([^)]+)\)[ \t]*$/m.exec(raw);
    const afterHead = raw.split("\n").slice(1).join("\n");
    const caption = img ? afterHead.slice(0, afterHead.indexOf(img[0])).trim() : "";
    const image = img?.[2] ?? "";
    const alt = img?.[1] ?? "";
    const stamp = m.head[1]!;
    const agent = m.head[2]!;
    const rebuilt = `## ${stamp} — ${agent}\n\n${caption}\n\n![${alt}](${image})`;
    return { raw, stamp, agent, caption, alt, image, normal: Boolean(img) && rebuilt === raw };
  });
  return { header, entries };
}

/* -------------------------------------------------------------------- import */

const stampOf = (e: EventRow): string => {
  const s = (e.payload as any)?.stamp;
  return typeof s === "string" ? s : formatTimestamp(new Date(e.ts));
};

/** Event times that keep file order (newest first) even when a file's own stamps are not monotonic. */
function chainTimes(stamps: string[]): string[] {
  const out = new Array<string>(stamps.length);
  let prev = -Infinity;
  for (let i = stamps.length - 1; i >= 0; i--) {
    const parsed = (parseTimestamp(stamps[i]!) ?? new Date(0)).getTime();
    const t = Math.max(parsed, prev === -Infinity ? parsed : prev + 1);
    out[i] = new Date(t).toISOString();
    prev = t;
  }
  return out;
}

const norm = (s: string) => s.replace(/\r\n/g, "\n").replace(/\s+$/, "");

export interface ImportResult {
  parsed: number;
  inserted: number;
  deduped: number;
}

function readIf(file: string): string | null {
  try {
    return fs.readFileSync(file, "utf-8");
  } catch {
    return null;
  }
}

function liveEvents(store: Store, project: string): EventRow[] {
  const out: EventRow[] = [];
  let since = 0;
  for (;;) {
    const page = store.listEvents({ project, sinceId: since, limit: 1000 });
    out.push(...page.filter((e) => (e.payload as any)?.imported !== true));
    if (page.length < 1000) return out;
    since = page[page.length - 1]!.id;
  }
}

/**
 * Imports one project's markdown history into the store, losslessly and idempotently. Everything needed to regenerate the
 * same dashboard, handoff and timeline is carried in event payloads; text the structured fields cannot reproduce exactly is
 * kept verbatim (raw_feed / raw_block / raw). Entries already present as live events (markdown-mode logging also recorded
 * them) are matched by stamp, actor and headline instead of being duplicated.
 */
export function importProjectHistory(
  store: Store,
  project: string,
  dir: string,
  opts: { dryRun?: boolean; only?: { dashboard?: boolean; handoff?: boolean; timeline?: boolean } } = {},
): ImportResult {
  const only = opts.only ?? { dashboard: true, handoff: true, timeline: true };
  const res: ImportResult = { parsed: 0, inserted: 0, deduped: 0 };
  const dashText = only.dashboard ? readIf(path.join(dir, DASHBOARD_FILE)) : null;
  const handText = only.handoff ? readIf(path.join(dir, HANDOFF_FILE)) : null;
  const tlText = only.timeline ? readIf(path.join(dir, TIMELINE_FILE)) : null;

  const dash = dashText !== null ? parseDashboard(dashText) : { focus: null, entries: [] as DashEntry[] };
  const blocks = handText !== null ? parseHandoffFile(handText).filter((b, i) => !(i === 0 && !b.active)) : [];
  const timeline = tlText !== null ? parseTimeline(tlText) : { header: "", entries: [] as TimelineEntry[] };

  const blockUsed = new Set<number>();
  const pairedBlock = new Map<number, HandoffBlock>();
  const claim = (pred: (b: HandoffBlock) => boolean): number => {
    const i = blocks.findIndex((b, idx) => !blockUsed.has(idx) && pred(b));
    if (i !== -1) blockUsed.add(i);
    return i;
  };
  dash.entries.forEach((e, di) => {
    if (e.kind !== "handoff") return;
    const pair = `${e.agent} to ${e.to}`;
    let i = claim((b) => b.stamp === e.stamp && `${b.from} to ${b.to}` === pair && b.accomplished === e.milestone);
    if (i === -1) i = claim((b) => b.stamp === e.stamp && `${b.from} to ${b.to}` === pair);
    if (i !== -1) pairedBlock.set(di, blocks[i]!);
  });

  const times = chainTimes(dash.entries.map((e) => e.stamp));
  const live = liveEvents(store, project);
  const liveUsed = new Set<number>();
  const takeLive = (pred: (e: EventRow) => boolean): boolean => {
    const hit = live.find((e) => !liveUsed.has(e.id) && pred(e));
    if (hit) liveUsed.add(hit.id);
    return Boolean(hit);
  };
  const counts = new Map<string, number>();
  const cid = (kind: string, stamp: string, text: string) => {
    const digest = sha1(text);
    const key = `${kind}:${digest}`;
    const n = (counts.get(key) ?? 0) + 1;
    counts.set(key, n);
    return `imp${IMPORT_SCHEMA}:${project}:${kind}:${stamp}:${digest}:${n}`;
  };
  const pending: Parameters<Store["appendEvent"]>[0][] = [];

  dash.entries.forEach((e, di) => {
    res.parsed++;
    const block = pairedBlock.get(di);
    const ts = times[di]!;
    if (e.kind === "handoff") {
      const from = block?.fieldsOk ? block.from : e.agent;
      const to = block?.fieldsOk ? block.to : e.to;
      if (takeLive((l) => l.type === "handoff" && l.actor === from && l.summary === e.milestone && stampOf(l) === e.stamp)) {
        res.deduped++;
        return;
      }
      const payload: Record<string, unknown> = {
        imported: true,
        v: IMPORT_SCHEMA,
        stamp: e.stamp,
        to,
        from,
        next_steps: block?.fieldsOk ? block.nextSteps : e.nextSteps,
        notes: block?.fieldsOk ? block.notes : "None",
      };
      const entry = toEntry({ id: 0, ts, project, actor: from, type: "handoff", summary: e.milestone, payload, clientEventId: null })!;
      if (norm(feedEntry(entry)) !== norm(`\n${e.raw}`)) payload.raw_feed = e.raw;
      if (block && (!block.fieldsOk || norm(handoffBlock(entry)) !== norm(block.raw))) payload.raw_block = block.raw;
      pending.push({ project, actor: from, type: "handoff", summary: e.milestone, payload, clientEventId: cid("h", e.stamp, e.raw + (block?.raw ?? "")), ts });
      return;
    }
    const isInitEntry = e.milestone === "Project Initialized" && e.label === "PM Summary";
    const liveMatches = (l: EventRow) =>
      l.actor === e.agent &&
      stampOf(l) === e.stamp &&
      (isInitEntry && l.type === "cycle_started"
        ? (l.payload as any)?.init === true
        : ["progress", "blocked", "needs_review", "done"].includes(l.type) && l.summary === e.milestone);
    if (takeLive(liveMatches)) {
      res.deduped++;
      return;
    }
    const isInit = isInitEntry;
    const status = normalizeStatus(e.status);
    const payload: Record<string, unknown> = {
      imported: true,
      v: IMPORT_SCHEMA,
      stamp: e.stamp,
      status,
      label: e.label,
      pm_summary: e.summary,
      blockers: e.blockers,
      files: e.files,
    };
    if (isInit) payload.init = true;
    const type: EventType = isInit ? "cycle_started" : eventTypeForStatus(status);
    const entry = toEntry({ id: 0, ts, project, actor: e.agent, type, summary: e.milestone, payload, clientEventId: null });
    if (!entry || norm(feedEntry(entry)) !== norm(`\n${e.raw}`)) payload.raw_feed = e.raw;
    pending.push({ project, actor: e.agent, type, summary: e.milestone, payload, clientEventId: cid("s", e.stamp, e.raw), ts });
  });

  // handoff blocks that never had a dashboard entry (including archived init templates)
  blocks.forEach((b, i) => {
    if (blockUsed.has(i)) return;
    res.parsed++;
    if (takeLive((l) => l.type === "handoff" && l.actor === b.from && l.summary === b.accomplished && stampOf(l) === b.stamp)) {
      res.deduped++;
      return;
    }
    const ts = (parseTimestamp(b.stamp) ?? new Date(0)).toISOString();
    const payload: Record<string, unknown> = {
      imported: true,
      v: IMPORT_SCHEMA,
      feed: false,
      stamp: b.stamp,
      to: b.to,
      from: b.from,
      next_steps: b.nextSteps,
      notes: b.notes,
    };
    const entry = toEntry({ id: 0, ts, project, actor: b.from, type: "handoff", summary: b.accomplished, payload, clientEventId: null });
    if (!b.fieldsOk || !entry || norm(handoffBlock(entry)) !== norm(b.raw)) payload.raw_block = b.raw;
    pending.push({ project, actor: b.from, type: "handoff", summary: b.accomplished, payload, clientEventId: cid("b", b.stamp, b.raw), ts });
  });

  const tlTimes = chainTimes(timeline.entries.map((e) => e.stamp));
  timeline.entries.forEach((e, ti) => {
    res.parsed++;
    if (e.image && takeLive((l) => l.type === "artifact" && (l.payload as any)?.image === e.image)) {
      res.deduped++;
      return;
    }
    const payload: Record<string, unknown> = { imported: true, v: IMPORT_SCHEMA, kind: "snapshot", stamp: e.stamp, image: e.image, caption: e.caption, alt: e.alt };
    if (!e.normal) payload.raw = e.raw;
    pending.push({
      project,
      actor: e.agent,
      type: "artifact",
      summary: e.caption || e.raw.split("\n")[0]!,
      payload,
      clientEventId: cid("t", e.stamp, e.raw),
      ts: tlTimes[ti]!,
    });
  });

  if (opts.dryRun) return res;
  store.quiet(() =>
    store.db
      .transaction(() => {
        for (const ev of pending) {
          if (store.appendEvent(ev).deduped) res.deduped++;
          else res.inserted++;
        }
        if (dash.focus) store.setMeta(`import_focus:${project}`, dash.focus);
        if (timeline.entries.length) {
          const header = timeline.header.replace(`${GENERATED_MARKER}\n`, "").replace(/\s+$/, "");
          if (header !== timelineHeader(project)) store.setMeta(`timeline_header:${project}`, header);
        }
      })
      .immediate(),
  );
  return res;
}

const hasMarker = (text: string | null) => text !== null && text.includes(GENERATED_MARKER);

/**
 * Called by projection before rendering. The first time a project is projected, any legacy (markdown-authored, marker-less)
 * dashboard, handoff or timeline is imported so the store is never asked to regenerate a project from an empty history.
 * Idempotent: a per-project meta flag records that the check ran.
 */
export function ensureImported(store: Store, project: string, dir: string): boolean {
  const flag = `imported:${project}`;
  // A project with no events but existing markdown must be imported even if the files carry the generated marker
  // (the database was deleted, purged or is new on this machine): rendering from an empty store would erase its history.
  const emptyStore = store.countEvents(project) === 0;
  if (store.getMeta(flag) && !emptyStore) return false;
  const only: { dashboard?: boolean; handoff?: boolean; timeline?: boolean } = {};
  const check = (k: keyof typeof only, file: string) => {
    const text = readIf(path.join(dir, file));
    if (text !== null && (emptyStore || !hasMarker(text))) only[k] = true;
  };
  check("dashboard", DASHBOARD_FILE);
  check("handoff", HANDOFF_FILE);
  check("timeline", TIMELINE_FILE);
  const legacy = Boolean(only.dashboard || only.handoff || only.timeline);
  if (legacy) {
    store.purgeLegacyImports(project);
    // dashboard and handoff pair up with each other, so they are imported together
    if (only.dashboard || only.handoff) {
      only.dashboard = true;
      only.handoff = true;
    }
    importProjectHistory(store, project, dir, { only });
  }
  store.setMeta(flag, new Date().toISOString());
  return legacy;
}

export function importVault(opts: { vaultPath?: string; dryRun?: boolean } = {}): {
  projects: number;
  parsed: number;
  inserted: number;
  deduped: number;
} {
  const vaultPath = opts.vaultPath ?? DEFAULT_VAULT_PATH;
  const total = { projects: 0, parsed: 0, inserted: 0, deduped: 0 };
  const store = openStore();
  const projects = listProjects(vaultPath);
  total.projects = projects.length;
  for (const p of projects) {
    const dir = getProjectDir(p.name, vaultPath);
    if (!fs.existsSync(path.join(dir, DASHBOARD_FILE))) continue;
    const run = () => {
      if (!opts.dryRun) store.purgeLegacyImports(p.name);
      const r = importProjectHistory(store, p.name, dir, { dryRun: opts.dryRun });
      if (!opts.dryRun) store.setMeta(`imported:${p.name}`, new Date().toISOString());
      return r;
    };
    const r = opts.dryRun ? run() : withFileLockSync(dir, run);
    total.parsed += r.parsed;
    total.inserted += r.inserted;
    total.deduped += r.deduped;
  }
  return total;
}
