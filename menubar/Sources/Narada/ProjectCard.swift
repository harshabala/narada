import SwiftUI

struct ProjectCard: View {
    @Environment(\.colorScheme) private var colorScheme
    let project: ProjectItem
    @ObservedObject var store: ProjectStore
    @FocusState private var isFocused: Bool
    @State private var isHovered = false

    private var hovered: Bool { isHovered }
    private var needsAttention: Bool { store.needsAttentionEffective(project) }

    private var primaryAction: CardPrimaryAction {
        CardActionStateMachine.resolve(
            project: project,
            pendingApprovalId: store.pendingApprovalId(for: project),
            isExecutorRunning: store.isExecutorRunning(for: project)
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // Top row: Monospace eyebrow + Status pill
            HStack(alignment: .center, spacing: 8) {
                Text("PROJECT  ·  \(relativeStamp(project.lastUpdated).uppercased())")
                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                    .monospacedDigit()
                    .tracking(1.4)
                    .foregroundStyle(NaradaTheme.muted)
                    .lineLimit(1)

                Spacer(minLength: 6)

                StatusBadge(status: project.status, attention: needsAttention)
            }

            // Title: Crisp #FFFFFF 14pt medium with subtle negative tracking
            Text(project.name)
                .font(.system(size: 14, weight: .medium))
                .tracking(-0.2)
                .foregroundStyle(NaradaTheme.ink)
                .lineLimit(1)
                .truncationMode(.tail)

            // Description: #DADBDF 12pt
            if !project.activeFocus.isEmpty {
                Text(project.activeFocus)
                    .font(.system(size: 12))
                    .foregroundStyle(NaradaTheme.body)
                    .lineLimit(2)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
            }

            // Meta row: last agent, handoff target, stale indicator
            HStack(spacing: 6) {
                Text(project.lastAgent)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(NaradaTheme.muted)
                    .lineLimit(1)

                if let target = project.handoffTarget, !target.isEmpty {
                    Text("→")
                        .font(.system(size: 11))
                        .foregroundStyle(NaradaTheme.muted)
                    Text(target)
                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                        .foregroundStyle(NaradaTheme.accentDusk)
                        .lineLimit(1)
                }

                if project.staleHandoff {
                    Text("·")
                        .foregroundStyle(NaradaTheme.muted)
                    Text("STALE")
                        .font(.system(size: 9, weight: .bold, design: .monospaced))
                        .tracking(1.0)
                        .foregroundStyle(NaradaTheme.accentSunset)
                }

                Spacer(minLength: 0)
            }

            if store.isExecutorRunning(for: project) {
                streamingActivityBanner
            }

            // Bottom row: Pill action buttons
            ActionButtonGroup(
                project: project,
                primaryAction: primaryAction,
                store: store
            )
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(hovered ? NaradaTheme.canvasSoft : NaradaTheme.canvasCard)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(
                    needsAttention
                        ? NaradaTheme.accentSunset.opacity(0.65)
                        : (isFocused ? Color.white.opacity(0.6) : (hovered ? Color.white.opacity(0.35) : NaradaTheme.hairline)),
                    lineWidth: 1
                )
        )
        .scaleEffect(hovered ? 1.005 : 1.0)
        .focusable()
        .focused($isFocused)
        .onKeyPress(.return) {
            guard isFocused else { return .ignored }
            store.openHub(focusOn: project)
            return .handled
        }
        .onHover { hovering in
            isHovered = hovering
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(cardAccessibilityLabel)
        .animation(.spring(response: 0.32, dampingFraction: 0.86), value: isFocused)
        .animation(.easeOut(duration: 0.1), value: hovered)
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
                .fill(NaradaTheme.accentSunset.opacity(isPulsing ? 0.35 : 0.12))
                .frame(width: 14, height: 14)
                .scaleEffect(isPulsing ? 1.4 : 0.8)
                .blur(radius: isPulsing ? 1.5 : 0)

            Circle()
                .fill(NaradaTheme.accentSunset)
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
                    .foregroundStyle(NaradaTheme.body)
                    .lineLimit(1)
                    .truncationMode(.tail)

                Spacer(minLength: 4)

                Text(elapsedTag)
                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                    .foregroundStyle(NaradaTheme.accentSunset)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 1.5)
                    .background(
                        Capsule()
                            .fill(NaradaTheme.accentSunset.opacity(isHovered ? 0.22 : 0.14))
                    )

                Image(systemName: "chevron.right")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(NaradaTheme.accentSunset.opacity(isHovered ? 0.9 : 0.5))
                    .offset(x: isHovered ? 1.5 : 0)
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(NaradaTheme.canvasSoft)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .stroke(
                        NaradaTheme.hairline,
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
            .help("Click to view live stream in Hub")
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Activity: \(activityText), elapsed: \(elapsedTag)")
            .animation(.spring(response: 0.32, dampingFraction: 0.86), value: isHovered)
            .transition(Motion.transition(.state))
        }
    }
}

