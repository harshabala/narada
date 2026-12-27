import AppKit
import Foundation
import SwiftUI

// MARK: - ProjectUsageView (Stitch v2: ProjectUsage.html)
// North Star tokens before first edit, 7-day cache ratio & daily agent activity,
// 4 weekly waste flags, and dual-mode Execution Trace Waterfall (PipelineTabView).

struct ProjectUsageView: View {
    @ObservedObject var hubStore: HubStore
    @ObservedObject var projectStore: ProjectStore
    var scrollable: Bool = true

    @State private var mode: UsageViewMode = .summary
    @State private var tracePreviewMode: TracePreviewMode = .flatAudit
    @State private var ownerView: OwnerViewDTO?
    @State private var cacheSummary: CacheSummaryDTO?
    @State private var otelStatus: OtelStatusDTO?
    @State private var otelCalls: [ModelCallDTO] = []
    @State private var copiedOtelSnippet: Bool = false
    @State private var ownerLoadFailed: Bool = false
    @State private var isLoadingOwner: Bool = false
    @State private var refreshTick: Int = 0

    private enum UsageViewMode: String, CaseIterable, Identifiable {
        case summary = "Summary & Waste"
        case trace = "Trace Waterfall"
        var id: String { rawValue }
    }

    private enum TracePreviewMode: String, CaseIterable, Identifiable {
        case flatAudit = "Audit + Events (Live)"
        case otel = "OTel 127.0.0.1:4318"
        var id: String { rawValue }
    }

    private var activeProject: String {
        hubStore.selectedProject ?? projectStore.projects.first?.name ?? ""
    }

    private var projectEvents: [StoreEvent] {
        hubStore.events.filter { $0.project == activeProject }
    }

    private var projectAudit: [AuditEntryDTO] {
        hubStore.auditEntries.filter { $0.project == nil || $0.project == activeProject }
    }

