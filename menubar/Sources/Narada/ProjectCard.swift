import SwiftUI

struct ProjectCard: View {
    @Environment(\.colorScheme) private var colorScheme
    let project: ProjectItem
    @ObservedObject var store: ProjectStore
    var isHoveredExternal: Bool = false
    var hideLiveText: Bool = false
    @FocusState private var isFocused: Bool
    @State private var isHoveredLocal = false

    private var hovered: Bool { isHoveredExternal || isHoveredLocal }
    private var needsAttention: Bool { store.needsAttentionEffective(project) }
    private var hasPendingApproval: Bool { store.pendingApprovalId(for: project) != nil }
    private var isRunning: Bool { store.isExecutorRunning(for: project) }

    private var primaryAction: CardPrimaryAction {
        CardActionStateMachine.resolve(
            project: project,
            pendingApprovalId: store.pendingApprovalId(for: project),
            isExecutorRunning: isRunning
        )
    }

    private var formattedLastUpdated: String {
        if let date = LeaseFormatter.parse(project.lastUpdated) ?? parseTimestamp(project.lastUpdated) {
            return NaradaTimeFormat.human(date)
        }
        return relativeStamp(project.lastUpdated)
    }

    private var statusDotColor: Color {
        if hasPendingApproval || project.status == .needsReview || project.staleHandoff {
            return NaradaTheme.warning
        }
        if project.status == .blocked {
            return NaradaTheme.danger
        }
        if isRunning || project.status == .inProgress || project.status == .completed {
            return NaradaTheme.success
        }
        return NaradaTheme.muted.opacity(0.6)
    }

    private var strokeColor: Color {
        if isFocused { return NaradaTheme.accent.opacity(0.60) }
        if hasPendingApproval || (needsAttention && project.status != .blocked) {
            return hovered ? NaradaTheme.warning.opacity(0.55) : NaradaTheme.warning.opacity(0.35)
        }
        if project.status == .blocked {
            return hovered ? NaradaTheme.danger.opacity(0.55) : NaradaTheme.danger.opacity(0.32)
        }
        return hovered ? NaradaTheme.adaptiveHairlineStrong : NaradaTheme.adaptiveHairline
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // Top row: status dot + agent · project + trailing Waiting/status badge
            HStack(alignment: .center, spacing: 8) {
                HStack(spacing: 7) {
                    BreathingStatusDot(
                        color: statusDotColor,
                        isLive: isRunning || hasPendingApproval
                    )
                    Text("\(project.lastAgent) · \(project.name)")
                        .font(.system(size: 12.5, weight: .semibold))
                        .tracking(-0.1)
                        .foregroundStyle(NaradaTheme.ink)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }

                Spacer(minLength: 6)

                if hasPendingApproval || project.staleHandoff {
                    Text(hasPendingApproval ? "Waiting · \(formattedLastUpdated)" : "Waiting")
                        .font(.system(size: 11, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(NaradaTheme.warning)
                        .lineLimit(1)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(NaradaTheme.warning.opacity(0.12)))
                        .overlay(Capsule().strokeBorder(NaradaTheme.warning.opacity(0.32), lineWidth: 1))
                        .fixedSize(horizontal: true, vertical: false)
                } else if isRunning {
                    Text("Working")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(NaradaTheme.success)
                        .lineLimit(1)
                } else {
                    StatusBadge(status: project.status, attention: needsAttention)
                }
            }

            // Summary, handoff target & tabular timestamp
            VStack(alignment: .leading, spacing: 4) {
                if !project.activeFocus.isEmpty {
                    Text(project.activeFocus)
                        .font(.system(size: 12, weight: .regular))
                        .foregroundStyle(hasPendingApproval || needsAttention ? NaradaTheme.ink : NaradaTheme.body)
                        .lineLimit(2)
                        .lineSpacing(2)
                        .fixedSize(horizontal: false, vertical: true)
                        .blur(radius: hideLiveText ? 4.5 : 0)
                        .opacity(hideLiveText ? 0.52 : 1)
                }

                HStack(spacing: 6) {
                    if let target = project.handoffTarget, !target.isEmpty {
                        HStack(spacing: 4) {
                            NaradaIcon(.arrowRight, size: 11)
                                .foregroundStyle(NaradaTheme.muted)
                            Text(target)
                                .font(NaradaType.monoSmall)
                                .foregroundStyle(NaradaTheme.accent)
                                .lineLimit(1)
                        }
                    } else {
                        Text(project.status.label)
                            .font(NaradaType.mono)
                            .foregroundStyle(NaradaTheme.muted)
                            .lineLimit(1)
                    }

                    Spacer(minLength: 4)

                    Text(formattedLastUpdated)
                        .font(NaradaType.mono)
                        .monospacedDigit()
                        .foregroundStyle(NaradaTheme.muted)
                        .lineLimit(1)
                }
            }

            if isRunning {
                streamingActivityBanner
                    .blur(radius: hideLiveText ? 3.5 : 0)
                    .opacity(hideLiveText ? 0.6 : 1)
            } else if project.status == .completed {
                GeometryReader { geo in
                    RoundedRectangle(cornerRadius: 2, style: .continuous)
                        .fill(NaradaTheme.canvasSoft)
                        .overlay(alignment: .leading) {
                            RoundedRectangle(cornerRadius: 2, style: .continuous)
                                .fill(NaradaTheme.accent)
                                .frame(width: geo.size.width)
                        }
                }
                .frame(height: 4)
            }

            ActionButtonGroup(
                project: project,
                primaryAction: primaryAction,
                store: store
            )
            .padding(.top, 1)
        }
        .padding(14)
        .naradaSquircle(
            cornerRadius: NaradaTheme.radiusCard,
            fill: hovered ? NaradaTheme.canvasSoft : NaradaTheme.canvasCard,
            strokeColor: strokeColor,
            litTop: true
        )
        .focusable()
        .focused($isFocused)
        .focusEffectDisabled()
        .onKeyPress(.return) {
            guard isFocused else { return .ignored }
            store.openHub(focusOn: project)
            return .handled
        }
        .onHover { isHoveredLocal = $0 }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(cardAccessibilityLabel)
        .animation(Motion.hover, value: isFocused)
        .animation(Motion.hover, value: hovered)
        .animation(Motion.animation(.micro), value: hideLiveText)
    }

