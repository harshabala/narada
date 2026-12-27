import AppKit
import SwiftUI

/// Empty-state canvas matching Stitch `EmptyProjects.html` when no projects are connected.
struct EmptyProjectsView: View {
    @ObservedObject var projectStore: ProjectStore
    @ObservedObject var hubStore: HubStore

    @State private var isScanning = false
    @State private var hasScanned = false
    @State private var discoveredRepos: [(name: String, path: String)] = []
    @State private var isConnectingAll = false
    @State private var errorMessage: String? = nil

    var body: some View {
        VStack(spacing: 0) {
            // Header bar
            HStack(alignment: .center, spacing: 10) {
                Text("Projects")
                    .font(NaradaType.windowTitle)
                    .tracking(NaradaType.windowTitleTracking)
                    .foregroundStyle(NaradaTheme.ink)

                Text("Getting started")
                    .font(NaradaType.chrome)
                    .foregroundStyle(NaradaTheme.muted)

                Spacer(minLength: 12)

                HStack(spacing: 7) {
                    Circle()
                        .fill(projectStore.isBridgeRunning ? NaradaTheme.success : NaradaTheme.warning)
                        .frame(width: 6, height: 6)
                        .accessibilityHidden(true)

                    Text(
                        projectStore.isBridgeRunning
                            ? "Local sync active · 127.0.0.1:\(NaradaPaths.bridgePort)"
                            : "Local sync paused · 127.0.0.1:\(NaradaPaths.bridgePort)"
                    )
                    .font(NaradaType.meta)
                    .foregroundStyle(NaradaTheme.muted)
                    .monospacedDigit()
                }
            }
            .padding(.horizontal, NaradaLayout.contentHorizontalPadding)
            .padding(.vertical, 16)

            NaradaHairline(subtle: false)

            // Centered hero state
            VStack(spacing: 0) {
                Spacer(minLength: 24)

                VStack(spacing: 22) {
                    // Harmonic wave strip behind Kartal emblem card
                    ZStack {
                        HarmonicWaveStrip(height: 48, tint: NaradaTheme.accent)
                            .frame(maxWidth: 260)

                        RoundedRectangle(cornerRadius: NaradaTheme.radiusCard, style: .continuous)
                            .fill(NaradaTheme.canvasCard)
                            .frame(width: 52, height: 52)
                            .overlay(
                                RoundedRectangle(cornerRadius: NaradaTheme.radiusCard, style: .continuous)
                                    .strokeBorder(NaradaTheme.adaptiveHairlineStrong, lineWidth: 1)
                            )
                            .overlay(
                                KartalHarmonicEmblem(size: 28, tint: NaradaTheme.accent)
                            )
                    }

                    VStack(spacing: 8) {
                        Text("Connect your first project")
                            .font(.system(size: 17, weight: .semibold))
                            .tracking(-0.2)
                            .foregroundStyle(NaradaTheme.ink)

                        Text("Point Narada to a local folder so your AI tools share project context, activity history, and approval gates.")
                            .font(NaradaType.body)
                            .foregroundStyle(NaradaTheme.body)
                            .multilineTextAlignment(.center)
                            .lineSpacing(3)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    HStack(spacing: 10) {
                        Button {
                            NaradaSound.shared.play(.select)
                            addProjectViaPanel()
                        } label: {
                            HStack(spacing: 7) {
                                NaradaIcon(.plus, size: NaradaIconSize.small, bold: true)
                                Text("Add project folder")
                                    .font(NaradaType.chrome)
                            }
                            .foregroundStyle(NaradaTheme.chrome)
                            .padding(.horizontal, 16)
                            .frame(height: 34)
                            .background(
                                RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                                    .fill(NaradaTheme.ink)
                            )
                        }
                        .buttonStyle(TactileButtonStyle(scale: 0.97))

                        Button {
                            NaradaSound.shared.play(.select)
                            scanDeveloperFolder()
                        } label: {
                            HStack(spacing: 7) {
                                if isScanning {
                                    ProgressView()
                                        .controlSize(.small)
                                }
                                Text(isScanning ? "Scanning…" : "Scan ~/Developer")
                                    .font(NaradaType.chrome)
                            }
                            .foregroundStyle(NaradaTheme.ink)
                            .padding(.horizontal, 16)
                            .frame(height: 34)
                            .naradaSquircle(
                                cornerRadius: NaradaTheme.radiusChrome,
                                fill: NaradaTheme.canvasCard,
                                strokeColor: NaradaTheme.adaptiveHairlineStrong,
                                litTop: false
                            )
                        }
                        .buttonStyle(TactileButtonStyle(scale: 0.97))
                        .disabled(isScanning || isConnectingAll)
                    }

                    if let errorMessage {
                        Text(errorMessage)
                            .font(NaradaType.meta)
                            .foregroundStyle(NaradaTheme.danger)
                            .multilineTextAlignment(.center)
                    }

                    if hasScanned {
                        scanResultsCard
                            .transition(.opacity.combined(with: .move(edge: .top)))
                    }
                }
                .frame(maxWidth: 460)
                .padding(.horizontal, NaradaLayout.contentHorizontalPadding)

                Spacer(minLength: 24)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .animation(Motion.animation(.state), value: hasScanned)
            .animation(Motion.animation(.state), value: discoveredRepos.count)

            NaradaHairline(subtle: false)

            // Footer bar
            HStack {
                Text("All context stays local on your Mac")
                    .font(NaradaType.meta)
                    .foregroundStyle(NaradaTheme.muted)

                Spacer()

                Button {
                    NaradaSound.shared.play(.select)
                    projectStore.isShowingWelcomeWizard = true
                } label: {
                    HStack(spacing: 5) {
                        Text("Open setup wizard")
                            .font(NaradaType.meta)
                        NaradaIcon(.arrowRight, size: 11)
                    }
                    .foregroundStyle(NaradaTheme.body)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, NaradaLayout.contentHorizontalPadding)
            .padding(.vertical, 12)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(NaradaTheme.canvas)
    }

    @ViewBuilder
    private var scanResultsCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            if discoveredRepos.isEmpty {
                HStack {
                    Text("No git repositories found in ~/Developer")
                        .font(NaradaType.chrome)
                        .foregroundStyle(NaradaTheme.ink)
                    Spacer()
                    Button("Choose folder") {
                        addProjectViaPanel()
                    }
                    .font(NaradaType.meta)
                    .foregroundStyle(NaradaTheme.accent)
                    .buttonStyle(.plain)
                }
                Text("Use \"Add project folder\" to select any directory on your Mac.")
                    .font(NaradaType.meta)
                    .foregroundStyle(NaradaTheme.muted)
            } else {
                HStack {
                    Text("Found \(discoveredRepos.count) local repositor\(discoveredRepos.count == 1 ? "y" : "ies")")
                        .font(NaradaType.chrome)
                        .foregroundStyle(NaradaTheme.ink)
                    Spacer()
                    Button {
                        connectAllDiscovered()
                    } label: {
                        HStack(spacing: 4) {
                            Text(isConnectingAll ? "Connecting…" : "Connect all")
                                .font(NaradaType.meta)
                            if !isConnectingAll {
                                NaradaIcon(.arrowRight, size: 11)
                            }
                        }
                        .foregroundStyle(NaradaTheme.accent)
                    }
                    .buttonStyle(.plain)
                    .disabled(isConnectingAll)
                }

                Text(discoveredRepos.map(\.name).joined(separator: " · "))
                    .font(NaradaType.mono)
                    .foregroundStyle(NaradaTheme.muted)
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .naradaSquircle(
            cornerRadius: NaradaTheme.radiusMd,
            fill: NaradaTheme.canvasCard,
            strokeColor: NaradaTheme.adaptiveHairline,
            litTop: false
        )
    }

    private func addProjectViaPanel() {
        errorMessage = nil
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = "Connect"
        panel.message = "Choose a local project folder to connect to Narada"
        guard panel.runModal() == .OK, let url = panel.url else { return }

        if let name = projectStore.initRepoProject(path: url.path) {
            NaradaSound.shared.play(.complete)
            hubStore.select(project: name)
            hubStore.showToast("Connected \(name)", tone: .success)
        } else {
            NaradaSound.shared.play(.error)
            errorMessage = projectStore.lastError ?? "Could not connect selected folder."
        }
    }

    private func scanDeveloperFolder() {
        errorMessage = nil
        isScanning = true
        let devPath = (NSHomeDirectory() as NSString).appendingPathComponent("Developer")
        Task.detached(priority: .userInitiated) {
            let fm = FileManager.default
            var found: [(name: String, path: String)] = []
            if let entries = try? fm.contentsOfDirectory(atPath: devPath) {
                for entry in entries.sorted() where !entry.hasPrefix(".") {
                    let full = (devPath as NSString).appendingPathComponent(entry)
                    var isDir: ObjCBool = false
                    guard fm.fileExists(atPath: full, isDirectory: &isDir), isDir.boolValue else { continue }
                    let gitPath = (full as NSString).appendingPathComponent(".git")
                    if fm.fileExists(atPath: gitPath) {
                        found.append((name: entry, path: full))
                    }
                }
            }
            let results = found
            await MainActor.run {
                discoveredRepos = results
                hasScanned = true
                isScanning = false
            }
        }
    }

    private func connectAllDiscovered() {
        guard !discoveredRepos.isEmpty else { return }
        errorMessage = nil
        isConnectingAll = true
        let repos = discoveredRepos
        Task { @MainActor in
            var firstConnected: String? = nil
            var failed = 0
            for repo in repos {
                if let name = projectStore.initRepoProject(path: repo.path, projectName: repo.name) {
                    if firstConnected == nil { firstConnected = name }
                } else {
                    failed += 1
                }
            }
            isConnectingAll = false
            if let first = firstConnected {
                NaradaSound.shared.play(.complete)
                hubStore.select(project: first)
                let count = repos.count - failed
                hubStore.showToast("Connected \(count) project\(count == 1 ? "" : "s")", tone: .success)
            } else {
                NaradaSound.shared.play(.error)
                errorMessage = projectStore.lastError ?? "Could not connect repositories."
            }
        }
    }
}
