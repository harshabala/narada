import SwiftUI

struct ProjectCard: View {
    @Environment(\.colorScheme) private var colorScheme
    let project: ProjectItem
    @ObservedObject var store: ProjectStore
    @FocusState private var isFocused: Bool
    @FocusState private var isHandoffFocused: Bool
    @FocusState private var isOpenFocused: Bool

    private var hovered: Bool { store.hoveredProjectId == project.id }
    private var copiedContext: Bool { store.copiedFeedbackId == "context-\(project.id)" }
    private var copiedHandoff: Bool { store.copiedFeedbackId == "handoff-\(project.id)" }
    private var needsAttention: Bool { store.needsAttentionEffective(project) }

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            Rectangle()
                .fill(needsAttention ? project.railColor : Color.clear)
                .frame(width: 3)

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

                HStack(spacing: NaradaTheme.spaceSm) {
                    ActionButton(
                        title: copiedContext ? "Copied" : "Copy context",
                        systemName: copiedContext ? "checkmark" : "doc.on.doc",
                        kind: .primary
                    ) {
                        store.copyContext(for: project)
                    }
                    .help("Copy this project's context to the clipboard. Press Return to open the Hub instead.")

                    Button(action: { store.copyHandoff(for: project) }) {
                        Text(copiedHandoff ? "Copied" : "Handoff")
                            .font(.system(size: 12, weight: .medium))
                            .padding(.horizontal, NaradaTheme.spaceSm)
                            .frame(height: NaradaTheme.buttonHeight)
                            .contentShape(Rectangle())
                            .overlay(
                                RoundedRectangle(cornerRadius: NaradaTheme.radiusMd, style: .continuous)
                                    .stroke(isHandoffFocused ? NaradaTheme.accent : Color.clear, lineWidth: 2)
                            )
                    }
                    .buttonStyle(.plain)
                    .focusable()
                    .focused($isHandoffFocused)
                    .help("Copy the live handoff")

                    Button(action: { store.openProjectInObsidian(project) }) {
                        HStack(spacing: 6) {
                            ObsidianShard()
                            Text("Open")
                                .font(.system(size: 12, weight: .medium))
                        }
                        .padding(.horizontal, NaradaTheme.spaceSm)
                        .frame(height: NaradaTheme.buttonHeight)
                        .contentShape(Rectangle())
                        .overlay(
                            RoundedRectangle(cornerRadius: NaradaTheme.radiusMd, style: .continuous)
                                .stroke(isOpenFocused ? NaradaTheme.accent : Color.clear, lineWidth: 2)
                        )
                    }
                    .buttonStyle(.plain)
                    .focusable()
                    .focused($isOpenFocused)
                    .help("Opens this project’s dashboard in Obsidian")

                    Spacer(minLength: 0)

                    IconButton(systemName: "ellipsis", help: "Archive \(project.name)") {
                        store.pendingArchive = project
                    }
                }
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
        .accessibilityLabel(project.staleHandoff ? "\(project.name), \(project.status.label), stale handoff" : "\(project.name), \(project.status.label)")
        .animation(.easeInOut(duration: 0.1), value: isFocused)
    }
}
