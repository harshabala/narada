import AppKit
import SwiftUI

// MARK: - Diff Preview (Stitch: ProjectAttention.html)

struct DiffPreviewView: View {
    let diff: String
    @State private var isExpanded: Bool
    @State private var copiedDiff = false

    init(diff: String) {
        self.diff = diff
        let lineCount = diff.components(separatedBy: "\n").count
        self._isExpanded = State(initialValue: lineCount <= 100)
    }

    private var riskCue: String? {
        let lower = diff.lowercased()
        if lower.contains("rm -rf") { return "recursive delete" }
        if lower.contains("--force") || lower.contains(" -f ") { return "Overwrites history" }
        if lower.contains("sudo ") { return "elevated privilege" }
        if lower.contains("drop table") || lower.contains("delete from") { return "destructive SQL" }
        if lower.contains("api_key") || lower.contains("secret") || lower.contains("token=") { return "touches credential" }
        return nil
    }

    var body: some View {
        let lines = diff.components(separatedBy: "\n")
        let totalCount = lines.count

        VStack(alignment: .leading, spacing: 8) {
            NaradaHairline(subtle: false)

            HStack(spacing: 8) {
                Button {
                    NaradaSound.shared.play(.toggle)
                    withAnimation(Motion.animation(.micro)) {
                        isExpanded.toggle()
                    }
                } label: {
                    HStack(spacing: 5) {
                        NaradaIcon(isExpanded ? .caretDown : .caretRight, size: 11)
                        Text(isExpanded ? "Hide code changes" : "Show code changes (\(totalCount) lines)")
                            .font(NaradaType.legend)
                            .monospacedDigit()
                    }
                    .foregroundStyle(NaradaTheme.body)
                }
                .buttonStyle(.plain)

                if let cue = riskCue {
                    NeatMarker(text: cue, tone: .danger)
                }

                Spacer()

                Button {
                    NSPasteboard.copyText(diff)
                    NaradaSound.shared.play(.copy)
                    withAnimation(Motion.micro) { copiedDiff = true }
                    Task { @MainActor in
                        try? await Task.sleep(nanoseconds: 1_500_000_000)
                        withAnimation(Motion.micro) { copiedDiff = false }
                    }
                } label: {
                    HStack(spacing: 4) {
                        NaradaIcon(copiedDiff ? .check : .copy, size: 12)
                        Text(copiedDiff ? "Copied" : "Copy changes")
                            .font(NaradaType.meta)
                    }
                    .foregroundStyle(copiedDiff ? NaradaTheme.success : NaradaTheme.muted)
                    .padding(.horizontal, 8)
                    .frame(height: 24)
                    .background(
                        RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                            .fill(copiedDiff ? NaradaTheme.success.opacity(0.10) : Color.clear)
                    )
                }
                .buttonStyle(.plain)
            }

            if isExpanded {
                ScrollView([.horizontal, .vertical], showsIndicators: true) {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(lines.prefix(100).enumerated()), id: \.offset) { idx, line in
                            let (lineColor, bgColor): (Color, Color) = {
                                if line.hasPrefix("+") && !line.hasPrefix("+++") {
                                    return (NaradaTheme.success, NaradaTheme.success.opacity(0.11))
                                } else if line.hasPrefix("-") && !line.hasPrefix("---") {
                                    return (NaradaTheme.danger, NaradaTheme.danger.opacity(0.11))
                                } else if line.hasPrefix("@@") {
                                    return (NaradaTheme.accent, NaradaTheme.accent.opacity(0.12))
                                }
                                return (NaradaTheme.body, Color.clear)
                            }()
                            HStack(spacing: 12) {
                                Text("\(idx + 1)")
                                    .font(NaradaType.mono)
                                    .monospacedDigit()
                                    .foregroundStyle(NaradaTheme.muted)
                                    .frame(width: 28, alignment: .trailing)
                                Text(line.isEmpty ? " " : line)
                                    .font(NaradaType.mono)
                                    .foregroundStyle(lineColor)
                                    .textSelection(.enabled)
                                Spacer(minLength: 0)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 3)
                            .background(bgColor)
                        }

                        if totalCount > 100 {
                            Text("… \(totalCount - 100) more lines collapsed")
                                .font(NaradaType.mono)
                                .foregroundStyle(NaradaTheme.muted)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                        }
                    }
                    .frame(minWidth: 520, maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 4)
                }
                .frame(maxHeight: 220)
                .naradaSquircle(
                    cornerRadius: NaradaTheme.radiusMd,
                    fill: NaradaTheme.chrome,
                    strokeColor: NaradaTheme.adaptiveHairline,
                    litTop: false
                )
            }
        }
    }
}

