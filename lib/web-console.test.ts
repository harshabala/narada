import { afterAll, beforeAll, describe, expect, test } from "bun:test";
import * as fs from "node:fs";
import * as os from "node:os";
import * as path from "node:path";
import { spawn, type ChildProcess } from "node:child_process";
import { renderWebConsoleHtml } from "./web-console.ts";
import { extractToken, guardRequestDetailed, isPublicProbe, TokenVerifier } from "./security.ts";

const ROOT = path.resolve(import.meta.dir, "..");
const TEST_PORT = 4789;
const BASE_URL = `http://127.0.0.1:${TEST_PORT}`;

describe("Web Console HTML Rendering (renderWebConsoleHtml)", () => {
  test("renders valid HTML document with Parchment Cinnabar brand tokens and design system", () => {
    const html = renderWebConsoleHtml();

    // DOCTYPE and HTML envelope
    expect(html).toMatch(/^<!DOCTYPE html>/i);
    expect(html).toContain('<html lang="en" class="dark">');
    expect(html).toContain("<title>Narada · Background Supervisor & Approval Console</title>");

    // Parchment Cinnabar design tokens from brand.md and DESIGN.md
    expect(html).toContain("--bg-base: #F7F1EA;");
    expect(html).toContain("--bg-elevated: #FFFFFF;");
    expect(html).toContain("--fg-base: #1C1814;");
    expect(html).toContain("--fg-muted: #6B6258;");
    expect(html).toContain("--primary: #9B3A2E;");
    expect(html).toContain("--primary-accent: #C24A3A;");
    expect(html).toContain("--border: #DFD7CA;");

    // Dark mode tokens
    expect(html).toContain("--bg-base: #1C1814;");
    expect(html).toContain("--bg-elevated: #27221C;");
    expect(html).toContain("--primary: #C24A3A;");

    // Semantic status tokens
    expect(html).toContain("--status-live-bg:");
    expect(html).toContain("--status-live-dot:");
    expect(html).toContain("--status-blocked-bg:");
    expect(html).toContain("--status-blocked-dot:");

    // Core views and layout elements
    expect(html).toContain('id="statusPill"');
    expect(html).toContain('id="themeToggleBtn"');
    expect(html).toContain('id="projectTabs"');
    expect(html).toContain('id="projectCount"');
    expect(html).toContain('id="claimsList"');
    expect(html).toContain('id="approvalsList"');
    expect(html).toContain('id="approvalsCard"');
    expect(html).toContain('id="timeline"');
    expect(html).toContain('id="btnRunGoal"');
    expect(html).toContain('id="btnToggleAutostart"');

    // Token inputs
    expect(html).toContain('id="inputBridgeToken"');
    expect(html).toContain('id="inputHumanToken"');
    expect(html).toContain('id="btnSaveTokens"');

    // SSE connection hookup
    expect(html).toContain("new EventSource(sseUrl)");
    expect(html).toContain('addEventListener("heartbeat"');
    expect(html).toContain('addEventListener("store_event"');
    expect(html).toContain('addEventListener("attention"');
    expect(html).toContain('addEventListener("projects_changed"');

    // Accessibility & Reduced Motion hardening
    expect(html).toContain("prefers-reduced-motion: reduce");
    expect(html).toContain(":focus-visible");
    expect(html).toContain('id="statusPill" class="status-pill" role="status" aria-live="polite"');
    expect(html).toContain('id="projectTabs" class="project-tabs" role="tablist"');
    expect(html).toContain('id="timeline" class="timeline-container" aria-live="polite" aria-relevant="additions"');
    expect(html).toContain('id="themeToggleBtn" class="btn-icon"');
    expect(html).toContain('aria-pressed="true"');
  });

  test("injects options (project, token, port, pid, exportAccess) into initial state", () => {
    const html = renderWebConsoleHtml({
      project: "proj-persephone",
      token: "agent-token-xyz-1234567890abcdef",
      humanToken: "human-token-abc-9876543210fedcba",
      port: 8888,
      pid: 54321,
      exportAccess: "blocked",
    });

    expect(html).toContain('activeProject: "proj-persephone"');
    expect(html).toContain('bridgeToken: "agent-token-xyz-1234567890abcdef"');
    expect(html).toContain('humanToken: "human-token-abc-9876543210fedcba"');
    expect(html).toContain('value="agent-token-xyz-1234567890abcdef"');
    expect(html).toContain('value="human-token-abc-9876543210fedcba"');
    expect(html).toContain("8888");
    expect(html).toContain("54321");
    expect(html).toContain("blocked");
  });
});

