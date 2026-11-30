---
name: review-and-merge
purpose: Review a branch and record the keep or revert decision
tier: standard
scope: one agent branch
inputs: [commit, tests]
skills: []
doneWhen: the decision is in the agent log and uncommitted notes were not discarded
---

## Steps
- Run the project's check before keeping a commit.
- Log keep or revert, and do not discard uncommitted notes.

## Checks
- main was not merged.
- The check output was read.