// MARK: - Approval Card (Stitch: ProjectAttention.html)

enum ApprovalActionConfirmation {
    case approve
    case deny
}

struct ApprovalCard: View {
    let approval: ApprovalDTO
    @ObservedObject var hubStore: HubStore
    var isPrimaryCard: Bool = false
    @State private var confirmation: ApprovalActionConfirmation? = nil
    @State private var isSubmitting: Bool = false

    private var statusBadgeInfo: (label: String, color: Color) {
        switch approval.status.lowercased() {
        case "approved":
            return ("Approved", NaradaTheme.success)
        case "denied", "rejected":
            return ("Denied", NaradaTheme.danger)
        case "expired":
            return ("Expired", NaradaTheme.muted)
        default:
            return ("Waiting", NaradaTheme.warning)
        }
    }

    private var isPending: Bool {
        let s = approval.status.lowercased()
        return s.isEmpty || s == "pending"
    }

    var body: some View {
        let status = statusBadgeInfo
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .top, spacing: 14) {
                    Text(approval.summary)
                        .font(NaradaType.sectionLarge)
                        .foregroundStyle(NaradaTheme.ink)
                        .fixedSize(horizontal: false, vertical: true)

                    Spacer(minLength: 10)

                    HStack(alignment: .center, spacing: 8) {
                        // Status Badge (6px squircle with dot strictly circular)
                        HStack(spacing: 5) {
                            Circle()
                                .fill(status.color)
                                .frame(width: 6, height: 6)
                                .accessibilityHidden(true)
                            Text(status.label)
                                .font(NaradaType.legend)
                                .foregroundStyle(status.color)
                        }
                        .padding(.horizontal, 9)
                        .frame(height: 26)
                        .background(
                            RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                                .fill(status.color.opacity(0.12))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                                .strokeBorder(status.color.opacity(0.24), lineWidth: 1)
                        )

                        if isPending {
                            if isSubmitting {
                                HStack(spacing: 6) {
                                    ProgressView()
                                        .controlSize(.small)
                                    Text("Resolving…")
                                        .font(NaradaType.meta)
                                        .foregroundStyle(NaradaTheme.muted)
                                }
                                .frame(height: 28)
                            } else if let confirm = confirmation {
                                HStack(spacing: 6) {
                                    Button("Cancel") {
                                        NaradaSound.shared.play(.toggle)
                                        withAnimation(Motion.animation(.state)) {
                                            confirmation = nil
                                        }
                                    }
                                    .buttonStyle(NaradaActionStyle(kind: .ghost))
                                    .fixedSize()

                                    if confirm == .approve {
                                        primaryConfirmApproveButton
                                    } else {
                                        Button("Confirm decline") {
                                            executeResolution(approve: false)
                                        }
                                        .buttonStyle(NaradaActionStyle(kind: .destructive))
                                        .fixedSize()
                                    }
                                }
                                .transition(Motion.transition(.state))
                            } else {
                                HStack(spacing: 8) {
                                    Button {
                                        NaradaSound.shared.play(.toggle)
                                        withAnimation(Motion.animation(.state)) {
                                            confirmation = .deny
                                        }
                                    } label: {
                                        HStack(spacing: 5) {
                                            NaradaIcon(.x, size: NaradaIconSize.small)
                                            Text("Decline")
                                                .font(NaradaType.chrome)
                                        }
                                        .padding(.horizontal, 11)
                                        .frame(height: 28)
                                    }
                                    .buttonStyle(NaradaActionStyle(kind: .secondary))
                                    .fixedSize()
                                    .help("Decline request (asks confirmation)")

                                    primaryApproveButton
                                }
                            }
                        }
                    }
                    .fixedSize(horizontal: true, vertical: false)
                }

                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) {
                        approvalAgentPill
                        approvalTimingText
                        if isPending {
                            approvalNeedsConfirmationPill
                        }
                        if isPrimaryCard && isPending && !isSubmitting {
                            approvalShortcutHint
                        }
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 8) {
                            approvalAgentPill
                            approvalTimingText
                        }

                        if isPending {
                            HStack(spacing: 8) {
                                approvalNeedsConfirmationPill
                                if isPrimaryCard && !isSubmitting {
                                    approvalShortcutHint
                                }
                            }
                        }
                    }
                }
            }

            if let diff = approval.diff, !diff.isEmpty {
                DiffPreviewView(diff: diff)
            }
        }
        .padding(18)
        .naradaSquircle(
            cornerRadius: NaradaTheme.radiusCard,
            fill: NaradaTheme.canvasCard,
            strokeColor: confirmation == .deny
                ? NaradaTheme.danger.opacity(0.35)
                : (confirmation == .approve ? NaradaTheme.accent.opacity(0.45) : NaradaTheme.adaptiveHairline),
            litTop: true,
            shadow: false
        )
    }

    private var approvalAgentPill: some View {
        Text(approval.agent)
            .font(NaradaType.monoSmall)
            .lineLimit(1)
            .foregroundStyle(NaradaTheme.ink)
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background(
                RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                    .fill(NaradaTheme.canvasSoft)
            )
            .overlay(
                RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                    .strokeBorder(NaradaTheme.adaptiveHairline, lineWidth: 1)
            )
            .fixedSize(horizontal: true, vertical: false)
    }

    @ViewBuilder
    private var approvalTimingText: some View {
        if let expires = approval.expiresAt, isPending {
            TimelineView(.periodic(from: .now, by: 1.0)) { timeline in
                let countdown = LeaseFormatter.countdown(claimUntil: expires, now: timeline.date)
                Text("Auto-expires in \(countdown)")
                    .font(NaradaType.mono)
                    .monospacedDigit()
                    .lineLimit(1)
                    .foregroundStyle(NaradaTheme.muted)
                    .fixedSize(horizontal: true, vertical: false)
            }
        } else if let resolved = approval.resolvedAt {
            Text("Resolved \(NaradaTimeFormat.human(resolved))")
                .font(NaradaType.mono)
                .monospacedDigit()
                .lineLimit(1)
                .foregroundStyle(NaradaTheme.muted)
                .fixedSize(horizontal: true, vertical: false)
        }
    }

    private var approvalNeedsConfirmationPill: some View {
        HStack(spacing: 4) {
            NaradaIcon(.clockCounterClockwise, size: 11)
                .foregroundStyle(NaradaTheme.muted)
            Text("Needs confirmation")
                .font(NaradaType.meta)
                .lineLimit(1)
                .foregroundStyle(NaradaTheme.body)
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 2)
        .background(
            RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                .fill(NaradaTheme.canvasSoft)
        )
        .overlay(
            RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                .strokeBorder(NaradaTheme.adaptiveHairline, lineWidth: 1)
        )
        .fixedSize(horizontal: true, vertical: false)
    }

    private var approvalShortcutHint: some View {
        HStack(spacing: 4) {
            NaradaKeycap(label: "⌘↩")
            Text(confirmation == .approve ? "confirm" : "approve")
                .font(NaradaType.meta)
                .lineLimit(1)
                .foregroundStyle(NaradaTheme.muted)
        }
        .fixedSize(horizontal: true, vertical: false)
    }

    @ViewBuilder
    private var primaryApproveButton: some View {
        let btn = Button {
            NaradaSound.shared.play(.toggle)
            withAnimation(Motion.animation(.state)) {
                confirmation = .approve
            }
        } label: {
            HStack(spacing: 5) {
                NaradaIcon(.shieldCheck, size: NaradaIconSize.small)
                Text("Approve")
                    .font(NaradaType.chrome)
            }
            .padding(.horizontal, 12)
            .frame(height: 28)
        }
        .buttonStyle(NaradaActionStyle(kind: .primary))
        .fixedSize()
        .help(isPrimaryCard ? "Approve request (⌘↩)" : "Approve request (asks confirmation)")

        if isPrimaryCard {
            btn.keyboardShortcut(.return, modifiers: .command)
        } else {
            btn
        }
    }

    @ViewBuilder
    private var primaryConfirmApproveButton: some View {
        let btn = Button("Confirm approve") {
            executeResolution(approve: true)
        }
        .buttonStyle(NaradaActionStyle(kind: .primary))
        .fixedSize()

        if isPrimaryCard {
            btn.keyboardShortcut(.return, modifiers: .command)
        } else {
            btn
        }
    }

    private func executeResolution(approve: Bool) {
        withAnimation(Motion.animation(.state)) {
            isSubmitting = true
        }
        Task {
            hubStore.resolveApproval(id: approval.id, approve: approve)
            try? await Task.sleep(nanoseconds: 280_000_000)
            await MainActor.run {
                withAnimation(Motion.animation(.state)) {
                    isSubmitting = false
                    confirmation = nil
                }
            }
        }
    }
}

