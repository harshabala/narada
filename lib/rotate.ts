import { randomBytes } from "node:crypto";
import * as fs from "node:fs";
import * as path from "node:path";
import { ROTATE_GRACE_MS, humanTokenPath, prevHumanTokenPath, prevTokenPath, readTokenFile, tokenPath } from "./security.ts";

const LOCK_STALE_MS = 10_000;
const LOCK_WAIT_MS = 10_000;

function writeAtomic(file: string, content: string): void {
  const tmp = `${file}.${process.pid}.${randomBytes(4).toString("hex")}.tmp`;
  try {
    fs.writeFileSync(tmp, content, { mode: 0o600, flag: "wx" });
    fs.chmodSync(tmp, 0o600);
    fs.renameSync(tmp, file);
  } catch (err) {
    try {
      fs.unlinkSync(tmp);
    } catch {}
    throw err;
  }
}

function withLock<T>(file: string, fn: () => T): T {
  const lock = `${file}.lock`;
  const deadline = Date.now() + LOCK_WAIT_MS;
  for (;;) {
    try {
      fs.closeSync(fs.openSync(lock, "wx", 0o600));
      break;
    } catch (err: any) {
      if (err?.code !== "EEXIST") throw err;
      try {
        if (Date.now() - fs.statSync(lock).mtimeMs > LOCK_STALE_MS) fs.unlinkSync(lock);
      } catch {}
      if (Date.now() > deadline) throw new Error(`Timed out waiting for the token rotation lock at ${lock}`);
      Bun.sleepSync(15);
    }
  }
  try {
    return fn();
  } finally {
    try {
      fs.unlinkSync(lock);
    } catch {}
  }
}

export interface RotateResult {
  token: string;
  path: string;
  prevPath: string;
  graceUntil: number | null;
}

/**
 * Writes a fresh 64-hex token (0600, temp+rename) and records the previous one in token.prev with an expiry.
 * token.prev is written before the swap, so there is no instant at which the old token is already invalid but
 * unrecorded. A missing or invalid current token is simply replaced (nothing to keep valid).
 */
export function rotateToken(opts: { graceMs?: number; now?: () => number; human?: boolean; env?: Record<string, string | undefined> } = {}): RotateResult {
  const file = opts.human ? humanTokenPath(opts.env) : tokenPath(opts.env);
  const prev = opts.human ? prevHumanTokenPath(opts.env) : prevTokenPath(opts.env);
  const graceMs = opts.graceMs ?? ROTATE_GRACE_MS;
  const now = (opts.now ?? Date.now)();
  fs.mkdirSync(path.dirname(file), { recursive: true, mode: 0o700 });
  return withLock(file, () => {
    const old = readTokenFile(file);
    let graceUntil: number | null = null;
    if (old && graceMs > 0) {
      graceUntil = now + graceMs;
      writeAtomic(prev, `${JSON.stringify({ token: old, expires_at: graceUntil, rotated_at: now })}\n`);
    } else {
      try {
        fs.unlinkSync(prev);
      } catch {}
    }
    const token = randomBytes(32).toString("hex");
    writeAtomic(file, `${token}\n`);
    return { token, path: file, prevPath: prev, graceUntil };
  });
}

export function rotateHumanToken(opts: { graceMs?: number; now?: () => number; env?: Record<string, string | undefined> } = {}): RotateResult {
  return rotateToken({ ...opts, human: true });
}

