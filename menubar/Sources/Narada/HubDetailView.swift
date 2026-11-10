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

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: 10) {
                Text(hubStore.selectedProject ?? "No project selected")
                    .font(.system(size: 15, weight: .semibold))
                    .tracking(-0.2)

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
                        Image(systemName: "ellipsis.circle")
                            .font(.system(size: 13))
                            .foregroundStyle(.secondary)
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                    .help("Project options")
                }

                Spacer()

                TimelineView(.periodic(from: .now, by: 1.0)) { timeline in
                    ConnectionPill(status: eventStream.status(at: timeline.date)) {
                        Task {
                            await projectStore.startBridge()
                            await hubStore.refreshAll()
                        }
                    }
                }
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

            if let projectionIssue = hubStore.issues.first(where: { $0.status == "open" && ($0.title.contains("Projection") || $0.title.contains("cannot write iCloud")) }) {
                HStack(alignment: .center, spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(NaradaTheme.planning)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(projectionIssue.title)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(Color.primary)
                            .lineLimit(1)
                        if let ev = projectionIssue.evidence, !ev.isEmpty {
                            Text(ev)
                                .font(.system(size: 10))
                                .foregroundStyle(.secondary)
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
                    RoundedRectangle(cornerRadius: NaradaTheme.radiusMd)
                        .fill(NaradaTheme.planning.opacity(0.12))
                )
                .padding(.horizontal, 16)
                .padding(.bottom, 6)
            }

            HubTabBar(selectedTab: $hubStore.selectedTab, hubStore: hubStore)

            Divider()

            Group {
                if hubStore.isLoading {
                    StateView(state: .loadingSkeleton)
                } else if hubStore.lastError != nil, hubStore.selectedTab != .system {
                    StateView(
                        state: hubStore.lastErrorIsAuth ? .bridgeAuthFailed : .bridgeDown
                    ) {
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
                } else {
                    switch hubStore.selectedTab {
                    case .activity:
                        ActivityTab(hubStore: hubStore, projectStore: projectStore)
                    case .attention:
                        AttentionTab(hubStore: hubStore)
                    case .system:
                        SystemTab(hubStore: hubStore, projectStore: projectStore)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .animation(Motion.animation(.state), value: hubStore.selectedTab)
        }
        .task(id: hubStore.selectedProject) {
            await hubStore.refreshAll()
        }
    }
}

struct ConnectionPill: View {
    @Environment(\.colorScheme) private var colorScheme
    let status: HubConnectionStatus
    var onStartBridge: (() -> Void)? = nil

    var body: some View {
        HStack(spacing: 5) {
            Circle()
                .fill(status.color)
                .frame(width: 6, height: 6)
                .accessibilityHidden(true)
            Text(status.label)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(.secondary)

            if case .down = status, let onStart = onStartBridge {
                Button("Start Bridge") {
                    onStart()
                }
                .font(.system(size: 10, weight: .semibold))
                .buttonStyle(.plain)
                .foregroundStyle(colorScheme == .dark ? NaradaTheme.accentInkDark : NaradaTheme.accentInk)
                .padding(.leading, 2)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(
            RoundedRectangle(cornerRadius: NaradaTheme.radiusSm, style: .continuous)
                .fill(status.color.opacity(0.10))
        )
        .overlay(
            RoundedRectangle(cornerRadius: NaradaTheme.radiusSm, style: .continuous)
                .stroke(status.color.opacity(0.20), lineWidth: 1)
        )
        .animation(Motion.animation(.state), value: status)
    }
}
