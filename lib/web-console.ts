/**
 * Narada Web Console — Real-Time Zero-Dependency Operator Dashboard
 *
 * Real-time background supervisor & approval console.
 * Conforms to brand.md and DESIGN.md.
 * Zero external scripts or fonts: 100% loopback-safe, offline-ready.
 */

export interface WebConsoleOptions {
  port?: number;
  pid?: number;
  exportAccess?: "ok" | "blocked" | string;
  bridgeToken?: string;
  token?: string;
  humanToken?: string;
  project?: string;
}

export function renderWebConsoleHtml(opts: WebConsoleOptions = {}): string {
  const port = opts.port ?? (Number(process.env.PORT) || 4040);
  const pid = opts.pid ?? process.pid;
  const exportAccess = opts.exportAccess ?? "ok";
  const bridgeToken = opts.token ?? opts.bridgeToken ?? "";
  const humanToken = opts.humanToken ?? "";
  const initialProject = (opts.project ? opts.project.replace(/[^a-zA-Z0-9 ._-]/g, "") : "") || "all";

  return `<!DOCTYPE html>
<html lang="en" class="dark">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1.0">
  <meta name="description" content="Narada — Real-time background supervisor & approval console">
  <title>Narada · Background Supervisor & Approval Console</title>
  <style>
    /* ─── PARCHMENT CINNABAR DESIGN TOKENS (brand.md & DESIGN.md) ─── */
    :root {
      --bg-base: #F7F1EA;
      --bg-elevated: #FFFFFF;
      --bg-subtle: #EBE3D7;
      --fg-base: #1C1814;
      --fg-muted: #6B6258;
      --primary: #9B3A2E;
      --primary-accent: #C24A3A;
      --primary-pressed: #A63D31;
      --primary-fg: #FFFFFF;
      --border: #DFD7CA;
      --border-subtle: rgba(28, 24, 20, 0.08);
      --ring: #9B3A2E;
      --radius-sm: 4px;
      --radius-md: 8px;
      --radius-pill: 999px;

      /* Semantic status tokens (light calibrated inks) */
      --status-live-bg: rgba(63, 122, 100, 0.12);
      --status-live-ink: #2F5C4C;
      --status-live-dot: #3F7A64;

      --status-blocked-bg: rgba(194, 59, 59, 0.12);
      --status-blocked-ink: #8F2E2E;
      --status-blocked-dot: #C23B3B;

      --status-review-bg: rgba(107, 111, 168, 0.12);
      --status-review-ink: #4A4E7A;
      --status-review-dot: #6B6FA8;

      --status-planning-bg: rgba(192, 138, 74, 0.12);
      --status-planning-ink: #7A4E20;
      --status-planning-dot: #C08A4A;

      --gradient-bg: linear-gradient(135deg, #FAF6F0 0%, #F2EAE0 100%);
      --gradient-accent: #C24A3A;
    }

    html.dark {
      --bg-base: #1C1814;
      --bg-elevated: #27221C;
      --bg-subtle: #332B24;
      --fg-base: #F4EDE4;
      --fg-muted: #A89F93;
      --primary: #C24A3A;
      --primary-accent: #C24A3A;
      --primary-pressed: #A63D31;
      --primary-fg: #FFFFFF;
      --border: #3D352D;
      --border-subtle: rgba(244, 237, 228, 0.08);
      --ring: #C24A3A;

      /* Semantic status tokens (dark calibrated inks) */
      --status-live-bg: rgba(63, 122, 100, 0.22);
      --status-live-ink: #5EAA8A;
      --status-live-dot: #3F7A64;

      --status-blocked-bg: rgba(194, 59, 59, 0.22);
      --status-blocked-ink: #D95D5D;
      --status-blocked-dot: #C23B3B;

      --status-review-bg: rgba(107, 111, 168, 0.22);
      --status-review-ink: #9498CC;
      --status-review-dot: #6B6FA8;

      --status-planning-bg: rgba(192, 138, 74, 0.22);
      --status-planning-ink: #D4A056;
      --status-planning-dot: #C08A4A;

      --gradient-bg: linear-gradient(135deg, #1C1814 0%, #231E18 100%);
      --gradient-accent: #C24A3A;
    }

    *, *::before, *::after {
      box-sizing: border-box;
      margin: 0;
      padding: 0;
    }

    body {
      font-family: SF Pro, -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, system-ui, sans-serif;
      font-size: 12px;
      line-height: 1.45;
      background: var(--bg-base);
      color: var(--fg-base);
      min-height: 100vh;
      -webkit-font-smoothing: antialiased;
      transition: background 0.2s ease, color 0.2s ease;
    }

    .mono {
      font-family: SF Mono, ui-monospace, Menlo, Monaco, Consolas, monospace;
      font-variant-numeric: tabular-nums;
    }

    /* ─── APP SHELL CONTAINER ─── */
    .app-shell {
      max-width: 1280px;
      margin: 0 auto;
      padding: 20px 24px 60px;
    }

    /* ─── HEADER ─── */
    header.console-header {
      display: flex;
      align-items: center;
      justify-content: space-between;
      gap: 16px;
      padding-bottom: 16px;
      border-bottom: 1px solid var(--border-subtle);
      margin-bottom: 16px;
      flex-wrap: wrap;
    }

    .brand-block {
      display: flex;
      align-items: center;
      gap: 12px;
    }

    .veena-icon-box {
      width: 32px;
      height: 32px;
      display: flex;
      align-items: center;
      justify-content: center;
      background: var(--bg-elevated);
      border: 1px solid var(--border);
      border-radius: var(--radius-md);
      box-shadow: 0 1px 3px rgba(0,0,0,0.1);
    }

    .brand-title {
      font-size: 16px;
      font-weight: 700;
      letter-spacing: -0.2px;
      display: flex;
      align-items: baseline;
      gap: 8px;
    }

    .brand-title .wordmark {
      color: var(--primary-accent);
      letter-spacing: 0.5px;
    }

    .brand-title .subtitle {
      font-size: 11px;
      font-weight: 500;
      color: var(--fg-muted);
      letter-spacing: 0.2px;
      text-transform: uppercase;
    }

    .header-telemetry {
      display: flex;
      align-items: center;
      gap: 10px;
      font-size: 11px;
      color: var(--fg-muted);
      flex-wrap: wrap;
    }

    .telemetry-chip {
      background: var(--bg-elevated);
      border: 1px solid var(--border);
      padding: 3px 8px;
      border-radius: var(--radius-pill);
      display: inline-flex;
      align-items: center;
      gap: 6px;
    }

    /* Connection status pill */
    .status-pill {
      display: inline-flex;
      align-items: center;
      gap: 6px;
      padding: 4px 10px;
      border-radius: var(--radius-pill);
      font-size: 11px;
      font-weight: 600;
      letter-spacing: 0.2px;
      background: var(--status-live-bg);
      color: var(--status-live-ink);
      border: 1px solid var(--border-subtle);
    }

    .status-pill.reconnecting {
      background: var(--status-planning-bg);
      color: var(--status-planning-ink);
    }

    .status-pill.offline {
      background: var(--status-blocked-bg);
      color: var(--status-blocked-ink);
    }

    .pulse-dot {
      width: 6px;
      height: 6px;
      border-radius: 50%;
      background: currentColor;
      box-shadow: 0 0 0 0 currentColor;
      animation: pulse-ring 2s cubic-bezier(0.4, 0, 0.6, 1) infinite;
    }

    @keyframes pulse-ring {
      0% {
        box-shadow: 0 0 0 0 currentColor;
        opacity: 0.9;
      }
      70% {
        box-shadow: 0 0 0 6px transparent;
        opacity: 0.4;
      }
      100% {
        box-shadow: 0 0 0 0 transparent;
        opacity: 0.9;
      }
    }

    .header-actions {
      display: flex;
      align-items: center;
      gap: 8px;
    }

    .btn-icon {
      width: 28px;
      height: 28px;
      display: inline-flex;
      align-items: center;
      justify-content: center;
      background: var(--bg-elevated);
      border: 1px solid var(--border);
      border-radius: var(--radius-md);
      color: var(--fg-base);
      cursor: pointer;
      transition: background 0.15s, border-color 0.15s, transform 0.1s;
    }

    .btn-icon:hover {
      background: var(--bg-subtle);
      border-color: var(--primary-accent);
    }

    .btn-icon:active {
      transform: scale(0.96);
    }

    /* ─── KOLAM RULE COMPONENT (DESIGN.md) ─── */
    .kolam-rule {
      display: flex;
      align-items: center;
      gap: 8px;
      margin: 12px 0 16px;
    }

    .kolam-dots {
      display: inline-flex;
      align-items: center;
      gap: 6px;
    }

    .kolam-dot {
      width: 3px;
      height: 3px;
      border-radius: 50%;
      background: var(--primary-accent);
      opacity: 0.85;
    }

    .kolam-line {
      flex: 1;
      height: 1px;
      background: var(--border);
      opacity: 0.6;
    }

    /* ─── PROJECT SELECTOR ROW ─── */
    .project-bar {
      display: flex;
      align-items: center;
      justify-content: space-between;
      gap: 12px;
      margin-bottom: 20px;
      background: var(--bg-elevated);
      border: 1px solid var(--border);
      border-radius: var(--radius-md);
      padding: 8px 12px;
      flex-wrap: wrap;
    }

    .project-tabs {
      display: flex;
      align-items: center;
      gap: 6px;
      flex-wrap: wrap;
    }

    .project-tab {
      padding: 4px 10px;
      font-size: 11px;
      font-weight: 500;
      border-radius: var(--radius-pill);
      border: 1px solid transparent;
      background: transparent;
      color: var(--fg-muted);
      cursor: pointer;
      display: inline-flex;
      align-items: center;
      gap: 6px;
      transition: all 0.15s ease;
    }

    .project-tab:hover {
      background: var(--bg-subtle);
      color: var(--fg-base);
    }

    .project-tab.active {
      background: var(--primary-accent);
      color: #FFFFFF;
      font-weight: 600;
      border-color: var(--primary-pressed);
    }

    .project-badge-warn {
      background: #C08A4A;
      color: #1C1814;
      font-size: 9px;
      font-weight: 700;
      padding: 1px 5px;
      border-radius: var(--radius-pill);
      line-height: 1;
    }

    .project-badge-err {
      background: #C23B3B;
      color: #FFFFFF;
      font-size: 9px;
      font-weight: 700;
      padding: 1px 5px;
      border-radius: var(--radius-pill);
      line-height: 1;
    }

    /* ─── DASHBOARD GRID (2 Columns Desktop, 1 Column Mobile) ─── */
    .dashboard-grid {
      display: grid;
      grid-template-columns: 1fr 1fr;
      gap: 20px;
    }

    @media (max-width: 880px) {
      .dashboard-grid {
        grid-template-columns: 1fr;
      }
    }

    /* ─── CARDS ─── */
    .card {
      background: var(--bg-elevated);
      border: 1px solid var(--border);
      border-radius: var(--radius-md);
      padding: 18px;
      display: flex;
      flex-direction: column;
      box-shadow: 0 1px 3px rgba(0,0,0,0.06);
    }

    .card-header {
      display: flex;
      align-items: center;
      justify-content: space-between;
      gap: 12px;
      margin-bottom: 8px;
    }

    .card-title {
      font-size: 13px;
      font-weight: 600;
      letter-spacing: -0.1px;
      display: flex;
      align-items: center;
      gap: 8px;
    }

    .card-title svg {
      color: var(--primary-accent);
    }

    .card-badge {
      font-size: 10px;
      font-weight: 600;
      padding: 2px 8px;
      border-radius: var(--radius-pill);
      background: var(--bg-subtle);
      color: var(--fg-muted);
    }

    /* ─── ACTIVE CLAIMS & LEASES PANEL ─── */
    .claim-item {
      background: var(--bg-subtle);
      border: 1px solid var(--border-subtle);
      border-radius: var(--radius-md);
      padding: 14px;
      margin-bottom: 10px;
      position: relative;
      overflow: hidden;
    }

    .claim-item-top {
      display: flex;
      align-items: flex-start;
      justify-content: space-between;
      gap: 12px;
      margin-bottom: 8px;
    }

    .claim-agent-pill {
      font-size: 11px;
      font-weight: 600;
      padding: 2px 8px;
      border-radius: var(--radius-pill);
      background: var(--status-planning-bg);
      color: var(--status-planning-ink);
      border: 1px solid var(--border-subtle);
      display: inline-flex;
      align-items: center;
      gap: 5px;
    }

    .claim-task-title {
      font-size: 13px;
      font-weight: 600;
      color: var(--fg-base);
      margin-bottom: 4px;
    }

    .claim-task-id {
      font-size: 11px;
      color: var(--fg-muted);
    }

    .countdown-box {
      text-align: right;
    }

    .countdown-val {
      font-size: 18px;
      font-weight: 700;
      color: var(--primary-accent);
      letter-spacing: -0.5px;
    }

    .countdown-lbl {
      font-size: 10px;
      color: var(--fg-muted);
      text-transform: uppercase;
      letter-spacing: 0.3px;
    }

    .lease-progress-track {
      width: 100%;
      height: 6px;
      background: var(--border-subtle);
      border-radius: var(--radius-pill);
      overflow: hidden;
      margin-top: 10px;
    }

    .lease-progress-fill {
      height: 100%;
      background: var(--gradient-accent);
      border-radius: var(--radius-pill);
      transition: width 0.5s ease;
    }

    /* ─── HUMAN-IN-THE-LOOP APPROVALS BANNER / PANEL ─── */
    .approvals-panel.has-pending {
      border-color: var(--primary-accent);
      box-shadow: 0 0 0 1px var(--primary-accent), 0 2px 8px rgba(194, 74, 58, 0.15);
    }

    .approval-card {
      background: var(--bg-subtle);
      border: 1px solid var(--border);
      border-radius: var(--radius-md);
      padding: 14px;
      margin-bottom: 12px;
    }

    .approval-summary {
      font-size: 13px;
      font-weight: 600;
      color: var(--fg-base);
      margin-bottom: 6px;
    }

    .approval-meta {
      font-size: 11px;
      color: var(--fg-muted);
      margin-bottom: 12px;
      display: flex;
      flex-wrap: wrap;
      gap: 12px;
    }

    .approval-meta-tag {
      background: var(--bg-elevated);
      padding: 2px 6px;
      border-radius: var(--radius-sm);
      border: 1px solid var(--border);
    }

    .approval-actions {
      display: flex;
      align-items: center;
      gap: 10px;
      margin-top: 8px;
      flex-wrap: wrap;
    }

    .btn {
      display: inline-flex;
      align-items: center;
      justify-content: center;
      gap: 6px;
      height: 28px;
      padding: 0 12px;
      border-radius: var(--radius-md);
      font-size: 11px;
      font-weight: 600;
      cursor: pointer;
      border: 1px solid transparent;
      transition: all 0.15s ease;
    }

    .btn:active {
      transform: scale(0.97);
    }

    .btn-approve {
      background: var(--primary-accent);
      color: #FFFFFF;
      border-color: var(--primary-pressed);
    }

    .btn-approve:hover {
      background: var(--primary-pressed);
    }

    .btn-deny {
      background: transparent;
      color: var(--status-blocked-ink);
      border-color: var(--status-blocked-dot);
    }

    .btn-deny:hover {
      background: var(--status-blocked-bg);
    }

    .btn-secondary {
      background: var(--bg-subtle);
      color: var(--fg-base);
      border-color: var(--border);
    }

    .btn-secondary:hover {
      background: var(--border);
    }

    .empty-state {
      padding: 30px 16px;
      text-align: center;
      color: var(--fg-muted);
      font-size: 12px;
    }

    .empty-state svg {
      margin-bottom: 8px;
      color: var(--status-live-dot);
      opacity: 0.8;
    }

    /* ─── REAL-TIME EVENT TIMELINE ─── */
    .timeline-container {
      display: flex;
      flex-direction: column;
      gap: 8px;
      max-height: 480px;
      overflow-y: auto;
      padding-right: 4px;
    }

    .timeline-row {
      display: flex;
      align-items: flex-start;
      gap: 12px;
      padding: 10px 12px;
      border-radius: var(--radius-sm);
      background: var(--bg-subtle);
      border: 1px solid var(--border-subtle);
      font-size: 12px;
      transition: background 0.75s ease;
    }

    .timeline-row.flash {
      background: rgba(194, 74, 58, 0.18);
    }

    .event-type-badge {
      font-size: 10px;
      font-weight: 600;
      padding: 2px 7px;
      border-radius: var(--radius-pill);
      text-transform: uppercase;
      letter-spacing: 0.3px;
      white-space: nowrap;
    }

    .type-done, .type-goal_check {
      background: var(--status-live-bg);
      color: var(--status-live-ink);
    }

    .type-blocked, .type-issue {
      background: var(--status-blocked-bg);
      color: var(--status-blocked-ink);
    }

    .type-needs_review, .type-approval_requested, .type-approval_resolved {
      background: var(--status-review-bg);
      color: var(--status-review-ink);
    }

    .type-progress, .type-claimed, .type-cycle_started, .type-handoff {
      background: var(--status-planning-bg);
      color: var(--status-planning-ink);
    }

    .timeline-content {
      flex: 1;
      min-width: 0;
    }

    .timeline-summary {
      color: var(--fg-base);
      word-break: break-word;
      line-height: 1.4;
      margin-bottom: 2px;
    }

    .timeline-meta {
      font-size: 10px;
      color: var(--fg-muted);
      display: flex;
      align-items: center;
      gap: 8px;
    }

    /* ─── SUPERVISOR QUICK ACTIONS ─── */
    .supervisor-config-grid {
      display: grid;
      grid-template-columns: repeat(2, 1fr);
      gap: 10px;
      margin-bottom: 14px;
    }

    .config-tile {
      background: var(--bg-subtle);
      border: 1px solid var(--border-subtle);
      border-radius: var(--radius-sm);
      padding: 8px 10px;
    }

    .config-tile-label {
      font-size: 10px;
      color: var(--fg-muted);
      text-transform: uppercase;
      margin-bottom: 2px;
    }

    .config-tile-value {
      font-size: 12px;
      font-weight: 600;
      color: var(--fg-base);
    }

    /* ─── TOKEN CONFIG MODAL / DRAWER ─── */
    .token-bar {
      margin-bottom: 16px;
      padding: 8px 12px;
      background: var(--bg-elevated);
      border: 1px solid var(--border);
      border-radius: var(--radius-md);
      display: flex;
      align-items: center;
      justify-content: space-between;
      gap: 12px;
      font-size: 11px;
    }

    .token-inputs {
      display: flex;
      gap: 8px;
      flex: 1;
    }

    .token-input {
      background: var(--bg-subtle);
      border: 1px solid var(--border);
      color: var(--fg-base);
      font-size: 11px;
      padding: 4px 8px;
      border-radius: var(--radius-sm);
      flex: 1;
    }

    .token-input:focus {
      outline: none;
      border-color: var(--primary-accent);
      box-shadow: 0 0 0 1px var(--primary-accent);
    }

    /* ─── FOCUS VISIBLE RINGS (DESIGN.md / ACCESSIBILITY) ─── */
    button:focus-visible,
    input:focus-visible,
    .btn:focus-visible,
    .btn-icon:focus-visible,
    .project-tab:focus-visible,
    .token-input:focus-visible {
      outline: 2px solid var(--primary-accent);
      outline-offset: 2px;
    }

    /* ─── REDUCED MOTION COMPLIANCE ─── */
    @media (prefers-reduced-motion: reduce) {
      *,
      *::before,
      *::after {
        animation-duration: 0.01ms !important;
        animation-iteration-count: 1 !important;
        transition-duration: 0.01ms !important;
        scroll-behavior: auto !important;
      }
      .pulse-dot {
        animation: none !important;
      }
      .timeline-row {
        transition: none !important;
      }
      .timeline-row.flash {
        animation: none !important;
        transition: none !important;
      }
    }
  </style>
</head>
<body>
  <div class="app-shell">
    <!-- ─── HEADER ─── -->
    <header class="console-header">
      <div class="brand-block">
        <div class="veena-icon-box" title="Veena Mark: Resonant string crossover with central bindu">
          <!-- Veena Mark SVG (Classical Indian Geometry Chrome) -->
          <svg width="24" height="24" viewBox="0 0 28 28" fill="none" xmlns="http://www.w3.org/2000/svg">
            <path d="M 4 7 C 10 7, 10 21, 24 21" stroke="currentColor" stroke-width="2" stroke-linecap="round" style="color: var(--primary-accent);"/>
            <path d="M 4 21 C 10 21, 10 7, 24 7" stroke="currentColor" stroke-width="2" stroke-linecap="round" style="color: var(--primary-accent);"/>
            <circle cx="14" cy="14" r="3" fill="var(--primary-accent)"/>
          </svg>
        </div>
        <div>
          <div class="brand-title">
            <span class="wordmark">NARADA</span>
            <span class="subtitle">Real-time background supervisor & approval console</span>
          </div>
        </div>
      </div>

      <div class="header-telemetry">
        <div id="statusPill" class="status-pill" role="status" aria-live="polite">
          <span class="pulse-dot"></span>
          <span id="statusLabel">Connecting SSE...</span>
        </div>
        <div class="telemetry-chip mono">PID: <span id="bridgePid">${pid}</span></div>
        <div class="telemetry-chip mono">127.0.0.1:<span id="bridgePort">${port}</span></div>
        <div class="telemetry-chip">Vault: <span id="exportStatus" class="mono">${exportAccess}</span></div>
      </div>

      <div class="header-actions">
        <button id="themeToggleBtn" class="btn-icon" title="Toggle Light / Dark mode (Parchment Cinnabar)" aria-label="Toggle theme" aria-pressed="true">
          <svg id="themeIcon" width="14" height="14" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">
            <circle cx="12" cy="12" r="5"></circle>
            <line x1="12" y1="1" x2="12" y2="3"></line>
            <line x1="12" y1="21" x2="12" y2="23"></line>
            <line x1="4.22" y1="4.22" x2="5.64" y2="5.64"></line>
            <line x1="18.36" y1="18.36" x2="19.78" y2="19.78"></line>
            <line x1="1" y1="12" x2="3" y2="12"></line>
            <line x1="21" y1="12" x2="23" y2="12"></line>
            <line x1="4.22" y1="19.78" x2="5.64" y2="18.36"></line>
            <line x1="18.36" y1="5.64" x2="19.78" y2="4.22"></line>
          </svg>
        </button>
      </div>
    </header>

    <!-- ─── TOKEN CONFIGURATION STRIP ─── -->
    <div id="tokenBar" class="token-bar">
      <span style="font-weight: 600; color: var(--fg-muted);">Loopback Auth</span>
      <div class="token-inputs">
        <input type="password" id="inputBridgeToken" class="token-input mono" placeholder="Bridge Token (Bearer)" value="${bridgeToken}">
        <input type="password" id="inputHumanToken" class="token-input mono" placeholder="Human Approval Token" value="${humanToken}">
      </div>
      <button id="btnSaveTokens" class="btn btn-secondary" style="height: 24px; padding: 0 8px;">Save</button>
    </div>

    <!-- ─── PROJECT SELECTOR ROW ─── -->
    <div class="project-bar">
      <div style="font-size: 11px; font-weight: 600; color: var(--fg-muted); text-transform: uppercase;">Active Project</div>
      <div id="projectTabs" class="project-tabs" role="tablist" aria-label="Projects">
        <button class="project-tab active" data-project="all" role="tab" aria-selected="true">All Projects</button>
      </div>
      <div id="projectCount" class="mono" style="font-size: 11px; color: var(--fg-muted);">0 projects</div>
    </div>

    <!-- ─── DASHBOARD GRID ─── -->
    <main class="dashboard-grid">
      <!-- COLUMN 1: Active Claims + Human Approvals -->
      <section style="display: flex; flex-direction: column; gap: 20px;">
        <!-- Active Claims Panel -->
        <div class="card">
          <div class="card-header">
            <h2 class="card-title">
              <svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">
                <circle cx="12" cy="12" r="10"></circle>
                <polyline points="12 6 12 12 16 14"></polyline>
              </svg>
              Active Agent Claims &amp; Leases
            </h2>
            <span id="activeClaimsCount" class="card-badge mono">0 active</span>
          </div>

          <div class="kolam-rule">
            <div class="kolam-dots"><span class="kolam-dot"></span><span class="kolam-dot"></span><span class="kolam-dot"></span></div>
            <div class="kolam-line"></div>
          </div>

          <div id="claimsList">
            <div class="empty-state">
              <svg width="24" height="24" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">
                <circle cx="12" cy="12" r="10"></circle>
                <path d="m9 12 2 2 4-4"></path>
              </svg>
              <div>No active agent claims on the local bus.</div>
            </div>
          </div>
        </div>

        <!-- Human-in-the-Loop Approvals Panel -->
        <div id="approvalsCard" class="card approvals-panel">
          <div class="card-header">
            <h2 class="card-title">
              <svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">
                <path d="M12 22s8-4 8-10V5l-8-3-8 3v7c0 6 8 10 8 10z"></path>
              </svg>
              Human-in-the-Loop Approval Gates
            </h2>
            <span id="pendingApprovalsBadge" class="card-badge mono">0 pending</span>
          </div>

          <div class="kolam-rule">
            <div class="kolam-dots"><span class="kolam-dot"></span><span class="kolam-dot"></span><span class="kolam-dot"></span></div>
            <div class="kolam-line"></div>
          </div>

          <div id="approvalsList">
            <div class="empty-state">
              <svg width="24" height="24" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">
                <polyline points="20 6 9 17 4 12"></polyline>
              </svg>
              <div>All human gates clear · Zero pending approvals.</div>
            </div>
          </div>
        </div>

        <!-- Supervisor Quick Actions Card -->
        <div class="card">
          <div class="card-header">
            <h2 class="card-title">
              <svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">
                <polygon points="5 3 19 12 5 21 5 3"></polygon>
              </svg>
              Supervisor &amp; Goal Orchestration
            </h2>
            <span id="supervisorProjectName" class="card-badge mono">--</span>
          </div>

          <div class="kolam-rule">
            <div class="kolam-dots"><span class="kolam-dot"></span><span class="kolam-dot"></span><span class="kolam-dot"></span></div>
            <div class="kolam-line"></div>
          </div>

          <div class="supervisor-config-grid">
            <div class="config-tile">
              <div class="config-tile-label">Executor</div>
              <div id="supExecutor" class="config-tile-value mono">auto</div>
            </div>
            <div class="config-tile">
              <div class="config-tile-label">Claim TTL</div>
              <div id="supTtl" class="config-tile-value mono">900s</div>
            </div>
            <div class="config-tile">
              <div class="config-tile-label">Max Cycles</div>
              <div id="supCycles" class="config-tile-value mono">10</div>
            </div>
            <div class="config-tile">
              <div class="config-tile-label">Autostart</div>
              <div id="supAutostart" class="config-tile-value mono">Disabled</div>
            </div>
          </div>

          <div style="display: flex; gap: 8px; flex-wrap: wrap;">
            <button id="btnRunGoal" class="btn btn-secondary">
              <svg width="12" height="12" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2">
                <polygon points="5 3 19 12 5 21 5 3"></polygon>
              </svg>
              Run Goal Check Now
            </button>
            <button id="btnToggleAutostart" class="btn btn-secondary">
              Toggle Autostart
            </button>
          </div>
          <div id="goalCheckResult" class="mono" style="font-size: 11px; margin-top: 8px; color: var(--fg-muted);"></div>
        </div>
      </section>

      <!-- COLUMN 2: Real-Time Event Timeline -->
      <section>
        <div class="card" style="height: 100%;">
          <div class="card-header">
            <h2 class="card-title">
              <svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">
                <line x1="8" y1="6" x2="21" y2="6"></line>
                <line x1="8" y1="12" x2="21" y2="12"></line>
                <line x1="8" y1="18" x2="21" y2="18"></line>
                <line x1="3" y1="6" x2="3.01" y2="6"></line>
                <line x1="3" y1="12" x2="3.01" y2="12"></line>
                <line x1="3" y1="18" x2="3.01" y2="18"></line>
              </svg>
              Real-Time Store Event Stream
            </h2>
            <div style="display: flex; align-items: center; gap: 8px;">
              <span id="eventsCount" class="card-badge mono">0 events</span>
              <button id="btnClearTimeline" class="btn btn-secondary" style="height: 20px; padding: 0 6px; font-size: 10px;">Clear</button>
            </div>
          </div>

          <div class="kolam-rule">
            <div class="kolam-dots"><span class="kolam-dot"></span><span class="kolam-dot"></span><span class="kolam-dot"></span></div>
            <div class="kolam-line"></div>
          </div>

          <div id="timeline" class="timeline-container" aria-live="polite" aria-relevant="additions">
            <div class="empty-state">
              <div>Waiting for incoming events...</div>
            </div>
          </div>
        </div>
      </section>
    </main>
  </div>

  <script>
    (function() {
      // ─── STATE MANAGEMENT ───
      const state = {
        activeProject: "${initialProject}",
        projects: [],
        attention: [],
        tasks: [],
        approvals: [],
        events: [],
        bridgeToken: "${bridgeToken}" || localStorage.getItem("narada_bridge_token") || "",
        humanToken: "${humanToken}" || localStorage.getItem("narada_human_token") || "",
        connected: false,
        eventSource: null,
        supervisorConfig: null
      };

      // ─── THEME CONTROLLER ───
      const themeToggleBtn = document.getElementById("themeToggleBtn");
      function applyTheme(isDark) {
        if (isDark) {
          document.documentElement.classList.add("dark");
          localStorage.setItem("narada_theme", "dark");
          themeToggleBtn.setAttribute("aria-pressed", "true");
        } else {
          document.documentElement.classList.remove("dark");
          localStorage.setItem("narada_theme", "light");
          themeToggleBtn.setAttribute("aria-pressed", "false");
        }
      }

      const savedTheme = localStorage.getItem("narada_theme");
      if (savedTheme === "light") {
        applyTheme(false);
      } else {
        applyTheme(true);
      }

      themeToggleBtn.addEventListener("click", function() {
        const isDark = document.documentElement.classList.contains("dark");
        applyTheme(!isDark);
      });

      // ─── KEYBOARD NAVIGATION (ESCAPE TO RESET FILTER) ───
      document.addEventListener("keydown", function(e) {
        if (e.key === "Escape") {
          if (state.activeProject !== "all") {
            selectProject("all");
          }
        }
      });

      // ─── TOKEN PERSISTENCE ───
      const inputBridgeToken = document.getElementById("inputBridgeToken");
      const inputHumanToken = document.getElementById("inputHumanToken");
      const btnSaveTokens = document.getElementById("btnSaveTokens");

      if (state.bridgeToken) inputBridgeToken.value = state.bridgeToken;
      if (state.humanToken) inputHumanToken.value = state.humanToken;

      btnSaveTokens.addEventListener("click", function() {
        state.bridgeToken = inputBridgeToken.value.trim();
        state.humanToken = inputHumanToken.value.trim();
        localStorage.setItem("narada_bridge_token", state.bridgeToken);
        localStorage.setItem("narada_human_token", state.humanToken);
        btnSaveTokens.textContent = "Saved ✓";
        setTimeout(() => { btnSaveTokens.textContent = "Save"; }, 1500);
        restartSSE();
        fetchInitialData();
      });

      function apiHeaders(isHuman) {
        const h = { "Content-Type": "application/json" };
        if (state.bridgeToken) h["Authorization"] = "Bearer " + state.bridgeToken;
        if (isHuman && state.humanToken) h["x-narada-human-token"] = state.humanToken;
        return h;
      }

      // ─── API FETCH HELPERS ───
      async function apiGet(path) {
        try {
          const res = await fetch(path, { headers: apiHeaders(false) });
          if (!res.ok) throw new Error("HTTP " + res.status);
          return await res.json();
        } catch (err) {
          console.warn("apiGet failed for " + path, err);
          return null;
        }
      }

      async function apiPost(path, body, isHuman) {
        const res = await fetch(path, {
          method: "POST",
          headers: apiHeaders(isHuman),
          body: JSON.stringify(body)
        });
        const data = await res.json().catch(() => ({}));
        if (!res.ok) throw new Error(data.error || "HTTP " + res.status);
        return data;
      }

      // ─── PROJECT SELECTOR ───
      async function loadProjects() {
        const data = await apiGet("/api/projects");
        const attData = await apiGet("/api/attention");
        state.projects = data?.projects || [];
        state.attention = attData?.attention || [];
        renderProjectTabs();
      }

      function renderProjectTabs() {
        const container = document.getElementById("projectTabs");
        const countEl = document.getElementById("projectCount");
        countEl.textContent = state.projects.length + " projects";

        container.innerHTML = "";
        const allBtn = document.createElement("button");
        allBtn.className = "project-tab" + (state.activeProject === "all" ? " active" : "");
        allBtn.textContent = "All Projects";
        allBtn.setAttribute("role", "tab");
        allBtn.setAttribute("aria-selected", state.activeProject === "all" ? "true" : "false");
        allBtn.addEventListener("click", () => selectProject("all"));
        container.appendChild(allBtn);

        state.projects.forEach(p => {
          const btn = document.createElement("button");
          btn.className = "project-tab" + (state.activeProject === p.name ? " active" : "");
          btn.textContent = p.name;
          btn.setAttribute("role", "tab");
          btn.setAttribute("aria-selected", state.activeProject === p.name ? "true" : "false");

          const att = state.attention.find(a => a.project.toLowerCase() === p.name.toLowerCase());
          if (att && att.reasons?.length) {
            const hasError = att.reasons.some(r => r.includes("error"));
            const badge = document.createElement("span");
            badge.className = hasError ? "project-badge-err" : "project-badge-warn";
            badge.textContent = att.reasons.length;
            btn.appendChild(badge);
          }

          btn.addEventListener("click", () => selectProject(p.name));
          container.appendChild(btn);
        });
      }

      function selectProject(name) {
        state.activeProject = name;
        renderProjectTabs();
        loadTasks();
        loadApprovals();
        loadSupervisorConfig();
      }

      // ─── ACTIVE CLAIMS & COUNTDOWN ───
      async function loadTasks() {
        if (state.activeProject === "all") {
          let allClaimed = [];
          for (const p of state.projects) {
            const tData = await apiGet("/api/tasks?project=" + encodeURIComponent(p.name));
            if (tData?.tasks) {
              allClaimed.push(...tData.tasks.filter(t => t.claimOwner && t.claimUntil));
            }
          }
          state.tasks = allClaimed;
        } else {
          const tData = await apiGet("/api/tasks?project=" + encodeURIComponent(state.activeProject));
          state.tasks = (tData?.tasks || []).filter(t => t.claimOwner && t.claimUntil);
        }
        renderClaims();
      }

      function renderClaims() {
        const container = document.getElementById("claimsList");
        const countBadge = document.getElementById("activeClaimsCount");
        const now = Date.now();
        const active = state.tasks.filter(t => new Date(t.claimUntil).getTime() > now);
        countBadge.textContent = active.length + " active";

        if (!active.length) {
          container.innerHTML = \`
            <div class="empty-state">
              <svg width="24" height="24" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">
                <circle cx="12" cy="12" r="10"></circle>
                <path d="m9 12 2 2 4-4"></path>
              </svg>
              <div>No active agent claims · Local bus idle</div>
            </div>\`;
          return;
        }

        container.innerHTML = "";
        active.forEach(t => {
          const untilMs = new Date(t.claimUntil).getTime();
          const remainingSec = Math.max(0, Math.floor((untilMs - now) / 1000));
          const totalTtl = 900; // default 15m
          const pct = Math.min(100, Math.max(0, (remainingSec / totalTtl) * 100));

          const item = document.createElement("div");
          item.className = "claim-item";
          item.innerHTML = \`
            <div class="claim-item-top">
              <div>
                <span class="claim-agent-pill">
                  <span class="pulse-dot"></span>
                  \${escapeHtml(t.claimOwner || "Agent")}
                </span>
                <span class="mono" style="font-size: 11px; margin-left: 6px; color: var(--fg-muted);">\${escapeHtml(t.project)}</span>
                <div class="claim-task-title">\${escapeHtml(t.title)}</div>
                <div class="claim-task-id mono">\${escapeHtml(t.id)}</div>
              </div>
              <div class="countdown-box">
                <div class="countdown-val mono" data-until="\${untilMs}">\${formatTime(remainingSec)}</div>
                <div class="countdown-lbl">remaining</div>
              </div>
            </div>
            <div class="lease-progress-track">
              <div class="lease-progress-fill" style="width: \${pct}%"></div>
            </div>
          \`;
          container.appendChild(item);
        });
      }

      function formatTime(totalSec) {
        const m = Math.floor(totalSec / 60);
        const s = totalSec % 60;
        return String(m).padStart(2, "0") + ":" + String(s).padStart(2, "0");
      }

      // Live 1-second countdown interval
      setInterval(() => {
        const now = Date.now();
        document.querySelectorAll(".countdown-val").forEach(el => {
          const until = Number(el.getAttribute("data-until"));
          if (!until) return;
          const remaining = Math.max(0, Math.floor((until - now) / 1000));
          el.textContent = formatTime(remaining);
          if (remaining < 60) {
            el.style.color = "var(--status-planning-dot)";
          }
        });
      }, 1000);

      // ─── HUMAN-IN-THE-LOOP APPROVALS ───
      async function loadApprovals() {
        const url = state.activeProject === "all" ? "/api/approvals?status=pending" : "/api/approvals?status=pending&project=" + encodeURIComponent(state.activeProject);
        const data = await apiGet(url);
        state.approvals = data?.approvals || [];
        renderApprovals();
      }

      function renderApprovals() {
        const container = document.getElementById("approvalsList");
        const badge = document.getElementById("pendingApprovalsBadge");
        const card = document.getElementById("approvalsCard");

        badge.textContent = state.approvals.length + " pending";
        if (state.approvals.length > 0) {
          card.classList.add("has-pending");
        } else {
          card.classList.remove("has-pending");
        }

        if (!state.approvals.length) {
          container.innerHTML = \`
            <div class="empty-state">
              <svg width="24" height="24" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">
                <polyline points="20 6 9 17 4 12"></polyline>
              </svg>
              <div>All human gates clear · Zero pending approvals.</div>
            </div>\`;
          return;
        }

        container.innerHTML = "";
        state.approvals.forEach(app => {
          const el = document.createElement("div");
          el.className = "approval-card";
          el.innerHTML = \`
            <div style="display: flex; justify-content: space-between; align-items: flex-start; margin-bottom: 4px;">
              <span class="mono" style="font-size: 10px; color: var(--primary-accent); font-weight: 600;">\${escapeHtml(app.project)} · \${escapeHtml(app.agent)}</span>
              <span class="mono" style="font-size: 10px; color: var(--fg-muted);">\${escapeHtml(app.approvalId)}</span>
            </div>
            <div class="approval-summary">\${escapeHtml(app.actionSummary || "Approval requested")}</div>
            <div class="approval-meta">
              <span class="approval-meta-tag mono">Scope: \${escapeHtml(app.scope || "once")}</span>
              <span class="approval-meta-tag mono">Expires: \${new Date(app.expiresAt).toLocaleTimeString()}</span>
            </div>
            <div class="approval-actions">
              <button class="btn btn-approve" data-id="\${app.approvalId}" data-action="approved" aria-label="Approve \${escapeHtml(app.actionSummary || 'action')} for \${escapeHtml(app.project)}">
                ✓ Approve Action
              </button>
              <button class="btn btn-deny" data-id="\${app.approvalId}" data-action="denied" aria-label="Deny \${escapeHtml(app.actionSummary || 'action')} for \${escapeHtml(app.project)}">
                ✕ Deny
              </button>
            </div>
          \`;

          el.querySelector(".btn-approve").addEventListener("click", () => resolveApproval(app.approvalId, "approved"));
          el.querySelector(".btn-deny").addEventListener("click", () => resolveApproval(app.approvalId, "denied"));
          container.appendChild(el);
        });
      }

      async function resolveApproval(approvalId, decision) {
        try {
          await apiPost("/api/approvals/resolve", {
            approvalId,
            decision,
            resolvedBy: "web-console-human"
          }, true);
          loadApprovals();
        } catch (err) {
          alert("Approval resolution failed: " + err.message + "\\nCheck that Human Approval Token is configured.");
        }
      }

      // ─── SUPERVISOR ACTIONS ───
      async function loadSupervisorConfig() {
        if (state.activeProject === "all") {
          document.getElementById("supervisorProjectName").textContent = "Select a project";
          return;
        }
        document.getElementById("supervisorProjectName").textContent = state.activeProject;
        const cfg = await apiGet("/api/project/config?project=" + encodeURIComponent(state.activeProject));
        if (cfg?.supervisor) {
          state.supervisorConfig = cfg.supervisor;
          document.getElementById("supExecutor").textContent = cfg.supervisor.executor || "auto";
          document.getElementById("supTtl").textContent = (cfg.supervisor.claim_ttl_s || 900) + "s";
          document.getElementById("supCycles").textContent = cfg.supervisor.max_cycles || 10;
          document.getElementById("supAutostart").textContent = cfg.supervisor.autostart ? "Active" : "Disabled";
        }
      }

      document.getElementById("btnRunGoal").addEventListener("click", async () => {
        if (state.activeProject === "all") {
          alert("Please select a specific project first");
          return;
        }
        const resEl = document.getElementById("goalCheckResult");
        resEl.textContent = "Running goal check...";
        try {
          const res = await apiPost("/api/goal", { project: state.activeProject, runNow: true });
          if (res?.checkResult) {
            resEl.textContent = res.checkResult.passed ? "✓ Goal check passed" : "✕ Goal check failed (exit " + res.checkResult.exitCode + ")";
            resEl.style.color = res.checkResult.passed ? "var(--status-live-dot)" : "var(--status-blocked-dot)";
          } else {
            resEl.textContent = "Goal check triggered";
          }
        } catch (err) {
          resEl.textContent = "Error: " + err.message;
        }
      });

      document.getElementById("btnToggleAutostart").addEventListener("click", async () => {
        if (state.activeProject === "all") {
          alert("Please select a specific project first");
          return;
        }
        const current = state.supervisorConfig?.autostart || false;
        try {
          const updated = await apiPost("/api/project/supervisor", {
            project: state.activeProject,
            autostart: !current
          });
          if (updated?.supervisor) {
            state.supervisorConfig = updated.supervisor;
            document.getElementById("supAutostart").textContent = updated.supervisor.autostart ? "Active" : "Disabled";
          }
        } catch (err) {
          alert("Failed to toggle autostart: " + err.message);
        }
      });

      // ─── EVENT TIMELINE & SSE ───
      async function loadInitialEvents() {
        const url = state.activeProject === "all" ? "/api/store-events?limit=40" : "/api/store-events?limit=40&project=" + encodeURIComponent(state.activeProject);
        const data = await apiGet(url);
        state.events = data?.events || [];
        renderTimeline();
      }

      function renderTimeline() {
        const container = document.getElementById("timeline");
        const countBadge = document.getElementById("eventsCount");
        countBadge.textContent = state.events.length + " events";

        if (!state.events.length) {
          container.innerHTML = \`<div class="empty-state">Waiting for events...</div>\`;
          return;
        }

        container.innerHTML = "";
        // Render newest at top
        const sorted = [...state.events].reverse();
        sorted.forEach(ev => {
          container.appendChild(createEventRow(ev));
        });
      }

      function createEventRow(ev, isNew) {
        const row = document.createElement("div");
        row.className = "timeline-row" + (isNew ? " flash" : "");
        const typeClass = "type-" + (ev.type || "").replace(".", "_");

        row.innerHTML = \`
          <span class="event-type-badge \${typeClass}">\${escapeHtml(ev.type || "event")}</span>
          <div class="timeline-content">
            <div class="timeline-summary">\${escapeHtml(ev.summary || "Store event logged")}</div>
            <div class="timeline-meta mono">
              <span>\${escapeHtml(ev.actor || "actor")}</span>
              <span>•</span>
              <span>\${escapeHtml(ev.project || "")}</span>
              <span>•</span>
              <span>\${formatRelativeTime(ev.ts)}</span>
            </div>
          </div>
        \`;

        if (isNew) {
          setTimeout(() => row.classList.remove("flash"), 750);
        }
        return row;
      }

      document.getElementById("btnClearTimeline").addEventListener("click", () => {
        state.events = [];
        renderTimeline();
      });

      // ─── SSE CONNECTION WITH RECONNECT & STATUS PILL ───
      function startSSE() {
        const statusPill = document.getElementById("statusPill");
        const statusLabel = document.getElementById("statusLabel");

        statusPill.className = "status-pill reconnecting";
        statusLabel.textContent = "Connecting SSE...";

        const sseUrl = "/api/events" + (state.bridgeToken ? "?token=" + encodeURIComponent(state.bridgeToken) : "");
        if (state.eventSource) {
          state.eventSource.close();
        }

        try {
          const es = new EventSource(sseUrl);
          state.eventSource = es;

          es.onopen = function() {
            state.connected = true;
            statusPill.className = "status-pill";
            statusLabel.textContent = "Live SSE";
          };

          es.onerror = function() {
            state.connected = false;
            statusPill.className = "status-pill offline";
            statusLabel.textContent = "Offline (Reconnecting)";
          };

          es.addEventListener("store_event", function(e) {
            try {
              const data = JSON.parse(e.data);
              state.events.push(data);
              const container = document.getElementById("timeline");
              if (container.querySelector(".empty-state")) container.innerHTML = "";
              container.insertBefore(createEventRow(data, true), container.firstChild);
              document.getElementById("eventsCount").textContent = state.events.length + " events";

              // Refresh tasks / approvals if relevant
              if (["claimed", "unclaimed", "done"].includes(data.type)) loadTasks();
              if (data.type.startsWith("approval.")) loadApprovals();
            } catch (err) {
              console.warn("SSE parse error", err);
            }
          });

          es.addEventListener("attention", function(e) {
            try {
              const data = JSON.parse(e.data);
              state.attention = data.attention || [];
              renderProjectTabs();
            } catch {}
          });

          es.addEventListener("projects_changed", function() {
            try {
              loadProjects();
            } catch {}
          });

          es.addEventListener("heartbeat", function() {
            statusPill.className = "status-pill";
            statusLabel.textContent = "Live SSE";
          });
        } catch (err) {
          console.error("Failed to construct EventSource", err);
        }
      }

      function restartSSE() {
        if (state.eventSource) {
          state.eventSource.close();
        }
        startSSE();
      }

      // ─── UTILS ───
      function escapeHtml(str) {
        if (!str) return "";
        return String(str)
          .replace(/&/g, "&amp;")
          .replace(/</g, "&lt;")
          .replace(/>/g, "&gt;")
          .replace(/"/g, "&quot;")
          .replace(/'/g, "&#039;");
      }

      function formatRelativeTime(iso) {
        if (!iso) return "";
        const diff = Math.max(0, Math.floor((Date.now() - new Date(iso).getTime()) / 1000));
        if (diff < 5) return "just now";
        if (diff < 60) return diff + "s ago";
        if (diff < 3600) return Math.floor(diff / 60) + "m ago";
        return Math.floor(diff / 3600) + "h ago";
      }

      // ─── INITIALIZATION ───
      async function fetchInitialData() {
        await loadProjects();
        await loadTasks();
        await loadApprovals();
        await loadInitialEvents();
      }

      fetchInitialData();
      startSSE();

      // Poll periodically to catch any missed states
      setInterval(() => {
        loadTasks();
        loadApprovals();
      }, 5000);
    })();
  </script>
</body>
</html>`;
}