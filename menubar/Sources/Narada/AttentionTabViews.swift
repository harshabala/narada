import AppKit
import SwiftUI

struct DiffPreviewView: View {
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
                        .font(NaradaType.iconChrome)
                    Text(isExpanded ? "Hide Diff" : "Show Diff Preview (\(totalCount) lines)")
                        .font(NaradaType.chrome)
                        .monospacedDigit()
                    Spacer()
                }
                .foregroundStyle(NaradaTheme.muted)
            }
            .buttonStyle(.plain)

            if isExpanded {
                ScrollView([.horizontal, .vertical], showsIndicators: true) {
                    VStack(alignment: .leading, spacing: 1) {
                        ForEach(Array(lines.prefix(100).enumerated()), id: \.offset) { _, line in
                            let (lineColor, bgColor): (Color, Color) = {
                                if line.hasPrefix("+") && !line.hasPrefix("+++") {
                                    return (NaradaTheme.success, NaradaTheme.success.opacity(0.12))
                                } else if line.hasPrefix("-") && !line.hasPrefix("---") {
                                    return (NaradaTheme.danger, NaradaTheme.danger.opacity(0.12))
                                } else if line.hasPrefix("@@") {
                                    return (NaradaTheme.accentDusk, NaradaTheme.accentDusk.opacity(0.10))
                                }
                                return (NaradaTheme.muted, Color.clear)
                            }()
                            Text(line.isEmpty ? " " : line)
                                .font(NaradaType.mono)
                                .foregroundStyle(lineColor)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 4)
                                .background(bgColor)
                        }

                        if totalCount > 100 {
                            Text("… \(totalCount - 100) more lines collapsed")
                                .font(NaradaType.mono)
                                .foregroundStyle(NaradaTheme.muted)
                                .padding(.horizontal, 4)
                                .padding(.top, 4)
                        }
                    }
                    .padding(6)
                }
                .frame(maxHeight: 180)
                .background(
                    RoundedRectangle(cornerRadius: NaradaTheme.radiusSm, style: .continuous)
                        .fill(NaradaTheme.canvasSoft)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: NaradaTheme.radiusSm, style: .continuous)
                        .stroke(NaradaTheme.hairline, lineWidth: 1)
                )
            }
        }
    }
}

enum ApprovalActionConfirmation {
    case approve
    case deny
}

struct ApprovalCard: View {
    let approval: ApprovalDTO
    @ObservedObject var hubStore: HubStore
    @State private var confirmation: ApprovalActionConfirmation? = nil
    @State private var isSubmitting: Bool = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(approval.summary)
                        .font(NaradaType.body)
                        .foregroundStyle(NaradaTheme.ink)

                    HStack(spacing: 6) {
                        Text(approval.agent)
                            .font(NaradaType.monoSmall)
                            .foregroundStyle(NaradaTheme.body)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(
                                RoundedRectangle(cornerRadius: NaradaTheme.radiusSm, style: .continuous)
                                    .fill(Color.white.opacity(0.06))
                            )

                        if let expires = approval.expiresAt {
                            TimelineView(.periodic(from: .now, by: 1.0)) { timeline in
                                let countdown = LeaseFormatter.countdown(claimUntil: expires, now: timeline.date)
                                Text("· expires in \(countdown)")
                                    .font(NaradaType.meta)
                                    .monospacedDigit()
                                    .foregroundStyle(NaradaTheme.muted)
                            }
                        }
                    }
                }

                Spacer(minLength: 8)

                // Actions area with confirmation state & in-flight spinner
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
                            withAnimation(Motion.animation(.state)) {
                                confirmation = nil
                            }
                        }
                        .buttonStyle(NaradaActionStyle(kind: .ghost))

                        if confirm == .approve {
                            Button("Confirm Approve") {
                                executeResolution(approve: true)
                            }
                            .buttonStyle(NaradaActionStyle(kind: .primary))
                        } else {
                            Button("Confirm Deny") {
                                executeResolution(approve: false)
                            }
                            .buttonStyle(NaradaActionStyle(kind: .destructive))
                        }
                    }
                    .transition(Motion.transition(.state))
                } else {
                    HStack(spacing: 8) {
                        Button {
                            withAnimation(Motion.animation(.state)) {
                                confirmation = .approve
                            }
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "checkmark.shield")
                                    .font(NaradaType.iconChrome)
                                Text("Approve")
                                    .font(NaradaType.chrome)
                            }
                            .padding(.horizontal, 10)
                            .frame(height: 28)
                        }
                        .buttonStyle(NaradaActionStyle(kind: .primary))
                        .help("Approve request (requires confirmation)")

                        Button {
                            withAnimation(Motion.animation(.state)) {
                                confirmation = .deny
                            }
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "xmark.shield")
                                    .font(NaradaType.iconChrome)
                                Text("Deny")
                                    .font(NaradaType.chrome)
                            }
                            .padding(.horizontal, 10)
                            .frame(height: 28)
                        }
                        .buttonStyle(NaradaActionStyle(kind: .secondary))
                        .help("Deny request (requires confirmation)")
                    }
                }
            }

            if let diff = approval.diff, !diff.isEmpty {
                DiffPreviewView(diff: diff)
            }
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: NaradaTheme.radiusCard, style: .continuous)
                .fill(NaradaTheme.canvasCard)
        )
        .overlay(
            RoundedRectangle(cornerRadius: NaradaTheme.radiusCard, style: .continuous)
                .stroke(NaradaTheme.hairline, lineWidth: 1)
        )
        .padding(.horizontal, 16)
    }

    private func executeResolution(approve: Bool) {
        withAnimation(Motion.animation(.state)) {
            isSubmitting = true
        }
        Task {
            hubStore.resolveApproval(id: approval.id, approve: approve)
            try? await Task.sleep(nanoseconds: 300_000_000)
            await MainActor.run {
                withAnimation(Motion.animation(.state)) {
                    isSubmitting = false
                    confirmation = nil
                }
            }
        }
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
                    .font(NaradaType.body)
                    .foregroundStyle(NaradaTheme.ink)
                    .lineLimit(2)
                HStack(spacing: 6) {
                    Text(issue.severity.capitalized)
                        .font(NaradaType.meta)
                        .foregroundStyle(NaradaTheme.muted)
                    Text("·")
                        .foregroundStyle(NaradaTheme.muted)
                    Text(issue.status.capitalized)
                        .font(NaradaType.meta)
                        .foregroundStyle(NaradaTheme.muted)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .help(issue.evidence ?? "")
    }

    private func color(for severity: String) -> Color {
        switch severity {
        case "error": return NaradaTheme.danger
        case "warn": return NaradaTheme.accentSunset
        default: return NaradaTheme.muted
        }
    }
}

