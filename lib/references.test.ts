import { mkdtempSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { describe, expect, test } from "bun:test";
import { getBrief } from "./brief.ts";
import { Store } from "./store.ts";
import {
  acceptFetchResult,
  firecrawlSpawnEnv,
  missingBinaryMessage,
  readReference,
  referenceIndex,
  storeReference,
} from "./references.ts";

const html = `<html><head><title>Fixture docs</title><script>secret()</script></head>
<body><p>The answer is local.</p><a href="https://example.test/other">other</a></body></html>`;

describe("references", () => {
  test("a stored page strips scripts, does not follow links, and the brief index hides the body", () => {
    const dir = mkdtempSync(join(tmpdir(), "narada-ref-"));
    const stored = storeReference({
      dir,
      url: "http://127.0.0.1:9/docs",
      html,
      fetchedAt: "2026-11-22T00:00:00.000Z",
    });

    expect(stored.links).toEqual(["https://example.test/other"]);
    expect(stored.filesWritten).toBe(1);
    const full = readReference(dir, stored.slug);
    expect(full).toContain("untrusted");
    expect(full).toContain("The answer is local.");
    expect(full).not.toContain("secret()");
    expect(full).toContain("http://127.0.0.1:9/docs");

    const index = referenceIndex(dir);
    expect(index).toEqual(["Fixture docs — http://127.0.0.1:9/docs"]);
    expect(index.join("\n")).not.toContain("The answer is local.");
  });

  test("a cloud result is refused and the spawn never carries a key", () => {
    expect(() => acceptFetchResult({ source: "firecrawl-cloud", markdown: "x" })).toThrow(/cloud/i);
    const env = firecrawlSpawnEnv({ FIRECRAWL_API_KEY: "secret", PATH: "/usr/bin" });
    expect(env.FIRECRAWL_CLOUD).toBe("off");
    expect(env.FIRECRAWL_API_KEY).toBeUndefined();
    expect(env.PATH).toBe("/usr/bin");
    expect(missingBinaryMessage()).toBe("cargo install firecrawl-local");
  });

  test("the project brief lists the index and not the page body", () => {
    const root = mkdtempSync(join(tmpdir(), "narada-ref-root-"));
    const home = mkdtempSync(join(tmpdir(), "narada-ref-home-"));
    const store = new Store(join(home, "narada.db"));
    store.registerProject("Demo", root);
    storeReference({
      dir: join(root, "references"),
      url: "http://127.0.0.1:9/docs",
      html,
      fetchedAt: "2026-11-22T00:00:00.000Z",
    });
    const brief = getBrief("Demo", store).brief;
    expect(brief).toContain("Fixture docs — http://127.0.0.1:9/docs");
    expect(brief).not.toContain("The answer is local.");
    expect(brief).not.toContain("secret()");
  });
});
