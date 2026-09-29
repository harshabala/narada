import { createHash, randomBytes, timingSafeEqual } from "node:crypto";
import * as fs from "node:fs";
import * as os from "node:os";
import * as path from "node:path";

export const PROJECT_NAME_RE = /^[A-Za-z0-9][A-Za-z0-9 ._-]{0,63}$/;

export function naradaHome(): string {
  return process.env.NARADA_HOME || path.join(os.homedir(), ".narada");
}

export function tokenPath(): string {
  return path.join(naradaHome(), "token");
}

export function prevTokenPath(): string {
  return `${tokenPath()}.prev`;
}

export const ROTATE_GRACE_MS = 120_000;
const TOKEN_RE = /^[\x21-\x7e]{32,256}$/;

/** Returns the token in `file`, or null when it is absent, short, or contains anything but printable non-space ASCII. */
export function readTokenFile(file: string): string | null {
  try {
    const t = fs.readFileSync(file, "utf-8").trim();
    return TOKEN_RE.test(t) ? t : null;
  } catch {
    return null;
  }
}

export interface PrevToken {
  token: string;
  expiresAt: number;
}

/** Reads token.prev ({"token","expires_at"}); malformed or weak content yields null (never accepted). */
export function readPrevToken(file: string = prevTokenPath()): PrevToken | null {
  try {
    const o = JSON.parse(fs.readFileSync(file, "utf-8"));
    if (typeof o?.token !== "string" || !TOKEN_RE.test(o.token) || !Number.isFinite(o?.expires_at)) return null;
    return { token: o.token, expiresAt: o.expires_at };
  } catch {
    return null;
  }
}

export function getBridgeToken(): string {
  const file = tokenPath();
  const read = () => readTokenFile(file);
  const existing = read();
  if (existing) return existing;
  fs.mkdirSync(path.dirname(file), { recursive: true, mode: 0o700 });
  try {
    fs.writeFileSync(file, `${randomBytes(32).toString("hex")}\n`, { mode: 0o600, flag: "wx" });
  } catch (err: any) {
    if (err?.code !== "EEXIST") throw err;
  }
  fs.chmodSync(file, 0o600);
  const created = read();
  if (!created) throw new Error(`Bridge token at ${file} is invalid (too short or contains unexpected characters); run \`narada token rotate\` to replace it.`);
  return created;
}

export function tokenFingerprint(token: string): string {
  return createHash("sha256").update(token).digest("hex").slice(0, 12);
}

function fileSig(file: string): string {
  try {
    const st = fs.statSync(file);
    return `${st.ino}:${st.mtimeMs}:${st.size}`;
  } catch {
    return "-";
  }
}

/**
 * Checks bearer tokens against the current token and, during a rotation grace window, the previous one.
 * Files are re-read on a failed check at most once per second, or immediately when their inode/mtime changed
 * (a stat is cheap and only happens on failures), so a rotation takes effect without a restart.
 */
export class TokenVerifier {
  private current: string;
  private prev: PrevToken | null;
  private sig: string;
  private lastReload: number;

  constructor(
    initial?: string,
    private readonly now: () => number = () => Date.now(),
  ) {
    this.current = initial ?? getBridgeToken();
    this.prev = readPrevToken();
    this.sig = fileSig(tokenPath()) + fileSig(prevTokenPath());
    this.lastReload = this.now();
  }

  private reload(): void {
    this.lastReload = this.now();
    this.sig = fileSig(tokenPath()) + fileSig(prevTokenPath());
    const cur = readTokenFile(tokenPath());
    if (cur) this.current = cur;
    this.prev = readPrevToken();
  }

  private check(presented: string): boolean {
    const okCur = tokensMatch(presented, this.current);
    const p = this.prev;
    const okPrev = p !== null && this.now() < p.expiresAt && tokensMatch(presented, p.token);
    return okCur || okPrev;
  }

  verify(presented: string): boolean {
    if (this.check(presented)) return true;
    const changed = fileSig(tokenPath()) + fileSig(prevTokenPath()) !== this.sig;
    if (!changed && this.now() - this.lastReload < 1000) return false;
    this.reload();
    return this.check(presented);
  }
}

export interface RateLimitConfig {
  read: number;
  write: number;
  windowMs: number;
  problems: string[];
}

