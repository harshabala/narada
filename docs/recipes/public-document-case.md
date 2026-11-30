---
name: public-document-case
purpose: Build a test case from public documents without inventing facts
tier: heavy
scope: one small public case
inputs: [public-documents, answer-key]
skills: []
doneWhen: every claim has a verified passage and alleged stays alleged
---

## Steps
- Use public documents only.
- Reject a claim whose span is not in the document.

## Checks
- No invented person, amount, or identifier.
- The fixture count was not padded.
