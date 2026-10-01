# Design Review: Dieter Rams's 10 Principles of Good Design

Evaluation of Narada Hub against Dieter Rams's foundational Ten Principles for Good Design ("Gutes Design").

---

## 1. Good design is innovative
- **Score:** 8.5 / 10
- **Assessment:** Narada innovates by treating multi-agent local collaboration as an operating system service (a local event bus with task leases and handoffs) rather than another web SaaS wrapper. The integration of native macOS AppKit menu systems with autonomous agent CLI hooks creates a unique developer tool experience. Full multi-agent orchestration on this host awaits background launchd daemon activation.

## 2. Good design makes a product useful
- **Score:** 8 / 10
- **Assessment:** Directly addresses context loss across agent sessions. In automated tests, zero-touch hooks inject handoffs automatically. On this host, full utility will be unlocked once the developer enables the session-start and session-end hooks.

## 3. Good design is aesthetic
- **Score:** 8 / 10
- **Assessment:** The interface uses semantic typography and a warm parchment palette (`#F7F1EA` paper, `#1C1814` dark ink, cinnabar accent `#C24A3A`). Split views and card hierarchies feel native to macOS Sequoia / Tahoe; 88 full-window state renders confirm visual consistency across dark and light modes.

## 4. Good design makes a product understandable
- **Score:** 8.5 / 10
- **Assessment:** Empty states no longer present blank screens; instead, each state explains what is happening in a single human sentence (e.g. *"Nothing to do: no open task and no goal check"*) accompanied by immediate actionable buttons.

## 5. Good design is unobtrusive
- **Score:** 8 / 10
- **Assessment:** Narada operates in the background. The menubar icon serves as a subtle monitor; the Hub window surfaces when needed and switches activation policy to `.regular` with standard window controls, then returns to `.accessory` when dismissed.

## 6. Good design is honest
- **Score:** 8.5 / 10
- **Assessment:** Eliminates false "Auth Ready" and false "Needs Login" labels. Non-interactive CLI checks (`claude auth status`, `codex login status`) determine exact status, providing copyable fix commands for unauthenticated agents and an explicit "Can't verify" state for tools without non-interactive probes.

## 7. Good design is long-lasting
- **Score:** 8.5 / 10
- **Assessment:** Built on SQLite, JSON Lines audit logs, and standard markdown exports rather than proprietary formats. The database schema versioning ensures data remains accessible across years of upgrades.

## 8. Good design is thorough down to the last detail
- **Score:** 8 / 10
- **Assessment:** Every actionKind is styled consistently (primary, secondary, destructive); process termination reliably cleans up process groups; every file modification creates a timestamped backup before writing.

## 9. Good design is environmentally friendly (resource-conscious)
- **Score:** 8.5 / 10
- **Assessment:** Pure local execution with zero cloud telemetry overhead. SSE heartbeat interval (5s) and debounce batching (250ms) prevent CPU thrashing and preserve laptop battery life.

## 10. Good design is as little design as possible
- **Score:** 8.5 / 10
- **Assessment:** Stripped away extraneous Obsidian coupling, unnecessary wizard steps, and bloated multi-agent abstractions. Focus is strictly on: Leases, Events, and Handoffs.

---

## Overall Rams Score: 81 / 100
**Verdict: Solid alignment with Rams's principles.** Honest, restrained, and functional; full potential unlocked once host hooks and launchd daemon are active.
