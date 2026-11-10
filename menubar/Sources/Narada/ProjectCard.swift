import SwiftUI

struct ProjectCard: View {
    @Environment(\.colorScheme) private var colorScheme
    let project: ProjectItem
    @ObservedObject var store: ProjectStore
    @FocusState private var isFocused: Bool

    private var hovered: Bool { store.hoveredProjectId == project.id }
    private var needsAttention: Bool { store.needsAttentionEffective(project) }

    private var primaryAction: CardPrimaryAction {
        CardActionStateMachine.resolve(
            project: project,
            pendingApprovalId: store.pendingApprovalId(for: project),
            isExecutorRunning: store.isExecutorRunning(for: project)
        )
    }

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            Rectangle()
                .fill(needsAttention ? project.railColor : Color.clear)
                .frame(width: 3)
                .animation(Motion.animation(.state), value: needsAttention)

            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top, spacing: 10) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(project.name)
                            .font(.system(size: 14, weight: .semibold))
                            .tracking(-0.2)
                            .lineLimit(1)
                            .truncationMode(.tail)
                        Text(project.activeFocus)
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 8)
                    StatusBadge(status: project.status, attention: needsAttention)
                }

                HStack(spacing: 0) {
                    Text(project.lastAgent)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Text("  ·  ")
                    Text(relativeStamp(project.lastUpdated))
                        .monospacedDigit()
                    if let target = project.handoffTarget, !target.isEmpty {
                        Text("  ·  ")
                        Text("→ \(target)")
                            .foregroundStyle(colorScheme == .dark ? NaradaTheme.accentInkDark : NaradaTheme.accentInk)
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                    if project.staleHandoff {
                        Text("  ·  ")
                        Text("Stale")
                            .foregroundStyle(colorScheme == .dark ? NaradaTheme.planningInkDark : NaradaTheme.planningInk)
                            .fontWeight(.semibold)
                    }
                    Spacer(minLength: 0)
                }
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.secondary)

                if store.isExecutorRunning(for: project) {
                    streamingActivityBanner
                }

                ActionButtonGroup(
                    project: project,
                    primaryAction: primaryAction,
                    store: store
                )
            }
            .padding(.leading, 12)
            .padding(.trailing, NaradaTheme.spaceMd)
            .padding(.vertical, NaradaTheme.spaceMd)
        }
        .background(hovered || isFocused ? NaradaTheme.accent.opacity(0.06) : Color.clear)
        .overlay(
            Rectangle()
                .stroke(isFocused ? NaradaTheme.accent : Color.clear, lineWidth: 2)
        )
        .focusable()
        .focused($isFocused)
        .onKeyPress(.return) {
            guard isFocused else { return .ignored }
            store.openHub(focusOn: project)
            return .handled
        }
        .onHover { hovering in
            if hovering {
                store.hoveredProjectId = project.id
            } else if store.hoveredProjectId == project.id {
                store.hoveredProjectId = nil
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(cardAccessibilityLabel)
        .animation(Motion.animation(.micro), value: isFocused)
        .animation(Motion.animation(.micro), value: hovered)
    }

    private var cardAccessibilityLabel: String {
        var label = "\(project.name), \(project.status.label)"
        if store.isExecutorRunning(for: project) {
            let act = store.executorActivities[project.name] ?? "Supervisor running"
            label += ", running supervisor: \(act)"
        }
        if project.staleHandoff {
            label += ", stale handoff"
        }
        if needsAttention {
            label += ", needs attention"
        }
        return label
    }

    private var streamingActivityBanner: some View {
        StreamingActivityBanner(
            projectName: project.name,
            activityText: store.executorActivities[project.name] ?? "Supervisor running…",
            startTime: store.executorStartTimes[project.name]
        ) {
            store.openHub(focusOn: project, tab: .activity)
        }
    }
}