describe("Security and Token Extraction", () => {
  test("isPublicProbe identifies /console, /, and /health", () => {
    expect(isPublicProbe(new URL("http://localhost:4040/console"))).toBe(true);
    expect(isPublicProbe(new URL("http://localhost:4040/console?project=test"))).toBe(true);
    expect(isPublicProbe(new URL("http://localhost:4040/"))).toBe(true);
    expect(isPublicProbe(new URL("http://localhost:4040/health"))).toBe(true);
    expect(isPublicProbe(new URL("http://localhost:4040/api/tasks"))).toBe(false);
    expect(isPublicProbe(new URL("http://localhost:4040/api/events"))).toBe(false);
  });

  test("extractToken extracts from Authorization header or ?token query param", () => {
    const reqWithHeader = new Request("http://localhost:4040/api/tasks", {
      headers: { Authorization: "Bearer header-token-value-1234567890" },
    });
    expect(extractToken(reqWithHeader)).toBe("header-token-value-1234567890");

    const reqWithQuery = new Request("http://localhost:4040/api/events?token=query-token-value-1234567890");
    expect(extractToken(reqWithQuery)).toBe("query-token-value-1234567890");

    const reqWithBoth = new Request("http://localhost:4040/api/events?token=query-tok", {
      headers: { Authorization: "Bearer header-tok" },
    });
    expect(extractToken(reqWithBoth)).toBe("header-tok");

    const reqWithoutToken = new Request("http://localhost:4040/api/tasks");
    expect(extractToken(reqWithoutToken)).toBeNull();
  });

  test("guardRequestDetailed allows /console probe without credentials", () => {
    const verifier = new TokenVerifier("secret-bridge-token-value-1234567890");
    const req = new Request("http://127.0.0.1:4040/console", {
      headers: { host: "127.0.0.1:4040" },
    });
    const result = guardRequestDetailed(req, 4040, verifier);
    expect(result.blocked).toBeNull();
  });

  test("guardRequestDetailed authenticates requests using ?token query parameter", () => {
    const testToken = "valid-token-32-chars-long-abcdef1234567890";
    const verifier = new TokenVerifier(testToken);

    // Protected API with valid query token
    const okReq = new Request(`http://127.0.0.1:4040/api/attention?token=${testToken}`, {
      headers: { host: "127.0.0.1:4040" },
    });
    const okResult = guardRequestDetailed(okReq, 4040, verifier);
    expect(okResult.blocked).toBeNull();
    expect(okResult.fingerprint).not.toBeNull();

    // Protected API with invalid query token
    const badReq = new Request(`http://127.0.0.1:4040/api/attention?token=invalid-tok`, {
      headers: { host: "127.0.0.1:4040" },
    });
    const badResult = guardRequestDetailed(badReq, 4040, verifier);
    expect(badResult.blocked?.status).toBe(401);
  });
});

