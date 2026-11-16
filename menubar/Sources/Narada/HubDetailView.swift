import AppKit
import SwiftUI

struct HubDetail: View {
    @ObservedObject var projectStore: ProjectStore
    @ObservedObject var hubStore: HubStore
    @ObservedObject var eventStream: HubStreamBridge
    @State private var isShowingArchiveAlert = false

    private var currentProject: ProjectItem? {
        guard let name = hubStore.selectedProject else { return nil }
        return projectStore.projects.first { $0.name.caseInsensitiveCompare(name) == .orderedSame }
    }

    private var projectionIssue: IssueDTO? {
        hubStore.issues.first(where: { $0.status == "open" && ($0.title.contains("Projection") || $0.title.contains("cannot write iCloud")) })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Header: Project title cleanly truncated if long, layoutPriority(1) on ConnectionPill
            HStack(alignment: .center, spacing: 10) {
                Text(hubStore.selectedProject ?? "No project selected")
                    .font(NaradaType.windowTitle)
                    .tracking(NaradaType.windowTitleTracking)
                    .foregroundStyle(NaradaTheme.ink)
                    .lineLimit(1)
                    .truncationMode(.tail)

                if let project = currentProject {
                    Menu {
                        Button("Copy Context") {
                            projectStore.copyContext(for: project)
                        }
                        Button("Copy Handoff") {
                            projectStore.copyHandoff(for: project)
                        }
                        Button("Reveal in Finder") {
                            projectStore.openProjectFolder(project)
                        }
                        if projectStore.enableObsidianIntegration && NaradaPaths.isObsidianConfigured {
                            Button("Open in Obsidian") {
                                projectStore.openProjectInObsidian(project)
                            }
                        }
                        Divider()
                        Button("Archive Project…", role: .destructive) {
                            isShowingArchiveAlert = true
                        }
                    } label: {
                        Image(systemName: "ellipsis")
                            .font(NaradaType.iconChrome)
                            .foregroundStyle(NaradaTheme.muted)
                            .frame(width: 28, height: 28)
                            .contentShape(Rectangle())
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                    .help("Project options")
                    .accessibilityLabel("Project options")
                }

                Spacer(minLength: 8)

                TimelineView(.periodic(from: .now, by: 1.0)) { timeline in
                    ConnectionPill(status: eventStream.status(at: timeline.date)) {
                        Task {
                            await projectStore.startBridge()
                            await hubStore.refreshAll()
                        }
                    }
                }
                .layoutPriority(1)
            }
            .padding(.horizontal, 16)
            .padding(.top, 14)
            .padding(.bottom, 6)
            .alert("Archive '\(hubStore.selectedProject ?? "")'?", isPresented: $isShowingArchiveAlert) {
                Button("Archive Project", role: .destructive) {
                    if let project = currentProject {
                        projectStore.archive(project)
                        hubStore.selectNext(projects: projectStore.projects)
                    }
                }
                Button("Cancel", role: .cancel) { }
            } message: {
                Text("Archiving will remove this project from your active sidebar. Its events and handoff history remain intact in the Narada store.")
            }

            // Projection issue banner (e.g. iCloud sync issue)
            if let projectionIssue = projectionIssue {
                HStack(alignment: .center, spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(NaradaType.iconChrome)
                        .foregroundStyle(NaradaTheme.accentSunset)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(projectionIssue.title)
                            .font(NaradaType.section)
                            .foregroundStyle(NaradaTheme.ink)
                            .lineLimit(1)
                        if let ev = projectionIssue.evidence, !ev.isEmpty {
                            Text(ev)
                                .font(NaradaType.meta)
                                .foregroundStyle(NaradaTheme.muted)
                                .lineLimit(1)
                        }
                    }
                    Spacer(minLength: 4)
                    Button("View Issues") {
                        withAnimation(Motion.animation(.state)) {
                            hubStore.selectedTab = .attention
                        }
                    }
                    .buttonStyle(NaradaActionStyle(kind: .secondary))
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(
                    RoundedRectangle(cornerRadius: NaradaTheme.radiusMd, style: .continuous)
                        .fill(NaradaTheme.accentSunset.opacity(0.12))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: NaradaTheme.radiusMd, style: .continuous)
                        .stroke(NaradaTheme.accentSunset.opacity(0.35), lineWidth: 1)
                )
                .padding(.horizontal, 16)
                .padding(.bottom, 6)
                .transition(.opacity.combined(with: .move(edge: .top)))
                .animation(Motion.animation(.state), value: projectionIssue.id)
            }

            // Inline error banner: Never wipe the entire workspace with "Bridge Down" for a localized error
            if let error = hubStore.lastError {
                HStack(alignment: .center, spacing: 8) {
                    Image(systemName: "exclamationmark.circle.fill")
                        .font(NaradaType.iconChrome)
                        .foregroundStyle(NaradaTheme.danger)

                    Text(error)
                        .font(NaradaType.meta)
                        .foregroundStyle(NaradaTheme.ink)
                        .lineLimit(2)

                    Spacer(minLength: 8)

                    Button("Retry") {
                        if hubStore.lastErrorIsAuth {
                            _ = hubStore.client.currentToken(forceReload: true)
                            Task { await hubStore.refreshAll() }
                        } else {
                            Task {
                                await projectStore.startBridge()
                                await hubStore.refreshAll()
                            }
                        }
                    }
                    .buttonStyle(NaradaActionStyle(kind: .secondary))

                    Button {
                        withAnimation(Motion.animation(.state)) {
                            hubStore.lastError = nil
                        }
                    } label: {
                        Image(systemName: "xmark")
                            .font(NaradaType.iconChrome)
                            .foregroundStyle(NaradaTheme.muted)
                            .frame(width: 28, height: 28)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Dismiss error")
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(
                    RoundedRectangle(cornerRadius: NaradaTheme.radiusMd, style: .continuous)
                        .fill(NaradaTheme.danger.opacity(0.12))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: NaradaTheme.radiusMd, style: .continuous)
                        .stroke(NaradaTheme.danger.opacity(0.35), lineWidth: 1)
                )
                .padding(.horizontal, 16)
                .padding(.bottom, 6)
                .transition(.opacity.combined(with: .move(edge: .top)))
                .animation(Motion.animation(.state), value: hubStore.lastError)
            }

            // Segmented tab switcher between Activity and Attention
            HubTabBar(selectedTab: $hubStore.selectedTab, hubStore: hubStore)

            Rectangle()
                .fill(NaradaTheme.adaptiveHairline)
                .frame(height: 1)
                .offset(y: -1)

            Group {
                if hubStore.isLoading && hubStore.tasks.isEmpty && hubStore.events.isEmpty {
                    StateView(state: .loadingSkeleton)
                } else {
                    switch hubStore.selectedTab {
                    case .activity:
                        ActivityTab(hubStore: hubStore, projectStore: projectStore)
                    case .attention:
                        AttentionTab(hubStore: hubStore)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .animation(Motion.animation(.state), value: hubStore.selectedTab)
            .transition(Motion.transition(.state))
        }
        .animation(Motion.animation(.state), value: projectionIssue != nil)
        .task(id: hubStore.selectedProject) {
            await hubStore.refreshAll()
        }
    }
}

struct ConnectionPill: View {
    let status: HubConnectionStatus
    var onStartBridge: (() -> Void)? = nil

    @ViewBuilder
    private var statusMarker: some View {
        if NaradaTheme.isDifferentiateWithoutColor {
            switch status {
            case .live:
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(status.color)
                    .accessibilityHidden(true)
            case .reconnecting:
                Image(systemName: "arrow.triangle.2.circlepath")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(status.color)
                    .accessibilityHidden(true)
            case .down:
                Image(systemName: "bolt.slash.fill")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(status.color)
                    .accessibilityHidden(true)
            }
        } else {
            Circle()
                .fill(status.color)
                .frame(width: 6, height: 6)
                .accessibilityHidden(true)
        }
    }

    var body: some View {
        HStack(spacing: 6) {
            statusMarker
            Text(status.label)
                .font(NaradaType.meta)
                .foregroundStyle(NaradaTheme.muted)

            if case .down = status, let onStart = onStartBridge {
                Button("Start bridge") {
                    onStart()
                }
                .font(NaradaType.chrome)
                .buttonStyle(NaradaActionStyle(kind: .primary))
            }
        }
        .animation(Motion.animation(.state), value: status)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(status.label)
    }
}