struct ActionButtonGroup: View {
    let project: ProjectItem
    let primaryAction: CardPrimaryAction
    @ObservedObject var store: ProjectStore

    @State private var dispatchRippleScale: CGFloat = 0.6
    @State private var dispatchRippleOpacity: Double = 0
    @State private var dispatchRippleID: Int = 0

    private var copiedContext: Bool {
        store.copiedFeedbackId == "context-\(project.id)"
    }
    private var copiedHandoff: Bool {
        store.copiedFeedbackId == "handoff-\(project.id)"
    }

    var body: some View {
        HStack(spacing: 8) {
            actionControls

            Spacer(minLength: 0)

            moreActionsMenu
        }
        .animation(.spring(response: 0.32, dampingFraction: 0.86), value: primaryAction)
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
                title: "Inspect",
                systemName: "checkmark.seal",
                kind: .secondary
            ) {
                store.openHub(focusOn: project, tab: .attention)
            }
            .help("Inspect approval in Hub")

        case .openIssue:
            ActionButton(
                title: "Open issues",
                systemName: "exclamationmark.bubble",
                kind: .secondary
            ) {
                store.openHub(focusOn: project, tab: .attention)
            }
            .help("Open Hub focused on \(project.name) issues")

            ActionButton(
                title: copiedContext ? "Copied" : "Copy context",
                systemName: copiedContext ? "checkmark.circle.fill" : "doc.on.doc.fill",
                kind: .secondary
            ) {
                store.copyContext(for: project)
            }
            .help("Copy context to clipboard (manual fallback)")

        case .dispatch:
            ActionButton(
                title: "Dispatch",
                systemName: "play.fill",
                kind: .secondary
            ) {
                if !Motion.reduce {
                    dispatchRippleID += 1
                    dispatchRippleScale = 0.6
                    dispatchRippleOpacity = 0.6
                    withAnimation(.easeOut(duration: 0.45)) {
                        dispatchRippleScale = 1.6
                        dispatchRippleOpacity = 0
                    }
                }
                store.dispatch(project: project, executor: project.handoffTarget)
            }
            .overlay(
                Group {
                    if !Motion.reduce {
                        Capsule()
                            .stroke(NaradaTheme.accentSunset.opacity(dispatchRippleOpacity), lineWidth: 1.5)
                            .scaleEffect(dispatchRippleScale)
                            .id(dispatchRippleID)
                    }
                }
            )
            .help("Dispatch the next supervisor cycle for \(project.name)")

            ActionButton(
                title: copiedContext ? "Copied" : "Copy context",
                systemName: copiedContext ? "checkmark.circle.fill" : "doc.on.doc.fill",
                kind: .secondary
            ) {
                store.copyContext(for: project)
            }
            .help("Copy context to clipboard (manual fallback)")

        case .watch:
            ActionButton(
                title: "Watch",
                systemName: "waveform.path.ecg",
                kind: .secondary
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
                title: "Open Hub",
                systemName: "macwindow",
                kind: .secondary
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
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(NaradaTheme.body)
                .frame(width: 26, height: 26)
                .background(
                    Circle()
                        .fill(NaradaTheme.canvasSoft)
                )
                .overlay(
                    Circle()
                        .stroke(NaradaTheme.hairline, lineWidth: 1)
                )
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .help("More actions for \(project.name)")
        .accessibilityLabel("More actions for \(project.name)")
    }
}