struct StreamingPulseDot: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isPulsing = false

    var body: some View {
        ZStack {
            Circle()
                .fill(NaradaTheme.accent.opacity(isPulsing ? 0.35 : 0.12))
                .frame(width: 14, height: 14)
                .scaleEffect(isPulsing ? 1.4 : 0.8)
                .blur(radius: isPulsing ? 1.5 : 0)

            Circle()
                .fill(NaradaTheme.accent)
                .frame(width: 6, height: 6)
        }
        .frame(width: 14, height: 14)
        .onAppear {
            updatePulsing(reduce: reduceMotion)
        }
        .onChange(of: reduceMotion) { _, newValue in
            updatePulsing(reduce: newValue)
        }
    }

    private func updatePulsing(reduce: Bool) {
        if reduce {
            withAnimation(.default) {
                isPulsing = false
            }
        } else {
            withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) {
                isPulsing = true
            }
        }
    }
}

func formatElapsedTag(_ seconds: Int) -> String {
    let s = max(0, seconds)
    if s < 60 {
        return "+\(s)s"
    } else {
        let mins = s / 60
        let secs = s % 60
        return String(format: "%02d:%02d", mins, secs)
    }
}

struct StreamingActivityBanner: View {
    @Environment(\.colorScheme) private var colorScheme
    let projectName: String
    let activityText: String
    let startTime: Date?
    let onTap: () -> Void

    @State private var isHovered = false

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1.0)) { timeline in
            let start = startTime ?? timeline.date
            let elapsedSecs = Int(max(0, timeline.date.timeIntervalSince(start)))
            let elapsedTag = formatElapsedTag(elapsedSecs)

            HStack(spacing: 8) {
                StreamingPulseDot()

                Text(activityText)
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                    .foregroundStyle(colorScheme == .dark ? NaradaTheme.accentInkDark : NaradaTheme.accentInk)
                    .lineLimit(1)
                    .truncationMode(.tail)

                Spacer(minLength: 4)

                Text(elapsedTag)
                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                    .foregroundStyle(colorScheme == .dark ? NaradaTheme.accentInkDark : NaradaTheme.accentInk)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1.5)
                    .background(
                        Capsule()
                            .fill(NaradaTheme.accent.opacity(isHovered ? 0.20 : 0.12))
                    )

                Image(systemName: "chevron.right")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(NaradaTheme.accent.opacity(isHovered ? 0.9 : 0.4))
                    .offset(x: isHovered ? 1.5 : 0)
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: NaradaTheme.radiusSm, style: .continuous)
                    .fill(NaradaTheme.accent.opacity(isHovered ? 0.14 : 0.08))
            )
            .overlay(
                RoundedRectangle(cornerRadius: NaradaTheme.radiusSm, style: .continuous)
                    .stroke(
                        NaradaTheme.accent.opacity(isHovered ? 0.40 : 0.14),
                        lineWidth: 1
                    )
            )
            .contentShape(Rectangle())
            .onHover { hovering in
                isHovered = hovering
            }
            .onTapGesture {
                onTap()
            }
            .help("Click to view live stream in Hub Timeline")
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Activity: \(activityText), elapsed: \(elapsedTag)")
            .animation(Motion.animation(.micro), value: isHovered)
            .transition(Motion.transition(.state))
        }
    }
}

struct ActionButtonGroup: View {
    let project: ProjectItem
    let primaryAction: CardPrimaryAction
    @ObservedObject var store: ProjectStore

    private var copiedContext: Bool {
        store.copiedFeedbackId == "context-\(project.id)"
    }
    private var copiedHandoff: Bool {
        store.copiedFeedbackId == "handoff-\(project.id)"
    }

    var body: some View {
        HStack(spacing: NaradaTheme.spaceSm) {
            actionControls

            Spacer(minLength: 0)

            moreActionsMenu
        }
        .animation(Motion.animation(.state), value: primaryAction)
    }

