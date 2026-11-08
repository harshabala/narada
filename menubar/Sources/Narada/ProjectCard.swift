import SwiftUI

struct ProjectCard: View {
    @Environment(\.colorScheme) private var colorScheme
    let project: ProjectItem
    @ObservedObject var store: ProjectStore
    @FocusState private var isFocused: Bool
    @FocusState private var isSecondaryFocused: Bool

    private var hovered: Bool { store.hoveredProjectId == project.id }
    private var copiedContext: Bool { store.copiedFeedbackId == "context-\(project.id)" }
    private var copiedHandoff: Bool { store.copiedFeedbackId == "handoff-\(project.id)" }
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

                HStack(spacing: NaradaTheme.spaceSm) {
                    primaryActionControl
                    secondaryActionControl

                    Spacer(minLength: 0)

                    Menu {
                        Button(copiedContext ? "Copied context" : "Copy context (manual fallback)") {
                            store.copyContext(for: project)
                        }
                        Button(copiedHandoff ? "Copied handoff" : "Copy handoff") {
                            store.copyHandoff(for: project)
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
                }
                .animation(Motion.animation(.state), value: primaryAction)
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
        HStack(spacing: 7) {
            ProgressView()
                .controlSize(.small)
                .scaleEffect(0.7)
                .frame(width: 12, height: 12)

            Text(store.executorActivities[project.name] ?? "Supervisor running…")
                .font(.system(size: 11, weight: .medium, design: .monospaced))
                .foregroundStyle(colorScheme == .dark ? NaradaTheme.accentInkDark : NaradaTheme.accentInk)
                .lineLimit(1)
                .truncationMode(.tail)

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(
            RoundedRectangle(cornerRadius: NaradaTheme.radiusSm, style: .continuous)
                .fill(NaradaTheme.accent.opacity(0.08))
        )
        .contentShape(Rectangle())
        .onTapGesture {
            store.openHub(focusOn: project, tab: .timeline)
        }
        .help("View live stream in Hub")
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Activity: \(store.executorActivities[project.name] ?? "Supervisor running…")")
        .transition(Motion.transition(.state))
    }

    @ViewBuilder
    private var primaryActionControl: some View {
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

        case .openIssue:
            ActionButton(
                title: "Open",
                systemName: "exclamationmark.bubble",
                kind: .primary
            ) {
                store.openHub(focusOn: project, tab: .issues)
            }
            .help("Open Hub focused on \(project.name) issues")

        case .dispatch:
            ActionButton(
                title: "Dispatch",
                systemName: "play.fill",
                kind: .primary
            ) {
                store.dispatch(project: project)
            }
            .help("Dispatch the next supervisor cycle for \(project.name)")

        case .watch:
            ActionButton(
                title: "Watch",
                systemName: "waveform.path.ecg",
                kind: .primary
            ) {
                store.openHub(focusOn: project, tab: .timeline)
            }
            .help("Watch live timeline in Hub")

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

    @ViewBuilder
    private var secondaryActionControl: some View {
        switch primaryAction {
        case .approveDeny:
            secondaryTextButton(title: "Open", help: "Inspect approval in Hub") {
                store.openHub(focusOn: project, tab: .approvals)
            }
        case .openIssue, .dispatch:
            secondaryTextButton(
                title: copiedContext ? "Copied" : "Copy context",
                help: "Copy context to clipboard (manual fallback)"
            ) {
                store.copyContext(for: project)
            }
        case .watch:
            secondaryTextButton(
                title: "Stop",
                help: "Stop running executor",
                isDestructive: true
            ) {
                store.stopExecutor(for: project)
            }
        case .open:
            EmptyView()
        }
    }

    private func secondaryTextButton(
        title: String,
        help: String,
        isDestructive: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(
                    isDestructive
                        ? (colorScheme == .dark ? NaradaTheme.blockedInkDark : NaradaTheme.blockedInk)
                        : Color.primary
                )
                .padding(.horizontal, NaradaTheme.spaceSm)
                .frame(height: NaradaTheme.buttonHeight)
                .contentShape(Rectangle())
                .overlay(
                    RoundedRectangle(cornerRadius: NaradaTheme.radiusMd, style: .continuous)
                        .stroke(isSecondaryFocused ? NaradaTheme.accent : Color.clear, lineWidth: 2)
                )
        }
        .buttonStyle(.plain)
        .focusable()
        .focused($isSecondaryFocused)
        .help(help)
        .animation(Motion.animation(.micro), value: isSecondaryFocused)
    }
}
