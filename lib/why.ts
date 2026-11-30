import { execFileSync } from "node:child_process";

export interface StorySession {
  id: string;
  agent: string;
  started: string | null;
  tokens: { fresh: number | null; cached: number | null } | null;
  cacheRatio: number | null;
  url: string | null;
}

export interface Story {
  target: string;
  commits: Array<{ sha: string; author: string; date: string; subject: string; sessions: StorySession[] }>;
  sessions: StorySession[];
  askedBy: string[];
  decisions: string[];
  deadEnds: string[];
  costNote: string;
  gaps: string[];
}

export function buildStory(
  _store: unknown,
  opts: { root: string; target: string; env?: Record<string, string | undefined> },
): Story {
  const raw = execFileSync(
    "git",
    ["log", "--follow", "--reverse", "--format=%H%x1f%an%x1f%aI%x1f%s%x1f%b%x1e", "--", opts.target],
    { cwd: opts.root, encoding: "utf8" },
  );
  const commits = raw.split("\x1e").map((block) => block.trim()).filter(Boolean).map((block) => {
    const [sha, author, date, subject, body = ""] = block.split("\x1f");
    const sessions = [...body.matchAll(/Agent-Session:\s*([A-Za-z0-9_-]+):([A-Za-z0-9_-]+)/g)].map((match) => ({
      id: match[2],
      agent: match[1],
      started: null,
      tokens: null,
      cacheRatio: null,
      url: null,
    }));
    return { sha, author, date, subject, sessions };
  });
  const sessions = commits.flatMap((commit) => commit.sessions);
  const gaps = sessions.length === 0 ? ["No agent session found for these lines"] : [];
  return {
    target: opts.target,
    commits,
    sessions,
    askedBy: [],
    decisions: [],
    deadEnds: [],
    costNote: "",
    gaps,
  };
}