struct AttentionAllClearView: View {
    let lastActivity: String?
    let onViewActivity: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "checkmark.circle.fill")
                    .font(NaradaType.iconChrome)
                    .foregroundStyle(NaradaTheme.success)

                Text(lastActivity != nil ? "All clear. Last activity \(lastActivity!)." : "All clear.")
                    .font(NaradaType.body)
                    .foregroundStyle(NaradaTheme.muted)
            }

            Button {
                onViewActivity()
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "waveform.path.ecg")
                        .font(NaradaType.iconChrome)
                    Text("View Activity")
                        .font(NaradaType.chrome)
                }
                .padding(.horizontal, 12)
                .frame(height: 28)
            }
            .buttonStyle(NaradaActionStyle(kind: .secondary))
            .padding(.top, 2)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .transition(Motion.transition(.state))
    }
}

struct AttentionTab: View {
    @ObservedObject var hubStore: HubStore
    @State private var showInfoIssues: Bool = false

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
        let actionable = hubStore.issues.filter { $0.status == "open" && $0.severity != "info" }
        let info = hubStore.issues.filter { $0.status == "open" && $0.severity == "info" }

        if pending.isEmpty && actionable.isEmpty {
            VStack(spacing: 0) {
                AttentionAllClearView(lastActivity: lastActivityText) {
                    withAnimation(Motion.animation(.state)) {
                        hubStore.selectedTab = .activity
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)

                if !info.isEmpty {
                    DisclosureGroup(isExpanded: $showInfoIssues) {
                        ScrollView {
                            VStack(alignment: .leading, spacing: 6) {
                                ForEach(info) { issue in
                                    IssueRow(issue: issue)
                                }
                            }
                            .padding(.vertical, 4)
                        }
                        .frame(maxHeight: 120)
                    } label: {
                        Text("Info (\(info.count))")
                            .font(NaradaType.section)
                            .foregroundStyle(NaradaTheme.muted)
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 12)
                }
            }
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    // 1. Pending Human Approvals
                    if !pending.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("Approvals")
                                .font(NaradaType.section)
                                .foregroundStyle(NaradaTheme.muted)
                                .accessibilityAddTraits(.isHeader)
                                .padding(.horizontal, 16)

                            ForEach(pending) { approval in
                                ApprovalCard(approval: approval, hubStore: hubStore)
                            }
                        }
                    }

                    if !pending.isEmpty && !actionable.isEmpty {
                        Divider()
                            .padding(.horizontal, 16)
                    }

                    // 2. Open Issues (warn/error only)
                    if !actionable.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("Issues")
                                .font(NaradaType.section)
                                .foregroundStyle(NaradaTheme.muted)
                                .accessibilityAddTraits(.isHeader)
                                .padding(.horizontal, 16)

                            ForEach(actionable) { issue in
                                IssueRow(issue: issue)
                            }
                        }
                    }

                    // 3. Info issues (collapsed)
                    if !info.isEmpty {
                        DisclosureGroup(isExpanded: $showInfoIssues) {
                            VStack(alignment: .leading, spacing: 8) {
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
                        .padding(.horizontal, 16)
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
                            severityIcon(for: issue.severity)
                                .padding(.top, 3)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(issue.title)
                                    .font(NaradaType.body)
                                    .foregroundStyle(NaradaTheme.ink)
                                    .lineLimit(2)
                                Text("\(issue.severity.capitalized) · \(issue.status.capitalized)")
                                    .font(NaradaType.meta)
                                    .foregroundStyle(NaradaTheme.muted)
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 6)
                        .accessibilityElement(children: .combine)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func severityIcon(for severity: String) -> some View {
        switch severity {
        case "error":
            Image(systemName: "exclamationmark.circle.fill")
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(NaradaTheme.danger)
                .accessibilityLabel("Severity: Error")
        case "warn":
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(NaradaTheme.accentSunset)
                .accessibilityLabel("Severity: Warning")
        default:
            Image(systemName: "info.circle.fill")
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(NaradaTheme.muted)
                .accessibilityLabel("Severity: Info")
        }
    }

    private func color(for severity: String) -> Color {
        switch severity {
        case "error": return NaradaTheme.danger
        case "warn": return NaradaTheme.accentSunset
        default: return NaradaTheme.muted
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
            AttentionAllClearView(lastActivity: lastActivityText) {
                withAnimation(Motion.animation(.state)) {
                    hubStore.selectedTab = .activity
                }
            }
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 8) {
                    ForEach(hubStore.approvals) { approval in
                        ApprovalCard(approval: approval, hubStore: hubStore)
                    }
                }
                .padding(.vertical, 8)
            }
        }
    }
}