    private var cardAccessibilityLabel: String {
        var label = "\(project.name), \(project.status.label)"
        if store.isExecutorRunning(for: project) {
            let act = store.executorActivities[project.name] ?? "Active run"
            label += ", running: \(act)"
        }
        if project.staleHandoff {
            label += ", waiting"
        }
        if needsAttention {
            label += ", needs review"
        }
        return label
    }

    private var streamingActivityBanner: some View {
        StreamingActivityBanner(
            projectName: project.name,
            activityText: store.executorActivities[project.name] ?? "Running next step…",
            startTime: store.executorStartTimes[project.name]
        ) {
            store.openHub(focusOn: project, tab: .activity)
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

            Button(action: onTap) {
                HStack(spacing: 8) {
                    BreathingStatusDot(color: NaradaTheme.accent, isLive: true)

                    Text(activityText)
                        .font(NaradaType.mono)
                        .foregroundStyle(NaradaTheme.body)
                        .lineLimit(1)
                        .truncationMode(.tail)

                    Spacer(minLength: 4)

                    Text(elapsedTag)
                        .font(NaradaType.monoSmall)
                        .monospacedDigit()
                        .foregroundStyle(NaradaTheme.accent)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1.5)
                        .background(
                            RoundedRectangle(cornerRadius: NaradaTheme.radiusSm, style: .continuous)
                                .fill(NaradaTheme.accent.opacity(isHovered ? 0.18 : 0.11))
                        )

                    NaradaIcon(.caretRight, size: 11)
                        .foregroundStyle(NaradaTheme.accent.opacity(isHovered ? 0.95 : 0.65))
                        .offset(x: isHovered ? 1.5 : 0)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .naradaSquircle(
                    cornerRadius: NaradaTheme.radiusChrome,
                    fill: NaradaTheme.canvasSoft,
                    strokeColor: isHovered ? NaradaTheme.accent.opacity(0.45) : NaradaTheme.accentBorder,
                    litTop: false
                )
            }
            .buttonStyle(.plain)
            .onHover { isHovered = $0 }
            .help("Open live activity in Hub")
            .accessibilityLabel("Activity: \(activityText), elapsed: \(elapsedTag)")
            .accessibilityAddTraits(.isButton)
            .animation(Motion.hover, value: isHovered)
            .transition(Motion.transition(.state))
        }
    }
}

struct ActionButtonGroup: View {
    let project: ProjectItem
    let primaryAction: CardPrimaryAction
    @ObservedObject var store: ProjectStore
    @State private var isMoreHovered = false

    private var copiedContext: Bool {
        store.copiedFeedbackId == "context-\(project.id)"
    }
    private var copiedHandoff: Bool {
        store.copiedFeedbackId == "handoff-\(project.id)"
    }