describe("Server HTTP Console Routes and Content Negotiation", () => {
  let bridgeProc: ChildProcess;
  let tmpHome: string;
  let tmpExport: string;
  let token: string;

  beforeAll(async () => {
    tmpHome = fs.mkdtempSync(path.join(os.tmpdir(), "narada-console-home-"));
    tmpExport = fs.mkdtempSync(path.join(os.tmpdir(), "narada-console-export-"));
    token = "bridge-test-token-0123456789abcdef0123456789abcdef";
    fs.writeFileSync(path.join(tmpHome, "token"), `${token}\n`, { mode: 0o600 });

    const env = {
      ...process.env,
      NARADA_HOME: tmpHome,
      NARADA_EXPORT_DIR: tmpExport,
      NARADA_SKIP_VAULT_GIT: "1",
      PORT: String(TEST_PORT),
    };

    bridgeProc = spawn("bun", ["run", "http-server.ts"], { cwd: ROOT, env, stdio: "ignore" });

    // Wait for server to become healthy
    for (let i = 0; i < 200; i++) {
      try {
        const res = await fetch(`${BASE_URL}/health`);
        if (res.ok) break;
      } catch {}
      await Bun.sleep(50);
      if (i === 199) throw new Error("Test bridge server failed to start");
    }
  });

  afterAll(() => {
    if (bridgeProc && bridgeProc.exitCode === null) {
      bridgeProc.kill();
    }
    try {
      fs.rmSync(tmpHome, { recursive: true, force: true });
      fs.rmSync(tmpExport, { recursive: true, force: true });
    } catch {}
  });

  test("GET /console returns HTML web console with no-store cache control", async () => {
    const res = await fetch(`${BASE_URL}/console`);
    expect(res.status).toBe(200);
    expect(res.headers.get("content-type")).toContain("text/html");
    expect(res.headers.get("cache-control")).toBe("no-store");

    const html = await res.text();
    expect(html).toContain("<!DOCTYPE html>");
    expect(html).toContain("Narada · Background Supervisor & Approval Console");
    expect(html).toContain('id="projectTabs"');
  });

  test("GET /console?project=alpha&token=... passes parameters to rendered HTML", async () => {
    const res = await fetch(`${BASE_URL}/console?project=alpha-project&token=${token}`);
    expect(res.status).toBe(200);
    const html = await res.text();
    expect(html).toContain('activeProject: "alpha-project"');
    expect(html).toContain(token);
  });

  test("GET / and /health return HTML when Accept header includes text/html", async () => {
    const resRootHtml = await fetch(`${BASE_URL}/`, {
      headers: { Accept: "text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8" },
    });
    expect(resRootHtml.status).toBe(200);
    expect(resRootHtml.headers.get("content-type")).toContain("text/html");
    const html1 = await resRootHtml.text();
    expect(html1).toContain("<!DOCTYPE html>");
    expect(html1).toContain("Narada · Background Supervisor & Approval Console");

    const resHealthHtml = await fetch(`${BASE_URL}/health`, {
      headers: { Accept: "text/html" },
    });
    expect(resHealthHtml.status).toBe(200);
    expect(resHealthHtml.headers.get("content-type")).toContain("text/html");
    const html2 = await resHealthHtml.text();
    expect(html2).toContain("<!DOCTYPE html>");
  });

  test("GET /health without text/html Accept header returns JSON probe info", async () => {
    const resJson = await fetch(`${BASE_URL}/health`, {
      headers: { Accept: "application/json" },
    });
    expect(resJson.status).toBe(200);
    expect(resJson.headers.get("content-type")).toContain("application/json");
    const body = (await resJson.json()) as any;
    expect(body.name).toBe("narada-bridge");
    expect(body.status).toBe("active");
  });

  test("EventSource /api/events accepts ?token= query parameter", async () => {
    const res = await fetch(`${BASE_URL}/api/events?token=${token}`);
    expect(res.status).toBe(200);
    expect(res.headers.get("content-type")).toBe("text/event-stream");
    // Read the first chunk to verify initial SSE payload
    const reader = res.body?.getReader();
    expect(reader).toBeDefined();
    if (reader) {
      const { value } = await reader.read();
      const text = new TextDecoder().decode(value);
      expect(text).toContain("connected");
      reader.cancel();
    }
  });
});

describe("Terminology Compliance", () => {
  test("lib/web-console.ts and lib/web-console.test.ts contain no forbidden storage terms", () => {
    const consoleSrc = fs.readFileSync(path.join(import.meta.dir, "web-console.ts"), "utf-8");
    const testSrc = fs.readFileSync(path.join(import.meta.dir, "web-console.test.ts"), "utf-8");

    // The forbidden brand name must not appear in web console source or test files.
    // We check via character decomposition so this test file itself does not literally write the term.
    const forbiddenTerm = ["O", "b", "s", "i", "d", "i", "a", "n"].join("");
    const regex = new RegExp(forbiddenTerm, "i");

    expect(regex.test(consoleSrc)).toBe(false);
    expect(regex.test(testSrc)).toBe(false);
  });
});