    @ViewBuilder
    private var actionControls: some View {
        switch primaryAction {
        case .approveDeny(let approvalId):
            ActionButton(
                title: "Approve",
                systemName: "checkmark.shield",
                kind: .primary
            ) {
                store.resolveApproval(id: approvalId, approve: true)
            }
            .help("Approve pending permission request")

            ActionButton(
                title: "Deny",
                systemName: "xmark.shield",
                kind: .secondary
            ) {
                store.resolveApproval(id: approvalId, approve: false)
            }
            .help("Deny pending permission request")

            ActionButton(
                title: "Open",
                systemName: "checkmark.seal",
                kind: .secondary
            ) {
                store.openHub(focusOn: project, tab: .attention)
            }
            .help("Inspect approval in Hub")

        case .openIssue:
            ActionButton(
                title: "Open",
                systemName: "exclamationmark.bubble",
                kind: .primary
            ) {
                store.openHub(focusOn: project, tab: .attention)
            }
            .help("Open Hub focused on \(project.name) issues")

            ActionButton(
                title: copiedContext ? "Copied" : "Copy context",
                systemName: copiedContext ? "checkmark" : "doc.on.doc",
                kind: .secondary
            ) {
                store.copyContext(for: project)
            }
            .help("Copy context to clipboard (manual fallback)")

        case .dispatch:
            ActionButton(
                title: "Dispatch",
                systemName: "play.fill",
                kind: .primary
            ) {
                store.dispatch(project: project, executor: project.handoffTarget)
            }
            .help("Dispatch the next supervisor cycle for \(project.name)")

            ActionButton(
                title: copiedContext ? "Copied" : "Copy context",
                systemName: copiedContext ? "checkmark" : "doc.on.doc",
                kind: .secondary
            ) {
                store.copyContext(for: project)
            }
            .help("Copy context to clipboard (manual fallback)")

        case .watch:
            ActionButton(
                title: "Watch",
                systemName: "waveform.path.ecg",
                kind: .primary
            ) {
                store.openHub(focusOn: project, tab: .activity)
            }
            .help("Watch live activity in Hub")

            ActionButton(
                title: "Stop",
                systemName: "stop.fill",
                kind: .destructive
            ) {
                store.stopExecutor(for: project)
            }
            .help("Stop running executor")

        case .open:
            ActionButton(
                title: "Open",
                systemName: "macwindow",
                kind: .primary
            ) {
                store.openHub(focusOn: project)
            }
            .help("Open \(project.name) in the Narada Hub")
        }
    }

    private var moreActionsMenu: some View {
        Menu {
            Menu("Handoff to...") {
                ForEach(DispatchExecutor.allCases) { choice in
                    Button(choice.label) {
                        store.recordHandoff(for: project, toAgent: choice.rawValue)
                        store.dispatch(project: project, executor: choice.rawValue)
                    }
                }
            }
            Divider()
            Button(copiedHandoff ? "Copied handoff" : "Copy handoff") {
                store.copyHandoff(for: project)
            }
            Button(copiedContext ? "Copied context" : "Copy context") {
                store.copyContext(for: project)
            }
            Divider()
            Button("Open project folder") {
                store.openProjectFolder(project)
            }
            if NaradaPaths.isObsidianConfigured {
                Button("Open in Obsidian") {
                    store.openProjectInObsidian(project)
                }
            }
            Divider()
            Button("Archive \(project.name)…", role: .destructive) {
                store.pendingArchive = project
            }
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 12, weight: .semibold))
                .frame(width: NaradaTheme.iconSlot, height: NaradaTheme.iconSlot)
                .padding(7)
                .background(
                    RoundedRectangle(cornerRadius: NaradaTheme.radiusMd, style: .continuous)
                        .fill(Color.primary.opacity(0.06))
                )
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .help("More actions for \(project.name)")
        .accessibilityLabel("More actions for \(project.name)")
    }
}
