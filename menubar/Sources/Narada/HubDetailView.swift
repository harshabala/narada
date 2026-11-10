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
            // Header: Project title (18pt medium, -0.4 tracking) + Options + Connection Pill
            HStack(alignment: .center, spacing: 10) {
                Text(hubStore.selectedProject ?? "No project selected")
                    .font(.system(size: 18, weight: .medium))
                    .tracking(-0.4)
                    .foregroundStyle(NaradaTheme.ink)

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
                            .foregroundStyle(NaradaTheme.muted)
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
            .padding(.bottom, 8)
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
                        .foregroundStyle(NaradaTheme.accentSunset)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(projectionIssue.title)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(NaradaTheme.ink)
                            .lineLimit(1)
                        if let ev = projectionIssue.evidence, !ev.isEmpty {
                            Text(ev)
                                .font(.system(size: 10))
                                .foregroundStyle(NaradaTheme.muted)
                                .lineLimit(1)
                        }
                    }
                    Spacer(minLength: 4)
                    Button("View Issues") {
                        withAnimation(.spring(response: 0.32, dampingFraction: 0.86)) {
                            hubStore.selectedTab = .attention
                        }
                    }
                    .buttonStyle(NaradaActionStyle(kind: .secondary))
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(NaradaTheme.accentSunset.opacity(0.12))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .stroke(NaradaTheme.accentSunset.opacity(0.35), lineWidth: 1)
                )
                .padding(.horizontal, 16)
                .padding(.bottom, 6)
            }

            // Tab Bar: Activity & Attention
            HubTabBar(selectedTab: $hubStore.selectedTab, hubStore: hubStore)

            Rectangle()
                .fill(NaradaTheme.hairline)
                .frame(height: 1)

            Group {
                if hubStore.isLoading {
                    StateView(state: .loadingSkeleton)
                } else if hubStore.lastError != nil {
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
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .animation(.spring(response: 0.32, dampingFraction: 0.86), value: hubStore.selectedTab)
        }
        .task(id: hubStore.selectedProject) {
            await hubStore.refreshAll()
        }
    }
}

struct ConnectionPill: View {
    let status: HubConnectionStatus
    var onStartBridge: (() -> Void)? = nil

    private var isLive: Bool {
        if case .live = status { return true }
        return false
    }

    var body: some View {
        HStack(spacing: 5) {
            BreathingStatusDot(color: status.color, isLive: isLive)
                .accessibilityHidden(true)
            Text(status.label)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(NaradaTheme.body)

            if case .down = status, let onStart = onStartBridge {
                Button("Start Bridge") {
                    onStart()
                }
                .font(.system(size: 10, weight: .semibold))
                .buttonStyle(.plain)
                .foregroundStyle(NaradaTheme.accentSunset)
                .padding(.leading, 2)
            }
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 4)
        .background(
            Capsule()
                .fill(NaradaTheme.canvasSoft)
        )
        .overlay(
            Capsule()
                .stroke(NaradaTheme.hairline, lineWidth: 1)
        )
        .animation(.spring(response: 0.32, dampingFraction: 0.86), value: status)
    }
}