// MARK: - Issue Row

struct IssueRow: View {
    let issue: IssueDTO
    var isHovered: Bool = false

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Circle()
                .fill(color(for: issue.severity))
                .frame(width: 6, height: 6)
                .padding(.top, 6)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text(issue.title)
                    .font(NaradaType.body)
                    .foregroundStyle(isHovered ? NaradaTheme.ink : NaradaTheme.body)
                    .lineLimit(2)
                HStack(spacing: 8) {
                    Text(issue.severity.capitalized)
                        .font(NaradaType.meta)
                        .foregroundStyle(color(for: issue.severity))
                    Text(issue.status.capitalized)
                        .font(NaradaType.meta)
                        .foregroundStyle(NaradaTheme.muted)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(
            RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                .fill(isHovered ? NaradaTheme.hoverWash : Color.clear)
        )
        .animation(Motion.hover, value: isHovered)
        .help(issue.evidence ?? "")
    }

    private func color(for severity: String) -> Color {
        switch severity {
        case "error": return NaradaTheme.danger
        case "warn": return NaradaTheme.warning
        default: return NaradaTheme.muted
        }
    }
}

// MARK: - Resolved / All-Clear Banner (Stitch: ProjectAttention.html + KartalHarmonicEmblem)

struct AttentionAllClearView: View {
    let lastActivity: String?
    let onViewActivity: () -> Void

