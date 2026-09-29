// Test helper (not a test): appends N events to one project through the live store, as a separate process.
import { openStore } from "./store.ts";
import "./vault.ts";

const [project, tag, countRaw] = process.argv.slice(2);
const count = Number(countRaw);
const store = openStore();
for (let i = 0; i < count; i++) {
  store.appendEvent({
    project: project!,
    actor: `Worker-${tag}`,
    type: i % 7 === 6 ? "blocked" : "progress",
    summary: `${tag}-event-${i}`,
    payload: { pm_summary: `summary of ${tag}-event-${i}`, blockers: null, files: [`f${i}.ts`] },
  });
}
store.close();
