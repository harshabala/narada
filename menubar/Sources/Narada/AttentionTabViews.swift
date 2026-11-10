import AppKit
import SwiftUI

struct DiffPreviewView: View {
    @Environment(\.colorScheme) private var colorScheme
    let diff: String
    @State private var isExpanded: Bool

    init(diff: String) {
        self.diff = diff
        let lineCount = diff.components(separatedBy: "\n").count
        self._isExpanded = State(initialValue: lineCount <= 100)
    }

    var body: some View {
        let lines = diff.components(separatedBy: "\n")
        let totalCount = lines.count

        VStack(alignment: .leading, spacing: 4) {
            Button {
                withAnimation(Motion.animation(.micro)) {
                    isExpanded.toggle()
                }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                        .font(.system(size: 9, weight: .bold))
                    Text(isExpanded ? "Hide Diff" : "Show Diff Preview (\(totalCount) lines)")
                        .font(.system(size: 10, weight: .semibold))
                        .monospacedDigit()
                    Spacer()
                }
                .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)

            if isExpanded {
                ScrollView([.horizontal, .vertical], showsIndicators: true) {
                    VStack(alignment: .leading, spacing: 1) {
                        ForEach(Array(lines.prefix(100).enumerated()), id: \.offset) { _, line in
                            let (lineColor, bgColor): (Color, Color) = {
                                if line.hasPrefix("+") && !line.hasPrefix("+++") {
                                    let ink = colorScheme == .dark ? NaradaTheme.successInkDark : NaradaTheme.successInk
                                    return (ink, NaradaTheme.success.opacity(0.12))
                                } else if line.hasPrefix("-") && !line.hasPrefix("---") {
                                    let ink = colorScheme == .dark ? NaradaTheme.blockedInkDark : NaradaTheme.blockedInk
                                    return (ink, NaradaTheme.blocked.opacity(0.12))
                                } else if line.hasPrefix("@@") {
                                    let ink = colorScheme == .dark ? NaradaTheme.reviewInkDark : NaradaTheme.reviewInk
                                    return (ink, NaradaTheme.review.opacity(0.10))
                                }
                                return (Color.secondary, Color.clear)
                            }()
                            Text(line.isEmpty ? " " : line)
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundStyle(lineColor)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 4)
                                .background(bgColor)
                        }

                        if totalCount > 100 {
                            Text("… \(totalCount - 100) more lines collapsed")
                                .font(.system(size: 9, weight: .medium, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 4)
                                .padding(.top, 4)
                        }
                    }
                    .padding(6)
                }
                .frame(maxHeight: 180)
                .background(
                    RoundedRectangle(cornerRadius: NaradaTheme.radiusSm)
                        .fill(Color.primary.opacity(0.04))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: NaradaTheme.radiusSm)
                        .stroke(Color.primary.opacity(0.08), lineWidth: 0.5)
                )
            }
        }
    }
}

struct ApprovalCard: View {
    @Environment(\.colorScheme) private var colorScheme
    let approval: ApprovalDTO
    @ObservedObject var hubStore: HubStore

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(approval.summary)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Color.primary)
                    HStack(spacing: 6) {
                        Text(approval.agent)
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(colorScheme == .dark ? NaradaTheme.accentInkDark : NaradaTheme.accentInk)
                        if let expires = approval.expiresAt {
                            TimelineView(.periodic(from: .now, by: 1.0)) { timeline in
                                let countdown = LeaseFormatter.countdown(claimUntil: expires, now: timeline.date)
                                Text("· expires in \(countdown)")
                                    .font(.system(size: 10))
                                    .monospacedDigit()
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }

                Spacer(minLength: 8)

                HStack(spacing: 8) {
                    ActionButton(
                        title: "Approve",
                        systemName: "checkmark.shield",
                        kind: .primary
                    ) {
                        hubStore.resolveApproval(id: approval.id, approve: true)
                    }

                    ActionButton(
                        title: "Deny",
                        systemName: "xmark.shield",
                        kind: .secondary
                    ) {
                        hubStore.resolveApproval(id: approval.id, approve: false)
                    }
                }
            }

            if let diff = approval.diff, !diff.isEmpty {
                DiffPreviewView(diff: diff)
            }
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: NaradaTheme.radiusMd)
                .fill(Color.primary.opacity(0.03))
        )
        .overlay(
            RoundedRectangle(cornerRadius: NaradaTheme.radiusMd)
                .stroke(NaradaTheme.accent.opacity(0.25), lineWidth: 1)
        )
        .padding(.horizontal, 16)
    }
}

struct IssueRow: View {
    let issue: IssueDTO

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Circle()
                .fill(color(for: issue.severity))
                .frame(width: 6, height: 6)
                .padding(.top, 5)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text(issue.title)
                    .font(.system(size: 12, weight: .medium))
                    .lineLimit(2)
                HStack(spacing: 6) {
                    Text(issue.severity.capitalized)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(color(for: issue.severity))
                    Text("·")
                        .foregroundStyle(.secondary)
                    Text(issue.status.capitalized)
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                    if let ev = issue.evidence, !ev.isEmpty {
                        Text("· \(ev)")
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
    }

    private func color(for severity: String) -> Color {
        switch severity {
        case "error": return NaradaTheme.blocked
        case "warn": return NaradaTheme.planning
        default: return NaradaTheme.statusIdle
        }
    }
}

struct AttentionTab: View {
    @ObservedObject var hubStore: HubStore