    var body: some View {
        NaradaHairlineCard(padding: 18, cornerRadius: NaradaTheme.radiusCard) {
            HStack(spacing: 16) {
                ZStack {
                    RoundedRectangle(cornerRadius: NaradaTheme.radiusMd, style: .continuous)
                        .fill(NaradaTheme.success.opacity(0.10))
                        .frame(width: 44, height: 44)
                        .overlay(
                            RoundedRectangle(cornerRadius: NaradaTheme.radiusMd, style: .continuous)
                                .strokeBorder(NaradaTheme.success.opacity(0.24), lineWidth: 1)
                        )
                    KartalHarmonicEmblem(size: 30, tint: NaradaTheme.success)
                }

                VStack(alignment: .leading, spacing: 3) {
                    Text("All clear — nothing waiting")
                        .font(NaradaType.bodyEmphasis)
                        .foregroundStyle(NaradaTheme.ink)
                    Text(
                        lastActivity != nil
                            ? "No pending approvals or open issues · 0 requests remaining · Last activity \(lastActivity!)."
                            : "No pending approvals or open issues · 0 requests remaining."
                    )
                    .font(NaradaType.meta)
                    .foregroundStyle(NaradaTheme.muted)
                    .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: 12)

                HStack(spacing: 12) {
                    HarmonicWaveStrip(height: 16, tint: NaradaTheme.accent)
                        .frame(width: 42)

                    Button {
                        NaradaSound.shared.play(.select)
                        onViewActivity()
                    } label: {
                        HStack(spacing: 6) {
                            NaradaIcon(.pulse, size: NaradaIconSize.small)
                            Text("View activity")
                                .font(NaradaType.chrome)
                        }
                        .padding(.horizontal, 12)
                        .frame(height: 28)
                    }
                    .buttonStyle(NaradaActionStyle(kind: .secondary))
                }
            }
        }
        .transition(Motion.transition(.state))
    }
}

