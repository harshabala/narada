import { randomBytes, timingSafeEqual } from "node:crypto";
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

export function getBridgeToken(): string {
  const file = tokenPath();
  const read = () => {
    try {
      const t = fs.readFileSync(file, "utf-8").trim();
      return t.length >= 32 ? t : null;
    } catch {
      return null;
    }
  };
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
  if (!created) throw new Error(`Could not create bridge token at ${file}`);
  return created;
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

export function guardRequest(req: Request, port: number, token: string): Response | null {
  const url = new URL(req.url);

  const host = (req.headers.get("host") || "").toLowerCase();
  if (host !== `127.0.0.1:${port}` && host !== `localhost:${port}`) {
    return deny(403, "host_not_allowed");
  }

  const origin = req.headers.get("origin");
  if (origin !== null && origin !== `http://127.0.0.1:${port}` && origin !== `http://localhost:${port}`) {
    return deny(403, "origin_not_allowed");
  }

  const isPublicProbe = url.pathname === "/" || url.pathname === "/health";
  if (!isPublicProbe) {
    const match = /^Bearer (.+)$/.exec(req.headers.get("authorization") || "");
    if (!match || !tokensMatch(match[1] ?? "", token)) {
      return deny(401, "unauthorized", { "WWW-Authenticate": "Bearer" });
    }
  }

  if (req.method === "POST") {
    const type = (req.headers.get("content-type") || "").toLowerCase();
    const isJson = type.startsWith("application/json");
    const isUpload = type.startsWith("multipart/form-data") && url.pathname === "/api/snapshot";
    if (!isJson && !isUpload) return deny(415, "unsupported_media_type");
  }

  return null;
}