    var body: some View {
        HStack(spacing: 6) {
            actionControls

            Spacer(minLength: 0)

            moreActionsMenu
        }
        .animation(Motion.animation(.state), value: primaryAction)
        .animation(Motion.animation(.state), value: store.copiedFeedbackId)
    }

    @ViewBuilder
    private var actionControls: some View {
        switch primaryAction {
        case .approveDeny(let approvalId):
            ActionButton(title: "Approve", icon: .shieldCheck, kind: .primary) {
                NaradaSound.shared.play(.approve)
                store.resolveApproval(id: approvalId, approve: true)
            }
            .help("Approve pending permission request")

            ActionButton(title: "Deny", icon: .x, kind: .secondary) {
                NaradaSound.shared.play(.deny)
                store.resolveApproval(id: approvalId, approve: false)
            }
            .help("Deny pending permission request")

            ActionButton(title: "Details", icon: .sealCheck, kind: .secondary) {
                store.openHub(focusOn: project, tab: .attention)
            }
            .help("Review details in Hub")

        case .openIssue:
            ActionButton(title: "Details", icon: .warningCircle, kind: .secondary) {
                store.openHub(focusOn: project, tab: .attention)
            }
            .help("Open Hub focused on \(project.name) issues")

            ActionButton(
                title: copiedContext ? "Copied" : "Copy context",
                icon: copiedContext ? .checkCircle : .copy,
                kind: .secondary
            ) {
                NaradaSound.shared.play(.copy)
                store.copyContext(for: project)
            }
            .contentTransition(.opacity)
            .help("Copy context to clipboard")

        case .dispatch:
            ActionButton(title: "Send", icon: .play, kind: .primary) {
                NaradaSound.shared.play(.dispatch)
                store.dispatch(project: project, executor: project.handoffTarget)
            }
            .help("Send the next step for \(project.name)")

            ActionButton(
                title: copiedContext ? "Copied" : "Copy context",
                icon: copiedContext ? .checkCircle : .copy,
                kind: .secondary
            ) {
                NaradaSound.shared.play(.copy)
                store.copyContext(for: project)
            }
            .contentTransition(.opacity)
            .help("Copy context to clipboard")

        case .watch:
            ActionButton(title: "Watch", icon: .pulse, kind: .secondary) {
                store.openHub(focusOn: project, tab: .activity)
            }
            .help("Watch live activity in Hub")

            ActionButton(title: "Stop", icon: .stop, kind: .destructive) {
                NaradaSound.shared.play(.deny)
                store.stopExecutor(for: project)
            }
            .help("Stop the running AI tool")

        case .open:
            ActionButton(title: "Open", icon: .appWindow, kind: .secondary) {
                store.openHub(focusOn: project)
            }
            .help("Open \(project.name) in Narada")
        }
    }

    private var moreActionsMenu: some View {
        Menu {
            Menu("Next step to…") {
                ForEach(DispatchExecutor.activeCases) { choice in
                    Button(choice.label) {
                        store.recordHandoff(for: project, toAgent: choice.rawValue)
                        store.dispatch(project: project, executor: choice.rawValue)
                    }
                }
            }
            Divider()
            Button(copiedHandoff ? "Copied handoff" : "Copy handoff") {
                NaradaSound.shared.play(.copy)
                store.copyHandoff(for: project)
            }
            Button(copiedContext ? "Copied context" : "Copy context") {
                NaradaSound.shared.play(.copy)
                store.copyContext(for: project)
            }
            Divider()
            Button("Open project folder") {
                store.openProjectFolder(project)
            }
            if NaradaPaths.isObsidianConfigured {
                Button("Open notes in Obsidian") {
                    store.openProjectInObsidian(project)
                }
            }
            Divider()
            Button("Archive \(project.name)…", role: .destructive) {
                store.pendingArchive = project
            }
        } label: {
            Image(nsImage: PhosphorCache.nsImage(.dotsThree, size: NaradaIconSize.regular))
                .renderingMode(.template)
                .foregroundStyle(isMoreHovered ? NaradaTheme.ink : NaradaTheme.muted)
                .frame(width: 28, height: 28)
                .background(Circle().fill(isMoreHovered ? NaradaTheme.canvasHover : Color.clear))
                .overlay(
                    Circle().strokeBorder(
                        isMoreHovered ? NaradaTheme.adaptiveHairline : Color.clear,
                        lineWidth: 1
                    )
                )
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .onHover { isMoreHovered = $0 }
        .help("More actions for \(project.name)")
        .accessibilityLabel("More actions for \(project.name)")
        .animation(Motion.hover, value: isMoreHovered)
    }
}