// MARK: - Grok Untrusted-Folder Warning (Stitch: ProjectAttention.html)

struct GrokHooksTrustBanner: View {
    let detail: String
    @State private var copied = false

    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Circle()
                        .fill(NaradaTheme.warning)
                        .frame(width: 7, height: 7)
                        .accessibilityHidden(true)
                    Text("Grok hooks paused · untrusted folder")
                        .font(NaradaType.sectionLarge)
                        .foregroundStyle(NaradaTheme.ink)
                    Text("/hooks-trust")
                        .font(NaradaType.monoSmall)
                        .foregroundStyle(NaradaTheme.body)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1)
                        .background(
                            RoundedRectangle(cornerRadius: NaradaTheme.radiusSm, style: .continuous)
                                .fill(NaradaTheme.canvasSoft)
                        )
                }
                Text(detail)
                    .font(NaradaType.meta)
                    .foregroundStyle(NaradaTheme.body)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 10)

            Button {
                NSPasteboard.copyText("/hooks-trust")
                NaradaSound.shared.play(.copy)
                withAnimation(Motion.micro) { copied = true }
                Task { @MainActor in
                    try? await Task.sleep(nanoseconds: 1_500_000_000)
                    withAnimation(Motion.micro) { copied = false }
                }
            } label: {
                Text(copied ? "Copied /hooks-trust" : "Copy /hooks-trust")
                    .font(NaradaType.chrome)
                    .padding(.horizontal, 12)
                    .frame(height: 28)
            }
            .buttonStyle(NaradaActionStyle(kind: .secondary))
            .fixedSize()
        }
        .padding(16)
        .naradaSquircle(
            cornerRadius: NaradaTheme.radiusMd,
            fill: NaradaTheme.warning.opacity(0.09),
            strokeColor: NaradaTheme.warning.opacity(0.28),
            litTop: false
        )
    }
}

// MARK: - Attention Tab

struct AttentionTab: View {
    @ObservedObject var hubStore: HubStore
    var scrollable: Bool = true
    @State private var showInfoIssues: Bool = false

    private var lastActivityText: String? {
        if let ts = hubStore.events.first?.ts {
            return NaradaTimeFormat.human(ts)
        }
        if let resolvedAt = hubStore.approvals.first?.resolvedAt {
            return NaradaTimeFormat.human(resolvedAt)
        }
        return nil
    }

    private var grokTrustWarningDetail: String? {
        if let issue = hubStore.issues.first(where: { issue in
            guard issue.status == "open" else { return false }
            let hay = "\(issue.title) \(issue.evidence ?? "")".lowercased()
            return hay.contains("hooks-trust") || (hay.contains("grok") && hay.contains("untrusted"))
        }) {
            if let ev = issue.evidence, !ev.isEmpty { return ev }
            if let repo = hubStore.gitStatus?.repoPath, !repo.isEmpty {
                return "Grok CLI requires explicit folder trust before emitting live hook events for \(repo)."
            }
            return issue.title
        }
        return nil
    }

