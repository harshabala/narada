import { expect, test } from "bun:test";
import { FakeExecutor, createExecutor, listExecutors, registerExecutor } from "./executor.ts";

const input = (signal: AbortSignal) => ({ project: "p", taskId: "t", taskTitle: "T", claimId: "c", packet: "", cwd: ".", env: {}, signal });

test("fake executor modes", async () => {
  const emitted: string[] = [];
  const emit = (_t: string, s: string) => void emitted.push(s);
  expect((await new FakeExecutor("ok", 0).run(input(new AbortController().signal), emit as any)).ok).toBe(true);
  expect((await new FakeExecutor("fail", 0).run(input(new AbortController().signal), emit as any)).ok).toBe(false);
  const ctrl = new AbortController();
  const p = new FakeExecutor("hang", 0).run(input(ctrl.signal), emit as any);
  ctrl.abort();
  expect((await p).ok).toBe(false);
  expect(emitted.length).toBe(3);
});

test("registry", () => {
  registerExecutor("zz", () => new FakeExecutor("ok", 0));
  expect(listExecutors()).toContain("fake");
  expect(createExecutor("zz")).not.toBeNull();
  expect(createExecutor("nope")).toBeNull();
});
