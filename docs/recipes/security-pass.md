---
name: security-pass
purpose: Check a change for secrets, invented facts, and a weakened safety rule
tier: heavy
scope: the diff and the project's safety tests
inputs: [diff, safety-tests]
skills: [security-review]
doneWhen: the safety tests still fail closed and no secret is in the diff
---

## Steps
- Read the diff for tokens, keys, and invented identifiers.
- Run the project's safety tests and do not weaken them.

## Checks
- No secret is committed.
- The tripwire or allowlist still rejects the forbidden path.
