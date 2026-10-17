import * as fs from "node:fs";
import * as os from "node:os";
import * as path from "node:path";
import { DEFAULT_PORT } from "../lib/config.ts";

// Imported first by test_suite.ts so these env vars are set before any lib module reads them.
// The e2e suite always runs against a throwaway home, export folder and port with its own bridge,
// so it can never write into the user's real ~/.narada, export folder or live bridge on :4040.

const realNaradaHome = path.join(os.homedir(), ".narada");
const tmpRoot = fs.realpathSync(os.tmpdir());

export const E2E_ROOT = fs.mkdtempSync(path.join(tmpRoot, "narada-e2e-"));

process.env.NARADA_HOME = path.join(E2E_ROOT, "home");
process.env.NARADA_EXPORT_DIR = path.join(E2E_ROOT, "export");
fs.mkdirSync(process.env.NARADA_HOME, { recursive: true, mode: 0o700 });
fs.mkdirSync(process.env.NARADA_EXPORT_DIR, { recursive: true });
delete process.env.OBSIDIAN_VAULT_PATH;
delete process.env.NARADA_BRIDGE_URL;

function freePort(): number {
  const probe = Bun.serve({ hostname: "127.0.0.1", port: 0, fetch: () => new Response() });
  const port = probe.port!;
  probe.stop(true);
  return port;
}

const requested = Number(process.env.NARADA_TEST_PORT);
const port = Number.isInteger(requested) && requested > 0 ? requested : freePort();
process.env.NARADA_TEST_PORT = String(port);
process.env.NARADA_TEST_ISOLATED = "1";

export function assertIsolated(): void {
  const problems: string[] = [];
  const home = path.resolve(process.env.NARADA_HOME!);
  const exportDir = path.resolve(process.env.NARADA_EXPORT_DIR!);
  if (home === realNaradaHome || !home.startsWith(tmpRoot + path.sep)) problems.push(`NARADA_HOME=${home}`);
  if (!exportDir.startsWith(tmpRoot + path.sep)) problems.push(`NARADA_EXPORT_DIR=${exportDir}`);
  if (Number(process.env.NARADA_TEST_PORT) === DEFAULT_PORT) problems.push(`port ${DEFAULT_PORT} is the live bridge port`);
  if (problems.length > 0) {
    console.error(`Refusing to run the e2e suite outside an isolated sandbox: ${problems.join("; ")}`);
    removeSandbox();
    process.exit(2);
  }
}

export function removeSandbox(): void {
  fs.rmSync(E2E_ROOT, { recursive: true, force: true });
}

assertIsolated();