    @ViewBuilder
    private func attentionBody(
        pending: [ApprovalDTO],
        actionable: [IssueDTO],
        info: [IssueDTO],
        hoveredId: String?
    ) -> some View {
        VStack(alignment: .leading, spacing: 22) {
            if let trustDetail = grokTrustWarningDetail {
                GrokHooksTrustBanner(detail: trustDetail)
            }

            if pending.isEmpty && actionable.isEmpty {
                HStack(spacing: 8) {
                    Text("Needs your approval")
                        .font(NaradaType.sectionLarge)
                        .foregroundStyle(NaradaTheme.ink)
                        .accessibilityAddTraits(.isHeader)
                    Text("0")
                        .font(NaradaType.mono)
                        .foregroundStyle(NaradaTheme.muted)
                }

                AttentionAllClearView(lastActivity: lastActivityText) {
                    hubStore.selectWorkspaceTab(.activity)
                }
            } else {
                if !pending.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(spacing: 8) {
                            Text("Needs your approval")
                                .font(NaradaType.sectionLarge)
                                .foregroundStyle(NaradaTheme.ink)
                                .accessibilityAddTraits(.isHeader)
                            Text("\(pending.count)")
                                .font(NaradaType.mono)
                                .foregroundStyle(NaradaTheme.muted)
                            Spacer()
                        }

                        ForEach(Array(pending.enumerated()), id: \.element.id) { idx, approval in
                            ApprovalCard(approval: approval, hubStore: hubStore, isPrimaryCard: idx == 0)
                        }
                    }
                }

                if !actionable.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        NaradaQuietSectionHeader(title: "Issues", count: actionable.count)

                        NaradaHairlineCard(padding: 4, cornerRadius: NaradaTheme.radiusCard) {
                            VStack(spacing: 2) {
                                ForEach(actionable) { issue in
                                    let rowId = "iss-\(issue.id)"
                                    IssueRow(issue: issue, isHovered: hoveredId == rowId)
                                        .superHoverItem(id: rowId, in: "attentionHover")
                                }
                            }
                        }
                    }
                }
            }

            if !info.isEmpty {
                DisclosureGroup(isExpanded: $showInfoIssues) {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(info) { issue in
                            IssueRow(issue: issue)
                        }
                    }
                    .padding(.top, 6)
                } label: {
                    Text("Info (\(info.count))")
                        .font(NaradaType.section)
                        .foregroundStyle(NaradaTheme.muted)
                }
            }
        }
        .padding(.horizontal, NaradaLayout.contentHorizontalPadding)
        .padding(.vertical, 24)
        .frame(maxWidth: NaradaLayout.contentMaxWidth, alignment: .leading)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    var body: some View {
        let pending = hubStore.approvals.filter { $0.status == "pending" || $0.status.isEmpty }
        let actionable = hubStore.issues.filter { $0.status == "open" && $0.severity != "info" }
        let info = hubStore.issues.filter { $0.status == "open" && $0.severity == "info" }

        VStack(spacing: 0) {
            if scrollable {
                SuperHoverRegion(name: "attentionHover") { hoveredId in
                    ScrollView {
                        attentionBody(pending: pending, actionable: actionable, info: info, hoveredId: hoveredId)
                    }
                }
            } else {
                attentionBody(pending: pending, actionable: actionable, info: info, hoveredId: nil)
            }

            // Subtle Safety Footer (Stitch: ProjectAttention.html)
            NaradaHairline(subtle: false)
            HStack {
                Text("Safety rule · Always ask before overwriting shared history or running destructive actions")
                    .font(NaradaType.meta)
                    .foregroundStyle(NaradaTheme.muted)
                Spacer()
                Text("Local audit log")
                    .font(NaradaType.mono)
                    .foregroundStyle(NaradaTheme.muted)
            }
            .padding(.horizontal, NaradaLayout.contentHorizontalPadding)
            .padding(.vertical, 10)
            .frame(maxWidth: NaradaLayout.contentMaxWidth, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(NaradaTheme.canvas)
        }
        .background(NaradaTheme.canvas)
    }
}

struct IssuesTab: View {
    let issues: [IssueDTO]

    var body: some View {
        if issues.isEmpty {
            StateView(state: .noIssues, onPrimaryAction: {})
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(issues) { issue in
                        IssueRow(issue: issue)
                            .padding(.horizontal, 14)
                    }
                }
            }
        }
    }
}

struct ApprovalsTab: View {
    @ObservedObject var hubStore: HubStore

    private var lastActivityText: String? {
        if let ts = hubStore.events.first?.ts {
            return NaradaTimeFormat.human(ts)
        }
        if let resolvedAt = hubStore.approvals.first?.resolvedAt {
            return NaradaTimeFormat.human(resolvedAt)
        }
        return nil
    }

    var body: some View {
        if hubStore.approvals.isEmpty {
            AttentionAllClearView(lastActivity: lastActivityText) {
                hubStore.selectWorkspaceTab(.activity)
            }
            .padding(.horizontal, NaradaLayout.contentHorizontalPadding)
            .padding(.vertical, 24)
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 10) {
                    ForEach(Array(hubStore.approvals.enumerated()), id: \.element.id) { idx, approval in
                        ApprovalCard(approval: approval, hubStore: hubStore, isPrimaryCard: idx == 0)
                    }
                }
                .padding(.horizontal, NaradaLayout.contentHorizontalPadding)
                .padding(.vertical, 16)
            }
        }
    }
}