export function rateLimitConfig(env: Record<string, string | undefined> = process.env): RateLimitConfig {
  const problems: string[] = [];
  const num = (name: string, def: number): number => {
    const raw = env[name];
    if (raw === undefined || raw === "") return def;
    const n = Number(raw);
    if (Number.isInteger(n) && n > 0) return n;
    problems.push(`${name}=${JSON.stringify(raw)} is not a positive integer; using ${def}`);
    return def;
  };
  return {
    read: num("NARADA_RATE_READ", 600),
    write: num("NARADA_RATE_WRITE", 120),
    windowMs: num("NARADA_RATE_WINDOW_MS", 60_000),
    problems,
  };
}

/** Sliding-window log limiter keyed by an opaque string (a token fingerprint, never a token). */
export class RateLimiter {
  private hits = new Map<string, number[]>();
  private lastSweep = 0;

  constructor(
    private readonly windowMs: number,
    private readonly now: () => number = () => Date.now(),
  ) {}

  /** Returns 0 when allowed (and counts the hit), else the seconds to wait before retrying. */
  check(key: string, limit: number): number {
    const t = this.now();
    const cutoff = t - this.windowMs;
    let arr = this.hits.get(key);
    if (arr) {
      let i = 0;
      while (i < arr.length && arr[i]! <= cutoff) i++;
      if (i) arr = arr.slice(i);
    } else arr = [];
    if (arr.length >= limit) {
      this.hits.set(key, arr);
      return Math.max(1, Math.ceil((arr[0]! + this.windowMs - t) / 1000));
    }
    arr.push(t);
    this.hits.set(key, arr);
    if (t - this.lastSweep > this.windowMs) {
      this.lastSweep = t;
      for (const [k, v] of this.hits) if (v.length === 0 || v[v.length - 1]! <= cutoff) this.hits.delete(k);
    }
    return 0;
  }
}

function deny(status: number, code: string, extra: Record<string, string> = {}): Response {
  return new Response(JSON.stringify({ error: code }), {
    status,
    headers: { "Content-Type": "application/json", ...extra },
  });
}

function tokensMatch(presented: string, expected: string): boolean {
  const a = Buffer.from(presented);
  const b = Buffer.from(expected);
  return a.length === b.length && timingSafeEqual(a, b);
}

export function guardRequest(req: Request, port: number, token: string | TokenVerifier): Response | null {
  return guardRequestDetailed(req, port, token).blocked;
}

/** Like guardRequest, plus the fingerprint of the presented token when it authenticated (null otherwise). */
export function guardRequestDetailed(req: Request, port: number, token: string | TokenVerifier): { blocked: Response | null; fingerprint: string | null } {
  const url = new URL(req.url);
  const blockedWith = (r: Response) => ({ blocked: r, fingerprint: null });
  let fingerprint: string | null = null;

  const host = (req.headers.get("host") || "").toLowerCase();
  if (host !== `127.0.0.1:${port}` && host !== `localhost:${port}`) {
    return blockedWith(deny(403, "host_not_allowed"));
  }

  const origin = req.headers.get("origin");
  if (origin !== null && origin !== `http://127.0.0.1:${port}` && origin !== `http://localhost:${port}`) {
    return blockedWith(deny(403, "origin_not_allowed"));
  }

  const isPublicProbe = url.pathname === "/" || url.pathname === "/health";
  if (!isPublicProbe) {
    const match = /^Bearer (.+)$/.exec(req.headers.get("authorization") || "");
    const presented = match?.[1] ?? "";
    const ok = match !== null && (typeof token === "string" ? tokensMatch(presented, token) : token.verify(presented));
    if (!ok) return blockedWith(deny(401, "unauthorized", { "WWW-Authenticate": "Bearer" }));
    fingerprint = tokenFingerprint(presented);
  }

  if (req.method === "POST") {
    const type = (req.headers.get("content-type") || "").toLowerCase();
    const isJson = type.startsWith("application/json");
    const isUpload = type.startsWith("multipart/form-data") && url.pathname === "/api/snapshot";
    if (!isJson && !isUpload) return { blocked: deny(415, "unsupported_media_type"), fingerprint };
  }

  return { blocked: null, fingerprint };
}