    private var weeklyActivity: UsageWeeklySummary {
        UsageWeeklySummary.build(events: projectEvents, audit: projectAudit, now: Date())
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            pinnedHeader
            NaradaHairline(subtle: false)

            switch mode {
            case .summary:
                if scrollable {
                    ScrollView {
                        summaryContent
                    }
                } else {
                    summaryContent
                }
            case .trace:
                PipelineTabView(hubStore: hubStore, projectStore: projectStore)
            }
        }
        .background(NaradaTheme.canvas)
        .task(id: "\(activeProject)#\(refreshTick)") {
            guard !activeProject.isEmpty else {
                ownerView = nil
                ownerLoadFailed = true
                return
            }
            await loadOwnerView(project: activeProject)
        }
    }

    // MARK: - Pinned Header & Mode Switcher

    private var pinnedHeader: some View {
        HStack(spacing: 12) {
            HStack(spacing: 8) {
                NaradaIcon(.waveform, size: NaradaIconSize.compact)
                    .foregroundStyle(NaradaTheme.accent)
                Text("Usage")
                    .font(NaradaType.sectionLarge)
                    .foregroundStyle(NaradaTheme.ink)
                Text("·")
                    .font(NaradaType.meta)
                    .foregroundStyle(NaradaTheme.muted)
                Text("First-edit efficiency, waste flags & execution trace")
                    .font(NaradaType.meta)
                    .foregroundStyle(NaradaTheme.body)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            HStack(spacing: 8) {
                HStack(spacing: 2) {
                    ForEach(UsageViewMode.allCases) { item in
                        let selected = mode == item
                        Button {
                            NaradaSound.shared.play(.toggle)
                            withAnimation(Motion.animation(.state)) {
                                mode = item
                            }
                        } label: {
                            Text(item.rawValue)
                                .font(NaradaType.meta)
                                .fontWeight(selected ? .medium : .regular)
                                .foregroundStyle(selected ? NaradaTheme.ink : NaradaTheme.muted)
                                .padding(.horizontal, 10)
                                .frame(height: 24)
                                .background(
                                    RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome - 1, style: .continuous)
                                        .fill(selected ? NaradaTheme.canvasSoft : Color.clear)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome - 1, style: .continuous)
                                        .strokeBorder(selected ? NaradaTheme.accentBorder : Color.clear, lineWidth: 1)
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(2)
                .background(
                    RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                        .fill(NaradaTheme.chrome)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                        .strokeBorder(NaradaTheme.adaptiveHairline, lineWidth: 1)
                )

                Button {
                    NaradaSound.shared.play(.select)
                    refreshTick += 1
                } label: {
                    NaradaIcon(.arrowClockwise, size: NaradaIconSize.small)
                        .foregroundStyle(isLoadingOwner ? NaradaTheme.accent : NaradaTheme.muted)
                        .frame(width: 26, height: 26)
                        .background(
                            RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                                .fill(NaradaTheme.canvasSoft)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                                .strokeBorder(NaradaTheme.adaptiveHairline, lineWidth: 1)
                        )
                }
                .buttonStyle(TactileButtonStyle(scale: 0.96))
                .help("Refresh usage metrics")
                .accessibilityLabel("Refresh usage metrics")
            }
            .fixedSize()
        }
        .padding(.horizontal, NaradaLayout.contentHorizontalPadding)
        .padding(.vertical, 10)
        .frame(maxWidth: NaradaLayout.contentMaxWidth, alignment: .leading)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(NaradaTheme.canvas)
    }

    // MARK: - Summary & Waste Content

    private var summaryContent: some View {
        VStack(alignment: .leading, spacing: 20) {
            northStarHeroRow
            cacheAndDailyActivitySection
            weeklyWasteFlagsSection
            dualModeTracePreviewSection
        }
        .padding(.horizontal, NaradaLayout.contentHorizontalPadding)
        .padding(.vertical, 24)
        .frame(maxWidth: NaradaLayout.contentMaxWidth, alignment: .leading)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - Section 1: North Star Hero

    private var northStarHeroRow: some View {
        let measuredRows = ownerView?.tokens.rows.filter { $0.fresh != nil || $0.total != nil } ?? []
        let medianFresh: Int? = {
            let values = measuredRows.compactMap(\.fresh).sorted()
            guard !values.isEmpty else { return nil }
            let mid = values.count / 2
            return values.count % 2 == 0 ? (values[mid - 1] + values[mid]) / 2 : values[mid]
        }()
        let totalMeasuredSessions = measuredRows.reduce(0) { $0 + $1.sessions }
        let anyInexact = measuredRows.contains(where: { !$0.exact })

        return HStack(alignment: .top, spacing: 16) {
            // Left: Median tokens before first edit (with brief vs without brief)
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("North Star · Median Tokens Before First Edit")
                        .font(NaradaType.meta)
                        .fontWeight(.medium)
                        .foregroundStyle(NaradaTheme.muted)
                    NaradaInfoTip(text: "Tracks how many fresh tokens an agent reads before its first file edit. Numbers come strictly from /api/owner-view when measured; absent baselines never display as 0.")
                    Spacer(minLength: 0)
                    Text(anyInexact ? "per turn bound" : "per call")
                        .font(NaradaType.mono)
                        .foregroundStyle(NaradaTheme.muted)
                }

                HStack(spacing: 12) {
                    // WITH shared brief
                    VStack(alignment: .leading, spacing: 5) {
                        Text("WITH shared brief")
                            .font(NaradaType.meta)
                            .fontWeight(.medium)
                            .foregroundStyle(NaradaTheme.accent)
                        if let median = medianFresh, ownerView?.tokens.ready == true {
                            Text(OwnerOverviewText.number(median))
                                .font(NaradaType.readout(22))
                                .foregroundStyle(NaradaTheme.ink)
                            Text("n=\(totalMeasuredSessions) sessions\(anyInexact ? " · upper bound" : "")")
                                .font(NaradaType.meta)
                                .monospacedDigit()
                                .foregroundStyle(NaradaTheme.body)
                        } else if isLoadingOwner {
                            Text("Loading…")
                                .font(NaradaType.bodyEmphasis)
                                .foregroundStyle(NaradaTheme.muted)
                                .padding(.vertical, 4)
                            Text("Fetching /api/owner-view")
                                .font(NaradaType.meta)
                                .foregroundStyle(NaradaTheme.muted)
                        } else {
                            Text("No baseline recorded yet")
                                .font(NaradaType.bodyEmphasis)
                                .foregroundStyle(NaradaTheme.ink)
                                .fixedSize(horizontal: false, vertical: true)
                            Text(ownerLoadFailed ? "Bridge offline · start Narada daemon" : "Awaiting measured edit sessions")
                                .font(NaradaType.meta)
                                .foregroundStyle(NaradaTheme.muted)
                        }
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, minHeight: 86, alignment: .leading)
                    .background(
                        RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                            .fill(NaradaTheme.accentSubtle)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                            .strokeBorder(NaradaTheme.accentBorder, lineWidth: 1)
                    )

                    // WITHOUT brief
                    VStack(alignment: .leading, spacing: 5) {
                        Text("WITHOUT brief")
                            .font(NaradaType.meta)
                            .fontWeight(.medium)
                            .foregroundStyle(NaradaTheme.muted)
                        Text("No baseline recorded yet")
                            .font(NaradaType.bodyEmphasis)
                            .foregroundStyle(NaradaTheme.ink)
                            .fixedSize(horizontal: false, vertical: true)
                        Text("Awaiting unbriefed baseline sessions")
                            .font(NaradaType.meta)
                            .foregroundStyle(NaradaTheme.muted)
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, minHeight: 86, alignment: .leading)
                    .background(
                        RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                            .fill(NaradaTheme.canvasSoft)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                            .strokeBorder(NaradaTheme.adaptiveHairline, lineWidth: 1)
                    )
                }

                if !measuredRows.isEmpty {
                    NaradaHairline(subtle: true)
                    VStack(spacing: 5) {
                        ForEach(measuredRows) { row in
                            HStack(spacing: 8) {
                                Text(UsageAgentNormalizer.displayName(row.agent))
                                    .font(NaradaType.meta)
                                    .fontWeight(.medium)
                                    .foregroundStyle(NaradaTheme.ink)
                                    .frame(width: 96, alignment: .leading)
                                Text(OwnerOverviewText.tokenLine(row))
                                    .font(NaradaType.mono)
                                    .monospacedDigit()
                                    .foregroundStyle(NaradaTheme.body)
                                    .lineLimit(1)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                Text("n=\(row.sessions)")
                                    .font(NaradaType.mono)
                                    .monospacedDigit()
                                    .foregroundStyle(NaradaTheme.muted)
                            }
                        }
                    }
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .naradaSquircle(cornerRadius: NaradaTheme.radiusCard, fill: NaradaTheme.canvasCard, litTop: true)

            // Right: Cache-Hit Ratio (7d)
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 6) {
                    Text("Cache-Hit Ratio (7d)")
                        .font(NaradaType.meta)
                        .fontWeight(.medium)
                        .foregroundStyle(NaradaTheme.muted)
                        .lineLimit(1)
                    NaradaInfoTip(text: "Computed as cache_read ÷ (input + cache_read) from OTel or session transcripts.")
                    Spacer(minLength: 4)
                }

                VStack(alignment: .leading, spacing: 4) {
                    if let cache = cacheSummary, cache.ready, let ratio = cache.hitRatio {
                        Text("\(Int((ratio * 100).rounded()))%")
                            .font(NaradaType.readout(32))
                            .foregroundStyle(ratio >= 0.5 ? NaradaTheme.success : NaradaTheme.ink)
                        Text("\(OwnerOverviewText.number(cache.cached)) cached · \(OwnerOverviewText.number(cache.fresh)) fresh across \(cache.sessions) session\(cache.sessions == 1 ? "" : "s")")
                            .font(NaradaType.meta)
                            .foregroundStyle(NaradaTheme.body)
                            .lineSpacing(2)
                            .fixedSize(horizontal: false, vertical: true)
                    } else if let cache = cacheSummary, !cache.ready {
                        Text("Scanning…")
                            .font(NaradaType.sectionLarge)
                            .foregroundStyle(NaradaTheme.ink)
                        Text("Reading local session transcripts in a background worker.")
                            .font(NaradaType.meta)
                            .foregroundStyle(NaradaTheme.body)
                            .lineSpacing(2)
                            .fixedSize(horizontal: false, vertical: true)
                    } else {
                        Text("no sessions this week")
                            .font(NaradaType.sectionLarge)
                            .foregroundStyle(NaradaTheme.ink)
                        Text("Displays \"no sessions this week\" when cache telemetry isn't present — never 0%.")
                            .font(NaradaType.meta)
                            .foregroundStyle(NaradaTheme.body)
                            .lineSpacing(2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(.vertical, 6)

                Spacer(minLength: 0)

                HStack(spacing: 6) {
                    NaradaIcon(.info, size: NaradaIconSize.small)
                        .foregroundStyle(NaradaTheme.muted)
                    Text(cacheSummary?.ready == true
                         ? "Live · 7d scan (/api/usage/cache)"
                         : (ownerLoadFailed ? "Bridge offline" : "No sessions scanned yet"))
                        .font(NaradaType.mono)
                        .foregroundStyle(NaradaTheme.muted)
                        .lineLimit(1)
                }
            }
            .padding(16)
            .frame(width: 310, alignment: .topLeading)
            .naradaSquircle(cornerRadius: NaradaTheme.radiusCard, fill: NaradaTheme.canvasCard, litTop: true)
        }
    }

    // MARK: - Section 2: Cache Ratio & Daily Agent Activity

    private var cacheAndDailyActivitySection: some View {
        let summary = weeklyActivity
        let maxDayTotal = max(1, summary.dailyBuckets.map(\.total).max() ?? 1)

        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                HStack(spacing: 8) {
                    NaradaIcon(.gauge, size: NaradaIconSize.compact)
                        .foregroundStyle(NaradaTheme.accent)
                    Text("7-Day Agent Activity")
                        .font(NaradaType.sectionLarge)
                        .foregroundStyle(NaradaTheme.ink)
                    NaradaInfoTip(text: "Aggregates real store events and audit calls from the past 7 days for Claude Code, Grok, and Antigravity. Codex appears only if historical records exist.")
                }
                Spacer(minLength: 8)
                Text(summary.totalRecords == 0
                     ? "no sessions this week"
                     : "\(summary.totalEvents) events · \(summary.totalAuditCalls) audit calls")
                    .font(NaradaType.mono)
                    .monospacedDigit()
                    .foregroundStyle(summary.totalRecords == 0 ? NaradaTheme.muted : NaradaTheme.body)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)

            NaradaHairline(subtle: false)

            VStack(alignment: .leading, spacing: 16) {
                // Daily bar chart (last 7 days)
                if summary.totalRecords == 0 {
                    HStack(spacing: 10) {
                        NaradaIcon(.clock, size: NaradaIconSize.compact)
                            .foregroundStyle(NaradaTheme.muted)
                        Text("no sessions this week — events and audit calls recorded for \(activeProject) will chart here.")
                            .font(NaradaType.meta)
                            .foregroundStyle(NaradaTheme.muted)
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                            .fill(NaradaTheme.canvasSoft)
                    )
                } else {
                    HStack(alignment: .bottom, spacing: 10) {
                        ForEach(summary.dailyBuckets) { bucket in
                            VStack(spacing: 6) {
                                Text(bucket.total > 0 ? "\(bucket.total)" : "—")
                                    .font(NaradaType.mono)
                                    .monospacedDigit()
                                    .foregroundStyle(bucket.total > 0 ? NaradaTheme.ink : NaradaTheme.muted)
                                RoundedRectangle(cornerRadius: NaradaTheme.radiusSm, style: .continuous)
                                    .fill(bucket.total > 0 ? NaradaTheme.accent : NaradaTheme.canvasSoft)
                                    .frame(height: max(4, CGFloat(bucket.total) / CGFloat(maxDayTotal) * 56))
                                Text(bucket.dayLabel)
                                    .font(NaradaType.mono)
                                    .foregroundStyle(NaradaTheme.muted)
                            }
                            .frame(maxWidth: .infinity)
                        }
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 10)
                    .background(
                        RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                            .fill(NaradaTheme.canvas)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                            .strokeBorder(NaradaTheme.adaptiveHairlineSubtle, lineWidth: 1)
                    )
                }

                // Per-agent breakdown rows
                VStack(spacing: 8) {
                    ForEach(summary.agentRows) { row in
                        HStack(spacing: 12) {
                            HStack(spacing: 6) {
                                Circle()
                                    .fill(row.total > 0 ? row.tint : NaradaTheme.muted.opacity(0.45))
                                    .frame(width: 6, height: 6)
                                Text(row.name)
                                    .font(NaradaType.bodyEmphasis)
                                    .foregroundStyle(NaradaTheme.ink)
                                if row.isHistorical {
                                    Text("historical")
                                        .font(NaradaType.meta)
                                        .foregroundStyle(NaradaTheme.muted)
                                        .padding(.horizontal, 5)
                                        .padding(.vertical, 1)
                                        .background(
                                            RoundedRectangle(cornerRadius: NaradaTheme.radiusSm, style: .continuous)
                                                .fill(NaradaTheme.canvasSoft)
                                        )
                                }
                            }
                            .frame(width: 170, alignment: .leading)

                            if row.total == 0 {
                                Text("no sessions this week")
                                    .font(NaradaType.meta)
                                    .foregroundStyle(NaradaTheme.muted)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            } else {
                                NaradaAnimatedBar(
                                    fraction: Double(row.total) / Double(max(1, summary.totalRecords)),
                                    color: row.tint,
                                    height: 6
                                )
                                .frame(maxWidth: 200)

                                Spacer(minLength: 8)

                                Text("\(row.eventCount) ev · \(row.auditCount) calls")
                                    .font(NaradaType.mono)
                                    .monospacedDigit()
                                    .foregroundStyle(NaradaTheme.body)

                                if let avgMs = row.avgLatencyMs {
                                    Text("\(avgMs)ms avg")
                                        .font(NaradaType.mono)
                                        .monospacedDigit()
                                        .foregroundStyle(NaradaTheme.muted)
                                        .frame(width: 72, alignment: .trailing)
                                }

                                Text(UsageByteFormat.format(row.totalBytes))
                                    .font(NaradaType.mono)
                                    .monospacedDigit()
                                    .foregroundStyle(NaradaTheme.muted)
                                    .frame(width: 68, alignment: .trailing)
                            }
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(
                            RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                                .fill(NaradaTheme.canvasSoft)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                                .strokeBorder(NaradaTheme.adaptiveHairlineSubtle, lineWidth: 1)
                        )
                    }
                }
            }
            .padding(16)
        }
        .naradaSquircle(cornerRadius: NaradaTheme.radiusCard, fill: NaradaTheme.canvasCard, litTop: true)
    }

    // MARK: - Section 3: 4 Weekly Waste Flags

    private var weeklyWasteFlagsSection: some View {
        let cacheReady = cacheSummary?.ready == true
        let hasSessions = (cacheSummary?.sessions ?? 0) > 0
        let lowCacheFlagged = cacheReady && hasSessions && ((cacheSummary?.hitRatio ?? 1.0) < 0.5)
        let headerStatus: String = {
            if cacheReady { return "Live · 7d scan" }
            if ownerLoadFailed { return "Bridge offline" }
            return "No sessions scanned yet"
        }()
        let lowCacheStatus: String = {
            if cacheReady && hasSessions, let ratio = cacheSummary?.hitRatio {
                let pct = Int((ratio * 100).rounded())
                return lowCacheFlagged ? "1 flagged · \(pct)% hit ratio" : "0 flagged · \(pct)% hit ratio"
            }
            if cacheReady { return "0 flagged · no sessions this week" }
            return ownerLoadFailed ? "Bridge offline" : "Awaiting transcript scan"
        }()
        let detailPendingStatus: String = {
            if otelStatus?.listening == true && !otelCalls.isEmpty {
                return "OTel active · heuristic not emitted"
            }
            if cacheReady {
                return "No per-session detail emitted"
            }
            return ownerLoadFailed ? "Bridge offline" : "Awaiting transcript / OTel scan"
        }()

        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("4 Weekly Waste Flags")
                    .font(NaradaType.sectionLarge)
                    .foregroundStyle(NaradaTheme.ink)
                NaradaInfoTip(text: "Flags inefficient context loops from local transcript and OTel scans via /api/usage/cache.")
                Spacer(minLength: 8)
                Text(headerStatus)
                    .font(NaradaType.mono)
                    .foregroundStyle(cacheReady ? NaradaTheme.success : NaradaTheme.muted)
            }

            HStack(spacing: 12) {
                wasteFlagCard(
                    slug: "low-cache",
                    rule: "<50% cache hit",
                    detail: "Repeated cold prefixes inflate fresh token cost.",
                    statusText: lowCacheStatus,
                    isFlagged: lowCacheFlagged
                )
                wasteFlagCard(
                    slug: "heavy-reading",
                    rule: ">40 reads before 1st edit",
                    detail: "Long exploration loops before making a change.",
                    statusText: detailPendingStatus
                )
                wasteFlagCard(
                    slug: "cold-restart",
                    rule: "<30m same project",
                    detail: "Short restart discarding warm prompt cache.",
                    statusText: detailPendingStatus
                )
                wasteFlagCard(
                    slug: "duplicate-reading",
                    rule: "10+ shared files",
                    detail: "Two agents reading the same files without a brief.",
                    statusText: detailPendingStatus
                )
            }
        }
        .padding(16)
        .naradaSquircle(cornerRadius: NaradaTheme.radiusCard, fill: NaradaTheme.canvasCard, litTop: true)
    }

    private func wasteFlagCard(
        slug: String,
        rule: String,
        detail: String,
        statusText: String,
        isFlagged: Bool = false
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(slug)
                    .font(NaradaType.monoSmall)
                    .foregroundStyle(NaradaTheme.ink)
                    .lineLimit(1)
                Spacer(minLength: 4)
                NaradaInfoTip(text: detail)
            }
            Text(rule)
                .font(NaradaType.meta)
                .foregroundStyle(NaradaTheme.muted)
                .lineLimit(2)
            Spacer(minLength: 4)
            Text(statusText)
                .font(NaradaType.mono)
                .monospacedDigit()
                .foregroundStyle(isFlagged ? NaradaTheme.warning : NaradaTheme.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(12)
        .frame(maxWidth: .infinity, minHeight: 96, alignment: .topLeading)
        .background(
            RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                .fill(isFlagged ? NaradaTheme.warning.opacity(0.10) : NaradaTheme.canvasSoft)
        )
        .overlay(
            RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                .strokeBorder(isFlagged ? NaradaTheme.warning.opacity(0.30) : NaradaTheme.adaptiveHairline, lineWidth: 1)
        )
    }

    // MARK: - Section 4: Dual-Mode Execution Trace Preview

    private var dualModeTracePreviewSection: some View {
        let recentAudit = Array(projectAudit.prefix(12))

        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(tracePreviewMode == .flatAudit
                         ? "Audit & Events Metadata (Live Today)"
                         : "3-Tier OTel Trace (127.0.0.1:4318)")
                        .font(NaradaType.sectionLarge)
                        .foregroundStyle(NaradaTheme.ink)
                    Text(tracePreviewMode == .flatAudit
                         ? "Flat audit rows · no fabricated cost or tokens"
                         : "Opt-in: \"Capture reasoning content locally\" stays off unless enabled in Settings.")
                        .font(NaradaType.meta)
                        .foregroundStyle(NaradaTheme.muted)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                HStack(spacing: 8) {
                    HStack(spacing: 2) {
                        ForEach(TracePreviewMode.allCases) { item in
                            let selected = tracePreviewMode == item
                            Button {
                                NaradaSound.shared.play(.select)
                                withAnimation(Motion.animation(.micro)) {
                                    tracePreviewMode = item
                                }
                            } label: {
                                Text(item.rawValue)
                                    .font(NaradaType.meta)
                                    .foregroundStyle(selected ? NaradaTheme.ink : NaradaTheme.muted)
                                    .padding(.horizontal, 8)
                                    .frame(height: 24)
                                    .background(
                                        RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome - 1, style: .continuous)
                                            .fill(selected ? NaradaTheme.canvasSoft : Color.clear)
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(2)
                    .background(
                        RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                            .fill(NaradaTheme.chrome)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                            .strokeBorder(NaradaTheme.adaptiveHairline, lineWidth: 1)
                    )

                    Button {
                        NaradaSound.shared.play(.select)
                        withAnimation(Motion.animation(.state)) {
                            mode = .trace
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Text("Open Trace Waterfall")
                                .font(NaradaType.chrome)
                                .foregroundStyle(NaradaTheme.ink)
                            NaradaIcon(.arrowRight, size: NaradaIconSize.small)
                                .foregroundStyle(NaradaTheme.muted)
                        }
                        .padding(.horizontal, 10)
                        .frame(height: 28)
                        .background(
                            RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                                .fill(NaradaTheme.canvasSoft)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                                .strokeBorder(NaradaTheme.adaptiveHairlineStrong, lineWidth: 1)
                        )
                    }
                    .buttonStyle(TactileButtonStyle(scale: 0.96))
                }
                .fixedSize()
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)

            NaradaHairline(subtle: false)

            if tracePreviewMode == .flatAudit {
                NaradaMetricColumnHeader(columns: [
                    ("Time", 104, .leading),
                    ("Agent", 110, .leading),
                    ("Tool", nil, .leading),
                    ("Outcome", 72, .leading),
                    ("Latency / Size", 120, .trailing),
                ])

                if recentAudit.isEmpty {
                    HStack(spacing: 10) {
                        NaradaIcon(.scroll, size: NaradaIconSize.compact)
                            .foregroundStyle(NaradaTheme.muted)
                        Text("No audit rows recorded for \(activeProject) yet.")
                            .font(NaradaType.meta)
                            .foregroundStyle(NaradaTheme.muted)
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    VStack(spacing: 0) {
                        ForEach(Array(recentAudit.enumerated()), id: \.element.id) { index, entry in
                            if index > 0 {
                                NaradaHairline(subtle: true)
                            }
                            HStack(spacing: 12) {
                                Text(NaradaTimeFormat.human(entry.ts))
                                    .font(NaradaType.mono)
                                    .monospacedDigit()
                                    .foregroundStyle(NaradaTheme.muted)
                                    .lineLimit(1)
                                    .frame(width: 104, alignment: .leading)

                                Text(UsageAgentNormalizer.displayName(entry.actor ?? "unknown"))
                                    .font(NaradaType.mono)
                                    .foregroundStyle(NaradaTheme.ink)
                                    .lineLimit(1)
                                    .frame(width: 110, alignment: .leading)

                                Text(entry.tool)
                                    .font(NaradaType.mono)
                                    .foregroundStyle(NaradaTheme.accent)
                                    .lineLimit(1)
                                    .truncationMode(.tail)
                                    .frame(maxWidth: .infinity, alignment: .leading)

                                Text(entry.ok ? "ok" : (entry.errorCode ?? "error"))
                                    .font(NaradaType.mono)
                                    .foregroundStyle(entry.ok ? NaradaTheme.success : NaradaTheme.danger)
                                    .lineLimit(1)
                                    .frame(width: 72, alignment: .leading)

                                Text("\(entry.durationMs)ms · \(UsageByteFormat.format(entry.bytesIn + entry.bytesOut))")
                                    .font(NaradaType.mono)
                                    .monospacedDigit()
                                    .foregroundStyle(NaradaTheme.muted)
                                    .lineLimit(1)
                                    .frame(width: 120, alignment: .trailing)
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                        }
                    }
                }
            } else {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 8) {
                        Circle()
                            .fill(otelStatus?.listening == true ? NaradaTheme.success : NaradaTheme.warning)
                            .frame(width: 7, height: 7)
                        Text(otelStatus?.listening == true
                             ? "OTLP receiver listening on 127.0.0.1:\(otelStatus?.port ?? 4318)"
                             : "OTLP receiver offline")
                            .font(NaradaType.bodyEmphasis)
                            .foregroundStyle(NaradaTheme.ink)
                        Spacer(minLength: 8)
                        Text("\(otelStatus?.calls ?? otelCalls.count) call\((otelStatus?.calls ?? otelCalls.count) == 1 ? "" : "s")")
                            .font(NaradaType.mono)
                            .monospacedDigit()
                            .foregroundStyle(NaradaTheme.muted)
                        if let snippet = otelStatus?.snippet, !snippet.isEmpty {
                            Button {
                                NSPasteboard.copyText(snippet)
                                NaradaSound.shared.play(.copy)
                                copiedOtelSnippet = true
                                Task { @MainActor in
                                    try? await Task.sleep(nanoseconds: 1_500_000_000)
                                    copiedOtelSnippet = false
                                }
                            } label: {
                                Text(copiedOtelSnippet ? "Copied" : "Copy settings snippet")
                                    .font(NaradaType.chrome)
                                    .padding(.horizontal, 8)
                                    .frame(height: 24)
                            }
                            .buttonStyle(NaradaActionStyle(kind: .secondary))
                        }
                    }

                    if otelCalls.isEmpty {
                        Text("No OTLP spans or model calls received yet. Point Claude Code's OTLP/HTTP JSON exporter at http://127.0.0.1:4318 — Narada keeps only numeric counters, model names, tool names, and session IDs.")
                            .font(NaradaType.meta)
                            .foregroundStyle(NaradaTheme.body)
                            .lineSpacing(2)
                            .fixedSize(horizontal: false, vertical: true)
                    } else {
                        VStack(spacing: 0) {
                            NaradaMetricColumnHeader(columns: [
                                ("Time", 96, .leading),
                                ("Agent", 96, .leading),
                                ("Tool / Model", nil, .leading),
                                ("Tokens", 180, .trailing),
                                ("Latency", 68, .trailing),
                            ])
                            ForEach(Array(otelCalls.prefix(12).enumerated()), id: \.element.id) { idx, call in
                                if idx > 0 { NaradaHairline(subtle: true) }
                                HStack(spacing: 12) {
                                    Text(NaradaTimeFormat.human(call.ts))
                                        .font(NaradaType.mono)
                                        .foregroundStyle(NaradaTheme.muted)
                                        .frame(width: 96, alignment: .leading)
                                    Text(UsageAgentNormalizer.displayName(call.agent))
                                        .font(NaradaType.mono)
                                        .foregroundStyle(NaradaTheme.ink)
                                        .frame(width: 96, alignment: .leading)
                                    Text(call.tool.isEmpty ? (call.model.isEmpty ? call.kind : call.model) : call.tool)
                                        .font(NaradaType.mono)
                                        .foregroundStyle(NaradaTheme.accent)
                                        .lineLimit(1)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                    Text("\(call.input) in / \(call.cache_read) cache / \(call.output) out")
                                        .font(NaradaType.mono)
                                        .monospacedDigit()
                                        .foregroundStyle(NaradaTheme.body)
                                        .lineLimit(1)
                                        .frame(width: 180, alignment: .trailing)
                                    Text("\(call.duration_ms)ms")
                                        .font(NaradaType.mono)
                                        .monospacedDigit()
                                        .foregroundStyle(NaradaTheme.muted)
                                        .frame(width: 68, alignment: .trailing)
                                }
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                            }
                        }
                        .naradaSquircle(
                            cornerRadius: NaradaTheme.radiusChrome,
                            fill: NaradaTheme.canvas,
                            strokeColor: NaradaTheme.adaptiveHairline,
                            litTop: false
                        )
                    }
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .naradaSquircle(cornerRadius: NaradaTheme.radiusCard, fill: NaradaTheme.canvasCard, litTop: true)
    }

    // MARK: - Networking

    private func loadOwnerView(project: String) async {
        isLoadingOwner = true
        defer { isLoadingOwner = false }
        async let fetchedCache = try? hubStore.client.cacheSummary(project: project, days: 7)
        async let fetchedOtelStatus = try? hubStore.client.otelStatus()
        async let fetchedOtelCalls = try? hubStore.client.otelCalls(limit: 25)
        do {
            let result = try await hubStore.client.ownerView(project: project)
            let (cache, status, calls) = await (fetchedCache, fetchedOtelStatus, fetchedOtelCalls)
            guard activeProject == project else { return }
            ownerView = result
            cacheSummary = cache
            otelStatus = status
            otelCalls = calls ?? []
            ownerLoadFailed = false
        } catch {
            let (cache, status, calls) = await (fetchedCache, fetchedOtelStatus, fetchedOtelCalls)
            guard activeProject == project else { return }
            ownerView = nil
            cacheSummary = cache
            otelStatus = status
            otelCalls = calls ?? []
            ownerLoadFailed = true
        }
    }
}

// MARK: - Weekly Aggregation Helpers (Pure & Honest)

private enum UsageAgentNormalizer {
    static func canonicalKey(_ raw: String) -> String {
        let lower = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if lower.contains("claude") { return "claude" }
        if lower.contains("grok") { return "grok" }
        if lower.contains("antigravity") || lower == "agy" { return "antigravity" }
        if lower.contains("codex") { return "codex" }
        return lower.isEmpty ? "other" : lower
    }

    static func displayName(_ raw: String) -> String {
        switch canonicalKey(raw) {
        case "claude": return "Claude Code"
        case "grok": return "Grok"
        case "antigravity": return "Antigravity"
        case "codex": return "Codex"
        default: return raw.isEmpty ? "Other" : raw
        }
    }

    static func tint(for key: String) -> Color {
        switch key {
        case "claude": return NaradaTheme.accent
        case "grok": return NaradaTheme.success
        case "antigravity": return NaradaTheme.warning
        case "codex": return NaradaTheme.muted
        default: return NaradaTheme.body
        }
    }
}

private enum UsageByteFormat {
    static func format(_ bytes: Int) -> String {
        if bytes < 1024 { return "\(bytes)B" }
        let kb = Double(bytes) / 1024.0
        if kb < 1024 { return String(format: "%.1fKB", kb) }
        return String(format: "%.1fMB", kb / 1024.0)
    }
}

private struct UsageDailyBucket: Identifiable {
    let id: String
    let dayLabel: String
    let total: Int
}

private struct UsageAgentActivityRow: Identifiable {
    let key: String
    let name: String
    let isHistorical: Bool
    let tint: Color
    let eventCount: Int
    let auditCount: Int
    let avgLatencyMs: Int?
    let totalBytes: Int

    var total: Int { eventCount + auditCount }
    var id: String { key }
}

private struct UsageWeeklySummary {
    let totalEvents: Int
    let totalAuditCalls: Int
    let dailyBuckets: [UsageDailyBucket]
    let agentRows: [UsageAgentActivityRow]

    var totalRecords: Int { totalEvents + totalAuditCalls }

    static func build(events: [StoreEvent], audit: [AuditEntryDTO], now: Date) -> UsageWeeklySummary {
        let cal = Calendar.current
        let todayStart = cal.startOfDay(for: now)
        guard let windowStart = cal.date(byAdding: .day, value: -6, to: todayStart) else {
            return UsageWeeklySummary(totalEvents: 0, totalAuditCalls: 0, dailyBuckets: [], agentRows: [])
        }

        let dayFormatter = DateFormatter()
        dayFormatter.locale = Locale(identifier: "en_US_POSIX")
        dayFormatter.dateFormat = "EEE"

        let keyFormatter = DateFormatter()
        keyFormatter.locale = Locale(identifier: "en_US_POSIX")
        keyFormatter.dateFormat = "yyyy-MM-dd"

        var dayCounts: [String: Int] = [:]
        var eventCounts: [String: Int] = [:]
        var auditCounts: [String: Int] = [:]
        var latencySums: [String: Int] = [:]
        var byteSums: [String: Int] = [:]

        var totalEvents = 0
        var totalAudit = 0

        for ev in events {
            guard let date = LeaseFormatter.parse(ev.ts), date >= windowStart else { continue }
            totalEvents += 1
            let dayKey = keyFormatter.string(from: cal.startOfDay(for: date))
            dayCounts[dayKey, default: 0] += 1
            let agentKey = UsageAgentNormalizer.canonicalKey(ev.actor)
            eventCounts[agentKey, default: 0] += 1
        }

        for row in audit {
            guard let date = LeaseFormatter.parse(row.ts), date >= windowStart else { continue }
            totalAudit += 1
            let dayKey = keyFormatter.string(from: cal.startOfDay(for: date))
            dayCounts[dayKey, default: 0] += 1
            let agentKey = UsageAgentNormalizer.canonicalKey(row.actor ?? "")
            auditCounts[agentKey, default: 0] += 1
            latencySums[agentKey, default: 0] += row.durationMs
            byteSums[agentKey, default: 0] += row.bytesIn + row.bytesOut
        }

        var buckets: [UsageDailyBucket] = []
        for offset in 0..<7 {
            guard let day = cal.date(byAdding: .day, value: offset, to: windowStart) else { continue }
            let dayKey = keyFormatter.string(from: day)
            buckets.append(UsageDailyBucket(
                id: dayKey,
                dayLabel: dayFormatter.string(from: day),
                total: dayCounts[dayKey, default: 0]
            ))
        }

        // Always display the 3 active agents; include historical Codex ONLY when real records exist.
        var orderedKeys = ["claude", "grok", "antigravity"]
        if (eventCounts["codex", default: 0] + auditCounts["codex", default: 0]) > 0 {
            orderedKeys.append("codex")
        }

        let agentRows: [UsageAgentActivityRow] = orderedKeys.map { key in
            let aCount = auditCounts[key, default: 0]
            let avgMs = aCount > 0 ? latencySums[key, default: 0] / aCount : nil
            return UsageAgentActivityRow(
                key: key,
                name: UsageAgentNormalizer.displayName(key),
                isHistorical: key == "codex",
                tint: UsageAgentNormalizer.tint(for: key),
                eventCount: eventCounts[key, default: 0],
                auditCount: aCount,
                avgLatencyMs: avgMs,
                totalBytes: byteSums[key, default: 0]
            )
        }

        return UsageWeeklySummary(
            totalEvents: totalEvents,
            totalAuditCalls: totalAudit,
            dailyBuckets: buckets,
            agentRows: agentRows
        )
    }
}
