# Design Review: Dieter Rams's 10 Principles of Good Design

Evaluation of Narada Hub against Dieter Rams's foundational Ten Principles for Good Design ("Gutes Design").

---

## 1. Good design is innovative
- **Score:** 9 / 10
- **Assessment:** Narada innovates by treating multi-agent local collaboration as an operating system service (a local event bus with task leases and handoffs) rather than another web SaaS wrapper. The integration of native macOS AppKit menu systems with autonomous agent CLI hooks creates a unique developer tool experience.

## 2. Good design makes a product useful
- **Score:** 9 / 10
- **Assessment:** The product directly solves the context-loss problem between autonomous agent sessions. The zero-touch hooks inject handoffs automatically, and the streaming dispatch interface provides instant visibility and cancellation controls.

## 3. Good design is aesthetic
- **Score:** 8.5 / 10
- **Assessment:** The interface uses semantic typography and a warm parchment palette (`#F7F1EA` paper, `#1C1814` dark ink, cinnabar accent `#C24A3A`). Split views and card hierarchies feel native to macOS Sequoia / Tahoe without unnecessary ornamentation.

## 4. Good design makes a product understandable
- **Score:** 9 / 10
- **Assessment:** Empty states no longer present blank screens; instead, each state explains what is happening in a single human sentence (e.g. *"Nothing to do: no open task and no goal check"*) accompanied by immediate actionable buttons.

## 5. Good design is unobtrusive
- **Score:** 9 / 10
- **Assessment:** Narada operates primarily in the background. The menubar icon serves as a subtle monitor; the Hub window surfaces when needed and switches activation policy to `.regular` with standard window controls, then returns to `.accessory` when dismissed.

## 6. Good design is honest
- **Score:** 10 / 10
- **Assessment:** The previous version suffered from deceptive "Auth Ready" labels and silent "Connected" buttons. The current version measures real CLI authentication non-interactively, provides exact terminal fix commands when unauthenticated, and never masks errors as successes.

## 7. Good design is long-lasting
- **Score:** 9 / 10
- **Assessment:** Built on SQLite, JSON Lines audit logs, and standard markdown exports rather than proprietary formats. The database schema versioning ensures data remains accessible across years of upgrades.

## 8. Good design is thorough down to the last detail
- **Score:** 8.5 / 10
- **Assessment:** Every actionKind is styled consistently (primary, secondary, destructive); process termination reliably cleans up process groups; every file modification creates a timestamped backup before writing.

## 9. Good design is environmentally friendly (resource-conscious)
- **Score:** 9 / 10
- **Assessment:** Pure local execution with zero cloud telemetry overhead. SSE heartbeat interval (5s) and debounce batching (250ms) prevent CPU thrashing and preserve laptop battery life.

## 10. Good design is as little design as possible
- **Score:** 9 / 10
- **Assessment:** Stripped away extraneous Obsidian coupling, unnecessary wizard steps, and bloated multi-agent abstractions. Focus is strictly on: Leases, Events, and Handoffs.

---

## Overall Rams Score: 90 / 100
**Verdict: Strong alignment with Rams's principles.** The system is quiet, honest, and functional.
