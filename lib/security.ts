import { createHash, randomBytes, timingSafeEqual } from "node:crypto";
import * as fs from "node:fs";
import * as os from "node:os";
import * as path from "node:path";
import { resolvePort } from "./paths.ts";

export const PROJECT_NAME_RE = /^[A-Za-z0-9][A-Za-z0-9 ._-]{0,63}$/;

export function naradaHome(env: Record<string, string | undefined> = process.env): string {
  return env.NARADA_HOME || path.join(os.homedir(), ".narada");
}

export function tokenPath(env: Record<string, string | undefined> = process.env): string {
  return path.join(naradaHome(env), "token");
}

export function prevTokenPath(env: Record<string, string | undefined> = process.env): string {
  return `${tokenPath(env)}.prev`;
}

export function humanTokenPath(env: Record<string, string | undefined> = process.env): string {
  return path.join(naradaHome(env), "human.token");
}

export function prevHumanTokenPath(env: Record<string, string | undefined> = process.env): string {
  return `${humanTokenPath(env)}.prev`;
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

function loadOrCreateTokenAt(file: string, label: string): string {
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
  if (!created) throw new Error(`${label} at ${file} is invalid (too short or contains unexpected characters); run \`narada token rotate\` to replace it.`);
  return created;
}

export function getBridgeToken(env: Record<string, string | undefined> = process.env): string {
  return loadOrCreateTokenAt(tokenPath(env), "Bridge token");
}

export const loadOrCreateToken = getBridgeToken;

export function loadOrCreateHumanToken(env: Record<string, string | undefined> = process.env): string {
  return loadOrCreateTokenAt(humanTokenPath(env), "Human approval token");
}

export const getHumanToken = loadOrCreateHumanToken;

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

export interface TokenVerifierPaths {
  tokenPath: () => string;
  prevTokenPath: () => string;
  loadOrCreate: () => string;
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
  private readonly paths: TokenVerifierPaths;

  constructor(
    initial?: string,
    private readonly now: () => number = () => Date.now(),
    paths?: TokenVerifierPaths,
  ) {
    this.paths = paths ?? {
      tokenPath: () => tokenPath(),
      prevTokenPath: () => prevTokenPath(),
      loadOrCreate: () => getBridgeToken(),
    };
    this.current = initial ?? this.paths.loadOrCreate();
    this.prev = readPrevToken(this.paths.prevTokenPath());
    this.sig = fileSig(this.paths.tokenPath()) + fileSig(this.paths.prevTokenPath());
    this.lastReload = this.now();
  }

  private reload(): void {
    this.lastReload = this.now();
    const tp = this.paths.tokenPath();
    const pp = this.paths.prevTokenPath();
    this.sig = fileSig(tp) + fileSig(pp);
    const cur = readTokenFile(tp);
    if (cur) this.current = cur;
    this.prev = readPrevToken(pp);
  }

  private check(presented: string): boolean {
    const okCur = tokensMatch(presented, this.current);
    const p = this.prev;
    const okPrev = p !== null && this.now() < p.expiresAt && tokensMatch(presented, p.token);
    return okCur || okPrev;
  }

  verify(presented: string): boolean {
    if (this.check(presented)) return true;
    const changed = fileSig(this.paths.tokenPath()) + fileSig(this.paths.prevTokenPath()) !== this.sig;
    if (!changed && this.now() - this.lastReload < 1000) return false;
    this.reload();
    return this.check(presented);
  }
}

export class HumanTokenVerifier extends TokenVerifier {
  constructor(
    initial?: string,
    now: () => number = () => Date.now(),
    env: Record<string, string | undefined> = process.env,
  ) {
    super(initial, now, {
      tokenPath: () => humanTokenPath(env),
      prevTokenPath: () => prevHumanTokenPath(env),
      loadOrCreate: () => loadOrCreateHumanToken(env),
    });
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

function checkVerifier(presented: string, token: string | TokenVerifier): boolean {
  if (!presented) return false;
  return typeof token === "string" ? tokensMatch(presented, token) : token.verify(presented);
}

export interface GuardOptions {
  port?: number;
  token?: string | TokenVerifier;
  humanToken?: string | TokenVerifier;
  requireScope?: "agent" | "human";
  env?: Record<string, string | undefined>;
}

export function isPublicProbe(url: URL): boolean {
  return url.pathname === "/" || url.pathname === "/health" || url.pathname === "/console";
}

export function extractToken(req: Request): string | null {
  const auth = req.headers.get("authorization");
  if (auth) {
    const match = /^Bearer (.+)$/.exec(auth);
    if (match?.[1]?.trim()) return match[1].trim();
  }
  try {
    const url = new URL(req.url);
    const param = url.searchParams.get("token")?.trim();
    if (param) return param;
  } catch {}
  return null;
}

export function guardRequest(req: Request, port: number, token: string | TokenVerifier, opts?: GuardOptions): Response | null {
  return guardRequestDetailed(req, port, token, opts).blocked;
}

/** Like guardRequest, plus the fingerprint of the presented token when it authenticated (null otherwise). */
export function guardRequestDetailed(
  req: Request,
  port: number,
  token: string | TokenVerifier,
  opts?: GuardOptions,
): { blocked: Response | null; fingerprint: string | null } {
  if (opts?.requireScope === "human") {
    return guardHumanRequestDetailed(req, { ...opts, port, token });
  }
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

  if (!isPublicProbe(url)) {
    const presented = extractToken(req) ?? "";
    const humanHeader = (req.headers.get("x-narada-human-token") || "").trim();
    const hasBearer = presented !== "";
    const okAgent = hasBearer && checkVerifier(presented, token);
    const okHuman =
      opts?.humanToken !== undefined &&
      ((hasBearer && checkVerifier(presented, opts.humanToken)) || (humanHeader !== "" && checkVerifier(humanHeader, opts.humanToken)));
    if (!okAgent && !okHuman) return blockedWith(deny(401, "unauthorized", { "WWW-Authenticate": "Bearer" }));
    fingerprint = tokenFingerprint(okHuman && humanHeader ? humanHeader : presented);
  }

  if (req.method === "POST") {
    const type = (req.headers.get("content-type") || "").toLowerCase();
    const isJson = type.startsWith("application/json");
    const isUpload = type.startsWith("multipart/form-data") && url.pathname === "/api/snapshot";
    if (!isJson && !isUpload) return { blocked: deny(415, "unsupported_media_type"), fingerprint };
  }

  return { blocked: null, fingerprint };
}

export function guardHumanRequest(
  req: Request,
  portOrOpts?: number | GuardOptions,
  humanToken?: string | TokenVerifier,
  agentToken?: string | TokenVerifier,
): Response | null {
  return guardHumanRequestDetailed(req, portOrOpts, humanToken, agentToken).blocked;
}

export function guardHumanRequestDetailed(
  req: Request,
  portOrOpts?: number | GuardOptions,
  humanToken?: string | TokenVerifier,
  agentToken?: string | TokenVerifier,
): { blocked: Response | null; fingerprint: string | null } {
  const opts: GuardOptions =
    typeof portOrOpts === "number"
      ? { port: portOrOpts, humanToken, token: agentToken }
      : { ...(portOrOpts ?? {}), ...(humanToken ? { humanToken } : {}), ...(agentToken ? { token: agentToken } : {}) };
  const url = new URL(req.url);
  const fromUrl = Number(url.port);
  const port =
    opts.port ??
    (Number.isInteger(fromUrl) && fromUrl >= 1 && fromUrl <= 65535 ? fromUrl : resolvePort(opts.env ?? process.env));
  const blockedWith = (r: Response) => ({ blocked: r, fingerprint: null });

  const hostHeader = req.headers.get("host");
  if (hostHeader !== null) {
    const host = hostHeader.toLowerCase();
    if (host !== `127.0.0.1:${port}` && host !== `localhost:${port}`) {
      return blockedWith(deny(403, "host_not_allowed"));
    }
  } else if (url.hostname !== "127.0.0.1" && url.hostname !== "localhost") {
    return blockedWith(deny(403, "host_not_allowed"));
  }

  const origin = req.headers.get("origin");
  if (origin !== null && origin !== `http://127.0.0.1:${port}` && origin !== `http://localhost:${port}`) {
    return blockedWith(deny(403, "origin_not_allowed"));
  }

  const expectedHuman = opts.humanToken ?? loadOrCreateHumanToken(opts.env);
  const headerHuman = (req.headers.get("x-narada-human-token") || "").trim();
  const bearer = extractToken(req) ?? "";

  let authenticatedToken: string | null = null;
  if (headerHuman && checkVerifier(headerHuman, expectedHuman)) {
    authenticatedToken = headerHuman;
  } else if (bearer && checkVerifier(bearer, expectedHuman)) {
    authenticatedToken = bearer;
  }

  if (!authenticatedToken) {
    if (!headerHuman && !bearer) {
      return blockedWith(deny(401, "unauthorized", { "WWW-Authenticate": "Bearer" }));
    }
    return blockedWith(deny(403, "Forbidden: human approval token required"));
  }

  if (req.method === "POST") {
    const type = (req.headers.get("content-type") || "").toLowerCase();
    if (type && !type.startsWith("application/json")) {
      return { blocked: deny(415, "unsupported_media_type"), fingerprint: tokenFingerprint(authenticatedToken) };
    }
  }

  return { blocked: null, fingerprint: tokenFingerprint(authenticatedToken) };
}