    private var lastActivityText: String? {
        if let ts = hubStore.events.first?.ts {
            return relativeStamp(ts)
        }
        if let resolvedAt = hubStore.approvals.first?.resolvedAt {
            return relativeStamp(resolvedAt)
        }
        return nil
    }

    var body: some View {
        let pending = hubStore.approvals.filter { $0.status == "pending" || $0.status.isEmpty }
        let open = hubStore.issues.filter { $0.status == "open" }

        if pending.isEmpty && open.isEmpty {
            StateView(state: .allClear(lastActivity: lastActivityText), onPrimaryAction: {
                withAnimation(.spring(response: 0.32, dampingFraction: 0.86)) {
                    hubStore.selectedTab = .activity
                }
            })
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    // 1. Pending Human Approvals
                    if !pending.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                Image(systemName: "checkmark.seal.fill")
                                    .font(.system(size: 13))
                                    .foregroundStyle(NaradaTheme.accent)
                                Text("Pending Approvals (\(pending.count))")
                                    .font(.system(size: 13, weight: .semibold))
                                    .monospacedDigit()
                                Spacer()
                            }
                            .padding(.horizontal, 16)

                            ForEach(pending) { approval in
                                ApprovalCard(approval: approval, hubStore: hubStore)
                            }
                        }
                    }

                    if !pending.isEmpty && !open.isEmpty {
                        Divider()
                            .padding(.horizontal, 16)
                    }

                    // 2. Open Issues
                    if !open.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                Image(systemName: "exclamationmark.triangle.fill")
                                    .font(.system(size: 13))
                                    .foregroundStyle(NaradaTheme.planning)
                                Text("Open Issues (\(open.count))")
                                    .font(.system(size: 13, weight: .semibold))
                                    .monospacedDigit()
                                Spacer()
                            }
                            .padding(.horizontal, 16)

                            ForEach(open) { issue in
                                IssueRow(issue: issue)
                            }
                        }
                    }
                }
                .padding(.vertical, 12)
            }
        }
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
                        HStack(alignment: .top, spacing: 10) {
                            Circle()
                                .fill(color(for: issue.severity))
                                .frame(width: 6, height: 6)
                                .padding(.top, 5)
                                .accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(issue.title)
                                    .font(.system(size: 12, weight: .medium))
                                    .lineLimit(2)
                                Text("\(issue.severity.capitalized) · \(issue.status.capitalized)")
                                    .font(.system(size: 10))
                                    .foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 6)
                    }
                }
            }
        }
    }

    private func color(for severity: String) -> Color {
        switch severity {
        case "error": return NaradaTheme.blocked
        case "warn": return NaradaTheme.planning
        default: return NaradaTheme.statusIdle
        }
    }
}

struct ApprovalsTab: View {
    @ObservedObject var hubStore: HubStore

    private var lastActivityText: String? {
        if let ts = hubStore.events.first?.ts {
            return relativeStamp(ts)
        }
        if let resolvedAt = hubStore.approvals.first?.resolvedAt {
            return relativeStamp(resolvedAt)
        }
        return nil
    }

    var body: some View {
        if hubStore.approvals.isEmpty {
            StateView(state: .allClear(lastActivity: lastActivityText), onPrimaryAction: {
                withAnimation(.spring(response: 0.32, dampingFraction: 0.86)) {
                    hubStore.selectedTab = .activity
                }
            })
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 8) {
                    ForEach(hubStore.approvals) { approval in
                        HStack(alignment: .center, spacing: 12) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(approval.summary)
                                    .font(.system(size: 12, weight: .semibold))
                                HStack(spacing: 6) {
                                    Text(approval.agent)
                                        .font(.system(size: 10, weight: .medium))
                                        .foregroundStyle(.secondary)
                                    if let expires = approval.expiresAt {
                                        TimelineView(.periodic(from: .now, by: 1.0)) { timeline in
                                            Text("· expires \(LeaseFormatter.countdown(claimUntil: expires, now: timeline.date))")
                                                .font(.system(size: 10))
                                                .monospacedDigit()
                                                .foregroundStyle(.secondary)
                                        }
                                    }
                                }
                            }
                            Spacer(minLength: 8)
                            ActionButton(
                                title: "Approve",
                                systemName: "checkmark.shield",
                                kind: .primary
                            ) {
                                hubStore.resolveApproval(id: approval.id, approve: true)
                            }
                            ActionButton(
                                title: "Deny",
                                systemName: "xmark.shield",
                                kind: .secondary
                            ) {
                                hubStore.resolveApproval(id: approval.id, approve: false)
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                    }
                }
                .padding(.vertical, 8)
            }
        }
    }
}
