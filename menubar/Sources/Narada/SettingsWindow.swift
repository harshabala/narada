import AppKit
import Darwin
import SwiftUI

enum AppSettingsTab: String, CaseIterable, Identifiable, Equatable {
    case general = "General"
    case agents = "AI tools"
    case shortcuts = "Shortcuts"
    case security = "Local sync & Security"
    case about = "About"

    var id: String { rawValue }

    static func == (lhs: AppSettingsTab, rhs: AppSettingsTab) -> Bool {
        lhs.rawValue == rhs.rawValue
    }

    var icon: String {
        switch self {
        case .general: return "gearshape"
        case .agents: return "cpu"
        case .shortcuts: return "command"
        case .security: return "lock.shield"
        case .about: return "info.circle"
        }
    }

    var phosphorIcon: NaradaIconName {
        switch self {
        case .general: return .gearSix
        case .agents: return .cpu
        case .shortcuts: return .command
        case .security: return .shieldCheck
        case .about: return .info
        }
    }

    // Backward-compatibility aliases for callers referencing legacy tabs
    static let storage: AppSettingsTab = .general
    static let integrations: AppSettingsTab = .security
}

// MARK: - Nonisolated Helpers (CLI, File Stats, Health Probe)

private enum SettingsBackgroundOps {
    static let monitoredCLIs: [(id: String, name: String, binary: String, defaultFix: String?)] = [
        ("claude", "Claude Code", "claude", "claude /login"),
        ("codex", "Codex", "codex", nil),
        ("gemini", "Gemini", "gemini", nil),
        ("grok", "Grok", "grok", nil),
        ("agy", "Antigravity", "agy", nil),
    ]

    /// Runs the Narada CLI strictly off the main actor.
    /// Prefers the installed `narada` binary and falls back to `bun run cli.ts`.
    nonisolated static func runCLI(
        _ args: [String],
        binary: String,
        bun: String,
        cliScript: String,
        exportDir: String
    ) -> (status: Int32, output: String) {
        let fm = FileManager.default
        let executable: String
        let finalArgs: [String]
        if fm.isExecutableFile(atPath: binary) {
            executable = binary
            finalArgs = args
        } else if fm.isExecutableFile(atPath: bun) && fm.fileExists(atPath: cliScript) {
            executable = bun
            finalArgs = ["run", cliScript] + args
        } else {
            return (1, "narada CLI not found at \(binary)")
        }

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: executable)
        proc.arguments = finalArgs
        var env = ProcessInfo.processInfo.environment
        env["NARADA_EXPORT_DIR"] = exportDir
        proc.environment = env
        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = pipe
        proc.standardInput = FileHandle.nullDevice
        do {
            try proc.run()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            proc.waitUntilExit()
            return (proc.terminationStatus, String(data: data, encoding: .utf8) ?? "")
        } catch {
            return (1, error.localizedDescription)
        }
    }

    nonisolated static func measureBridgeHealthMs(port: Int) async -> Int? {
        guard let url = URL(string: "http://127.0.0.1:\(port)/health") else { return nil }
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 2.0)
        req.httpMethod = "GET"
        let start = CFAbsoluteTimeGetCurrent()
        do {
            let (_, response) = try await URLSession.shared.data(for: req)
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                return nil
            }
            return max(1, Int(((CFAbsoluteTimeGetCurrent() - start) * 1000.0).rounded()))
        } catch {
            return nil
        }
    }

    nonisolated static func formatByteCount(_ bytes: Int64) -> String {
        let formatter = ByteCountFormatter()
        formatter.allowedUnits = [.useKB, .useMB, .useGB]
        formatter.countStyle = .file
        return formatter.string(fromByteCount: bytes)
    }

    nonisolated static func fileSizeBytes(at path: String) -> Int64? {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: path),
              let size = attrs[.size] as? NSNumber else { return nil }
        return size.int64Value
    }

    nonisolated static func directorySizeBytes(at path: String) -> Int64? {
        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: path, isDirectory: &isDir), isDir.boolValue,
              let enumerator = fm.enumerator(atPath: path) else { return nil }
        var total: Int64 = 0
        for case let item as String in enumerator {
            let fullPath = (path as NSString).appendingPathComponent(item)
            if let attrs = try? fm.attributesOfItem(atPath: fullPath),
               attrs[.type] as? FileAttributeType == .typeRegular,
               let size = attrs[.size] as? NSNumber {
                total += size.int64Value
            }
        }
        return total
    }

    nonisolated static func auditLogSummary(at path: String) -> String {
        guard FileManager.default.fileExists(atPath: path),
              let data = try? Data(contentsOf: URL(fileURLWithPath: path)) else {
            return "No events yet"
        }
        let sizeText = formatByteCount(Int64(data.count))
        let count = data.reduce(into: 0) { acc, byte in
            if byte == 0x0A { acc += 1 }
        }
        let label = count == 1 ? "1 event" : "\(count) events"
        return "\(sizeText) · \(label)"
    }

    nonisolated static func posixModeOctal(at path: String) -> String? {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: path),
              let perms = attrs[.posixPermissions] as? NSNumber else { return nil }
        return String(perms.intValue, radix: 8)
    }

    nonisolated static func detectCLIBinaries(names: [String], searchDirs: [String]) -> [String] {
        let fm = FileManager.default
        return names.filter { name in
            for dir in searchDirs {
                let candidate = "\(dir)/\(name)"
                if fm.isExecutableFile(atPath: candidate) {
                    return true
                }
            }
            return fm.isExecutableFile(atPath: "/usr/local/bin/\(name)")
        }
    }

    nonisolated static func findExecutablePath(name: String, searchDirs: [String]) -> String? {
        let fm = FileManager.default
        for dir in searchDirs {
            let candidate = "\(dir)/\(name)"
            if fm.isExecutableFile(atPath: candidate) {
                return candidate
            }
        }
        let fallback = "/usr/local/bin/\(name)"
        if fm.isExecutableFile(atPath: fallback) {
            return fallback
        }
        return nil
    }

    /// Performs a fast non-blocking TCP connect probe on 127.0.0.1:<port>.
    /// Returns connection latency in milliseconds if accepting connections, or nil otherwise.
    nonisolated static func probeLocalPortMs(port: UInt16, timeoutMs: Int32 = 250) -> Int? {
        let fd = Darwin.socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else { return nil }
        defer { Darwin.close(fd) }

        let flags = Darwin.fcntl(fd, F_GETFL, 0)
        if flags >= 0 {
            _ = Darwin.fcntl(fd, F_SETFL, flags | O_NONBLOCK)
        }

        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = port.bigEndian
        addr.sin_addr = in_addr(s_addr: inet_addr("127.0.0.1"))

        let start = CFAbsoluteTimeGetCurrent()
        let connectRes = withUnsafePointer(to: &addr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { saPtr in
                Darwin.connect(fd, saPtr, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }

        if connectRes == 0 {
            return max(1, Int(((CFAbsoluteTimeGetCurrent() - start) * 1000.0).rounded()))
        }
        guard errno == EINPROGRESS else { return nil }

        var pfd = pollfd(fd: fd, events: Int16(POLLOUT), revents: 0)
        let pollRes = Darwin.poll(&pfd, 1, timeoutMs)
        guard pollRes > 0, (pfd.revents & Int16(POLLOUT)) != 0 else { return nil }

        var soError: Int32 = 0
        var len = socklen_t(MemoryLayout<Int32>.size)
        guard Darwin.getsockopt(fd, SOL_SOCKET, SO_ERROR, &soError, &len) == 0, soError == 0 else {
            return nil
        }
        return max(1, Int(((CFAbsoluteTimeGetCurrent() - start) * 1000.0).rounded()))
    }

    nonisolated static func checkPlansToml(at path: String) -> (exists: Bool, planCount: Int) {
        guard let content = try? String(contentsOfFile: path, encoding: .utf8) else {
            return (false, 0)
        }
        let sections = content
            .split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { $0.hasPrefix("[") && $0.hasSuffix("]") && !$0.hasPrefix("[[") }
        return (true, sections.count)
    }

    nonisolated static func checkGrokTrustedFolders(at path: String) -> (exists: Bool, count: Int) {
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: path)) else {
            return (false, 0)
        }
        guard let obj = try? JSONSerialization.jsonObject(with: data) else {
            return (true, 0)
        }
        if let arr = obj as? [Any] {
            return (true, arr.count)
        }
        if let dict = obj as? [String: Any] {
            return (true, dict.count)
        }
        return (true, 0)
    }

    nonisolated static func abbreviateHomePath(_ path: String) -> String {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        if path.hasPrefix(home) {
            return "~" + path.dropFirst(home.count)
        }
        return path
    }
}

// MARK: - Standalone Settings Window

@MainActor
final class SettingsWindowController: NSWindowController, NSWindowDelegate {
    private let projectStore: ProjectStore
    private var tabState = SettingsTabState()

    init(projectStore: ProjectStore) {
        self.projectStore = projectStore

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 760, height: 620),
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "Narada Settings"
        window.minSize = NSSize(width: 640, height: 500)
        window.maxSize = NSSize(width: 1080, height: 880)
        window.isReleasedWhenClosed = false
        window.setFrameAutosaveName("NaradaSettingsWindow")
        window.backgroundColor = NaradaTheme.nsCanvas
        window.appearance = projectStore.appearanceMode.nsAppearance
        window.center()

        super.init(window: window)
        window.delegate = self
        window.contentViewController = NSHostingController(
            rootView: SettingsRootView(
                projectStore: projectStore,
                tabState: tabState,
                onClose: { [weak self] in
                    self?.close()
                }
            )
        )
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("unavailable") }

    func selectTab(_ tab: AppSettingsTab) {
        tabState.current = tab
    }

    func windowWillClose(_ notification: Notification) {
        AppDelegate.shared?.updateActivationPolicy()
    }
}

final class SettingsTabState: ObservableObject {
    @Published var current: AppSettingsTab = .general
}

struct SettingsRootView: View {
    @ObservedObject var projectStore: ProjectStore
    @ObservedObject var tabState: SettingsTabState
    var onClose: (() -> Void)? = nil
    /// Offscreen screenshots (StateRenderer) cannot draw a ScrollView.
    var scrollable: Bool = true
    @Namespace private var settingsTabNS

    private var versionLabel: String {
        "v\(projectStore.appVersion)"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Row 1: Breadcrumb header + version chip (matches AppSettings.html & HubDetailView)
            HStack(alignment: .center, spacing: 10) {
                Button {
                    NaradaSound.shared.play(.select)
                    if let onClose {
                        onClose()
                    } else {
                        NSApp?.keyWindow?.close()
                    }
                } label: {
                    HStack(spacing: 5) {
                        NaradaIcon(.caretLeft, size: NaradaIconSize.small)
                        Text("Projects")
                            .font(NaradaType.chrome)
                    }
                    .foregroundStyle(NaradaTheme.body)
                    .padding(.horizontal, 10)
                    .frame(height: 26)
                    .naradaSquircle(
                        cornerRadius: NaradaTheme.radiusChrome,
                        fill: NaradaTheme.canvasCard,
                        strokeColor: NaradaTheme.adaptiveHairline,
                        litTop: false
                    )
                }
                .buttonStyle(TactileButtonStyle(scale: 0.96))
                .help("Close Settings")
                .keyboardShortcut(.cancelAction)

                Text("/")
                    .font(NaradaType.body)
                    .foregroundStyle(NaradaTheme.muted)

                Text("Settings")
                    .font(NaradaType.windowTitle)
                    .tracking(NaradaType.windowTitleTracking)
                    .foregroundStyle(NaradaTheme.ink)
                    .lineLimit(1)

                Spacer(minLength: 12)

                Text(versionLabel)
                    .font(NaradaType.mono)
                    .monospacedDigit()
                    .foregroundStyle(NaradaTheme.muted)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .naradaSquircle(
                        cornerRadius: NaradaTheme.radiusChrome,
                        fill: NaradaTheme.canvasSoft,
                        strokeColor: NaradaTheme.adaptiveHairline,
                        litTop: false
                    )
            }
            .padding(.horizontal, NaradaLayout.contentHorizontalPadding)
            .padding(.top, 18)
            .padding(.bottom, 12)

            // Row 2: Responsive non-wrapping underline tab strip with matchedGeometryEffect
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 22) {
                    ForEach(Array(AppSettingsTab.allCases.enumerated()), id: \.element) { index, tab in
                        SettingsTabButton(
                            tab: tab,
                            index: index,
                            isSelected: tabState.current == tab,
                            namespace: settingsTabNS
                        ) {
                            withAnimation(Motion.glide) {
                                tabState.current = tab
                            }
                        }
                    }
                }
                .padding(.horizontal, NaradaLayout.contentHorizontalPadding)
            }

            NaradaHairline(subtle: false)

            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    switch tabState.current {
                    case .general:
                        GeneralSettingsSection(projectStore: projectStore)
                    case .agents:
                        CodingAgentsSettingsSection(projectStore: projectStore)
                    case .shortcuts:
                        ShortcutsSettingsSection()
                    case .security:
                        BridgeSecuritySettingsSection(projectStore: projectStore)
                    case .about:
                        AboutSettingsSection(projectStore: projectStore)
                    }
                }
                .id(tabState.current)
                .transition(Motion.transition(.state))
                .animation(Motion.animation(.state), value: tabState.current)
                .padding(.horizontal, NaradaLayout.contentHorizontalPadding)
                .padding(.vertical, 24)
                .frame(maxWidth: NaradaLayout.contentMaxWidth, alignment: .leading)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .frame(minWidth: 640, idealWidth: 760, minHeight: 500, idealHeight: 620)
        .background(NaradaTheme.canvas)
        .foregroundStyle(NaradaTheme.body)
        .environment(\.naradaHubChrome, true)
        .tint(NaradaTheme.accent)
        .preferredColorScheme(projectStore.appearanceMode.colorScheme)
    }
}

// MARK: - Reusable Settings Chrome

struct SettingsTabButton: View {
    let tab: AppSettingsTab
    let index: Int
    let isSelected: Bool
    var namespace: Namespace.ID? = nil
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: {
            NaradaSound.shared.play(.select)
            action()
        }) {
            VStack(spacing: 0) {
                HStack(spacing: 6) {
                    NaradaIcon(tab.phosphorIcon, size: NaradaIconSize.small)
                        .foregroundStyle(isSelected ? NaradaTheme.accent : (isHovered ? NaradaTheme.ink : NaradaTheme.muted))
                    Text(tab.rawValue)
                        .font(NaradaType.tab)
                        .lineLimit(1)
                        .fixedSize()
                }
                .foregroundStyle(isSelected ? NaradaTheme.ink : (isHovered ? NaradaTheme.body : NaradaTheme.muted))
                .padding(.horizontal, 2)
                .padding(.vertical, 10)

                ZStack {
                    Color.clear.frame(height: 2)
                    if isSelected {
                        if let namespace {
                            RoundedRectangle(cornerRadius: 1, style: .continuous)
                                .fill(NaradaTheme.accent)
                                .frame(height: 2)
                                .matchedGeometryEffect(id: "settingsWindowUnderline", in: namespace)
                        } else {
                            RoundedRectangle(cornerRadius: 1, style: .continuous)
                                .fill(NaradaTheme.accent)
                                .frame(height: 2)
                        }
                    }
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .focusEffectDisabled()
        .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")), modifiers: .command)
        .help("\(tab.rawValue) (⌘\(index + 1))")
        .animation(Motion.hover, value: isHovered)
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
    }
}

struct SettingsGroup<Content: View>: View {
    let title: String
    var subtitle: String? = nil
    var infoTip: String? = nil
    @ViewBuilder let content: () -> Content

    var body: some View {
        NaradaHairlineCard(padding: 0, cornerRadius: NaradaTheme.radiusCard, fill: NaradaTheme.canvasCard) {
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(title)
                            .font(NaradaType.sectionLarge)
                            .foregroundStyle(NaradaTheme.ink)
                        if let infoTip {
                            NaradaInfoTip(text: infoTip)
                        }
                        Spacer(minLength: 0)
                    }
                    if let subtitle {
                        Text(subtitle)
                            .font(NaradaType.meta)
                            .foregroundStyle(NaradaTheme.muted)
                    }
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 14)

                NaradaHairline(subtle: false)

                VStack(alignment: .leading, spacing: 14) {
                    content()
                }
                .padding(18)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}

// MARK: - 1. General Section (includes Storage & Vault)

struct GeneralSettingsSection: View {
    @ObservedObject var projectStore: ProjectStore
    @ObservedObject private var sound = NaradaSound.shared
    @State private var isReindexing = false
    @State private var reindexFeedback: String? = nil
    @State private var copiedWorkspaceId = false

    private var workspaceId: String {
        NaradaPaths.configValue("workspace_id") ?? NaradaPaths.naradaHome
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            SettingsGroup(
                title: "Appearance",
                subtitle: "Choose Obsidian dark, Crisp Cobalt light, or match macOS."
            ) {
                HStack(alignment: .center, spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Workspace theme")
                            .font(NaradaType.bodyEmphasis)
                            .foregroundStyle(NaradaTheme.ink)
                        Text("Applies immediately across Hub windows, popovers, and dialogs.")
                            .font(NaradaType.meta)
                            .foregroundStyle(NaradaTheme.muted)
                    }

                    Spacer(minLength: 12)

                    AppearanceSegmentedPicker(
                        selection: Binding(
                            get: {
                                projectStore.appearanceMode == .parchment ? .light : projectStore.appearanceMode
                            },
                            set: { mode in
                                NaradaSound.shared.play(.select)
                                projectStore.setAppearance(mode)
                            }
                        )
                    )
                }
            }

            SettingsGroup(
                title: "Local sync",
                subtitle: "Background Mac service keeping project memory and approvals aligned.",
                infoTip: "Runs exclusively on 127.0.0.1 so local CLI tools and AI agents can coordinate without leaving your Mac."
            ) {
                HStack(spacing: 10) {
                    HStack(spacing: 6) {
                        BreathingStatusDot(
                            color: projectStore.isBridgeRunning ? NaradaTheme.success : NaradaTheme.muted,
                            isLive: projectStore.isBridgeRunning
                        )
                        .accessibilityHidden(true)
                        Text(projectStore.isBridgeRunning ? "Online" : "Paused")
                            .font(NaradaType.meta)
                            .foregroundStyle(projectStore.isBridgeRunning ? NaradaTheme.success : NaradaTheme.muted)
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(
                        RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                            .fill((projectStore.isBridgeRunning ? NaradaTheme.success : NaradaTheme.muted).opacity(0.12))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                            .strokeBorder((projectStore.isBridgeRunning ? NaradaTheme.success : NaradaTheme.muted).opacity(0.25), lineWidth: 1)
                    )

                    Text("127.0.0.1:\(String(NaradaPaths.bridgePort))")
                        .font(NaradaType.monoSmall)
                        .foregroundStyle(NaradaTheme.body)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .naradaSquircle(
                            cornerRadius: NaradaTheme.radiusChrome,
                            fill: NaradaTheme.canvasSoft,
                            strokeColor: NaradaTheme.adaptiveHairline,
                            litTop: false
                        )

                    Spacer(minLength: 8)

                    Text("v\(projectStore.appVersion)")
                        .font(NaradaType.monoSmall)
                        .monospacedDigit()
                        .foregroundStyle(NaradaTheme.muted)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .naradaSquircle(
                            cornerRadius: NaradaTheme.radiusChrome,
                            fill: NaradaTheme.canvasSoft,
                            strokeColor: NaradaTheme.adaptiveHairline,
                            litTop: false
                        )
                }

                HStack(spacing: 8) {
                    ActionButton(
                        title: projectStore.isBridgeRunning ? "Pause sync" : "Start sync",
                        icon: projectStore.isBridgeRunning ? .stop : .play,
                        kind: projectStore.isBridgeRunning ? .secondary : .primary
                    ) {
                        NaradaSound.shared.play(.toggle)
                        projectStore.toggleBridge()
                    }

                    ActionButton(
                        title: isReindexing ? "Re-indexing…" : "Re-index context",
                        icon: .arrowClockwise,
                        kind: .secondary
                    ) {
                        triggerReindex()
                    }
                    .disabled(isReindexing)

                    ActionButton(
                        title: copiedWorkspaceId ? "Copied ID" : "Copy workspace ID",
                        icon: copiedWorkspaceId ? .check : .copy,
                        kind: .secondary
                    ) {
                        NSPasteboard.copyText(workspaceId)
                        NaradaSound.shared.play(.copy)
                        withAnimation(Motion.micro) { copiedWorkspaceId = true }
                        Task { @MainActor in
                            try? await Task.sleep(nanoseconds: 1_500_000_000)
                            withAnimation(Motion.micro) { copiedWorkspaceId = false }
                        }
                    }

                    if let feedback = reindexFeedback {
                        Text(feedback)
                            .font(NaradaType.meta)
                            .foregroundStyle(NaradaTheme.success)
                            .transition(.opacity)
                    }
                }
            }

            SettingsGroup(
                title: "Startup & Notifications",
                subtitle: "Control how Narada launches and alerts you when attention is needed."
            ) {
                Toggle("Launch Narada automatically at login", isOn: Binding(
                    get: { projectStore.launchesAtLogin },
                    set: { _ in
                        NaradaSound.shared.play(.toggle)
                        projectStore.toggleLoginItem()
                    }
                ))
                .toggleStyle(NaradaSwitchToggleStyle(trailingAligned: true))
                .tint(NaradaTheme.accent)
                .font(NaradaType.body)
                .foregroundStyle(NaradaTheme.ink)

                if let loginErr = projectStore.loginItemError {
                    Text(loginErr)
                        .font(NaradaType.meta)
                        .foregroundStyle(NaradaTheme.danger)
                }

                Toggle("Show Narada in the Dock and App Switcher (⌘-Tab)", isOn: Binding(
                    get: { projectStore.showInDock },
                    set: { _ in
                        NaradaSound.shared.play(.toggle)
                        projectStore.toggleShowInDock()
                    }
                ))
                .toggleStyle(NaradaSwitchToggleStyle(trailingAligned: true))
                .tint(NaradaTheme.accent)
                .font(NaradaType.body)
                .foregroundStyle(NaradaTheme.ink)

                Text("When disabled, Narada lives quietly in your menu bar until you open the Hub.")
                    .font(NaradaType.meta)
                    .foregroundStyle(NaradaTheme.muted)

                NaradaHairline(subtle: true)

                Toggle("Desktop approval notifications when a project needs review or finishes", isOn: Binding(
                    get: { projectStore.notifyOnAttention },
                    set: {
                        NaradaSound.shared.play(.toggle)
                        projectStore.setNotifyOnAttention($0)
                    }
                ))
                .toggleStyle(NaradaSwitchToggleStyle(trailingAligned: true))
                .tint(NaradaTheme.accent)
                .font(NaradaType.body)
                .foregroundStyle(NaradaTheme.ink)

                Button("Open macOS Notification Settings…") {
                    if let url = URL(string: "x-apple.systempreferences:com.apple.preference.notifications") {
                        NSWorkspace.shared.open(url)
                    }
                }
                .buttonStyle(.plain)
                .font(NaradaType.legend)
                .foregroundStyle(NaradaTheme.accent)
            }

            SettingsGroup(
                title: "Interface Sound",
                subtitle: "Whisper-quiet synthesized cues for actions like dispatch, approve, and copy."
            ) {
                Toggle("Play synthesized cues on actions", isOn: Binding(
                    get: { sound.isEnabled },
                    set: { next in
                        sound.isEnabled = next
                        if next { sound.play(.toggle, force: true) }
                    }
                ))
                .toggleStyle(NaradaSwitchToggleStyle(trailingAligned: true))
                .tint(NaradaTheme.accent)
                .font(NaradaType.body)
                .foregroundStyle(NaradaTheme.ink)

                HStack(spacing: 12) {
                    NaradaIcon(sound.isEnabled ? .speakerHigh : .speakerSlash, size: NaradaIconSize.compact)
                        .foregroundStyle(NaradaTheme.muted)
                    Slider(value: $sound.volume, in: 0...1)
                        .tint(NaradaTheme.accent)
                        .disabled(!sound.isEnabled)
                        .frame(maxWidth: 220)
                    Text("\(Int((sound.volume * 100).rounded()))%")
                        .font(NaradaType.mono)
                        .monospacedDigit()
                        .foregroundStyle(NaradaTheme.muted)
                        .frame(width: 40, alignment: .trailing)
                }

                HStack(spacing: 6) {
                    ForEach([NaradaSoundPatch.select, .copy, .dispatch, .approve, .deny, .complete]) { patch in
                        Button(patch.label) {
                            sound.play(patch, force: true)
                        }
                        .font(NaradaType.meta)
                        .foregroundStyle(NaradaTheme.body)
                        .padding(.horizontal, 9)
                        .frame(height: 24)
                        .background(
                            RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                                .fill(NaradaTheme.canvasSoft)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                                .strokeBorder(NaradaTheme.adaptiveHairline, lineWidth: 1)
                        )
                        .buttonStyle(TactileButtonStyle(scale: 0.95))
                    }
                }
            }

            // Storage & Vault folded cleanly into General per Stitch 5-tab layout
            StorageSettingsSection(projectStore: projectStore)
        }
        .environment(\.naradaHubChrome, true)
    }

    private func triggerReindex() {
        isReindexing = true
        reindexFeedback = nil
        NaradaSound.shared.play(.select)
        projectStore.refresh()
        Task {
            await projectStore.syncBridgeStatus()
            await MainActor.run {
                isReindexing = false
                withAnimation(Motion.animation(.state)) {
                    reindexFeedback = "Re-indexed"
                }
            }
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            await MainActor.run {
                withAnimation(Motion.animation(.state)) {
                    reindexFeedback = nil
                }
            }
        }
    }
}

private struct AppearanceSegmentedPicker: View {
    @Binding var selection: NaradaAppearance
    @Namespace private var appearanceNS

    var body: some View {
        let thumbRadius = NaradaTheme.concentric(outer: NaradaTheme.radiusChrome + 2, padding: 3)
        HStack(spacing: 2) {
            ForEach(NaradaAppearance.pickerCases) { mode in
                let isSelected = selection == mode
                Button {
                    withAnimation(Motion.glide) {
                        selection = mode
                    }
                } label: {
                    Text(mode.label)
                        .font(NaradaType.legend)
                        .foregroundStyle(isSelected ? NaradaTheme.ink : NaradaTheme.muted)
                        .padding(.horizontal, 12)
                        .frame(height: 24)
                        .background {
                            if isSelected {
                                RoundedRectangle(cornerRadius: thumbRadius, style: .continuous)
                                    .fill(NaradaTheme.canvasCard)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: thumbRadius, style: .continuous)
                                            .strokeBorder(NaradaTheme.adaptiveHairlineStrong, lineWidth: 1)
                                    )
                                    .matchedGeometryEffect(id: "appearancePill", in: appearanceNS)
                            }
                        }
                        .contentShape(RoundedRectangle(cornerRadius: thumbRadius, style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? [.isSelected] : [])
            }
        }
        .padding(3)
        .naradaSquircle(
            cornerRadius: NaradaTheme.radiusChrome + 2,
            fill: NaradaTheme.chrome,
            strokeColor: NaradaTheme.adaptiveHairline,
            litTop: false
        )
    }
}

// MARK: - 2. AI tools Section

struct AgentRowModel: Identifiable {
    let id: String
    let name: String
    var isChecking: Bool = true
    var installed: Bool
    var authStatus: String // "Ready", "Not logged in", "Can't verify"
    var authColor: Color
    var registered: Bool
    var fixCommand: String?
}

struct CodingAgentsSettingsSection: View {
    @ObservedObject var projectStore: ProjectStore
    @AppStorage("narada.defaultExecutor") private var defaultExecutorRaw: String = DispatchExecutor.claude.rawValue
    @AppStorage("narada.supervisor.maxCycles") private var maxCycles: Int = 20
    @AppStorage("narada.supervisor.maxMinutes") private var maxMinutes: Int = 240

    @State private var agents: [AgentRowModel] = SettingsBackgroundOps.monitoredCLIs.map { spec in
        AgentRowModel(
            id: spec.id,
            name: spec.name,
            isChecking: true,
            installed: false,
            authStatus: "Can't verify",
            authColor: NaradaTheme.muted,
            registered: false,
            fixCommand: spec.defaultFix
        )
    }
    @State private var isConnecting = false
    @State private var connectionFeedback: String? = nil
    @State private var isUpdatingDaemon = false
    @State private var daemonStatus: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            SettingsGroup(
                title: "Default AI tool",
                subtitle: "Pre-selected when dispatching tasks from the Hub."
            ) {
                HStack(alignment: .center, spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Preferred executor")
                            .font(NaradaType.bodyEmphasis)
                            .foregroundStyle(NaradaTheme.ink)
                        Text("Saved locally and used as your starting choice across projects.")
                            .font(NaradaType.meta)
                            .foregroundStyle(NaradaTheme.muted)
                    }
                    Spacer(minLength: 12)
                    NaradaSelectMenu(
                        options: DispatchExecutor.allCases
                            .filter { $0 != .codex || defaultExecutorRaw == DispatchExecutor.codex.rawValue }
                            .map { (value: $0.rawValue, label: $0 == .codex ? "\($0.label) (historical)" : $0.label) },
                        selection: $defaultExecutorRaw,
                        width: 164,
                        accessibilityLabel: "Default AI tool"
                    )
                    .onChange(of: defaultExecutorRaw) { _, _ in
                        NaradaSound.shared.play(.select)
                    }
                }
            }

            SettingsGroup(
                title: "Connected AI tools",
                subtitle: "Narada shares local project memory and permissions over MCP.",
                infoTip: "Checks installed CLI binaries, sign-in status where supported, and MCP registration for each tool."
            ) {
                HStack(spacing: 10) {
                    ActionButton(
                        title: isConnecting ? "Connecting…" : "Connect all tools",
                        icon: .link,
                        kind: .primary
                    ) {
                        NaradaSound.shared.play(.select)
                        isConnecting = true
                        connectionFeedback = nil
                        projectStore.connectAgents()
                        loadAgentStatus()
                        isConnecting = false
                        connectionFeedback = "Updated tool registrations."
                    }
                    .disabled(isConnecting)

                    ActionButton(
                        title: "Refresh",
                        icon: .arrowClockwise,
                        kind: .secondary
                    ) {
                        NaradaSound.shared.play(.select)
                        loadAgentStatus()
                    }

                    if let feedback = connectionFeedback {
                        Text(feedback)
                            .font(NaradaType.meta)
                            .foregroundStyle(NaradaTheme.success)
                            .transition(.opacity)
                    }
                }

                NaradaHairline(subtle: true)

                VStack(spacing: 10) {
                    ForEach(agents) { agent in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: 10) {
                                Text(agent.name)
                                    .font(NaradaType.bodyEmphasis)
                                    .foregroundStyle(NaradaTheme.ink)
                                    .frame(width: 112, alignment: .leading)

                                MetricChip(
                                    label: "CLI",
                                    value: agent.isChecking ? "Checking…" : (agent.installed ? "Installed" : "Missing"),
                                    tint: (agent.isChecking || !agent.installed) ? NaradaTheme.muted : NaradaTheme.success
                                )

                                MetricChip(
                                    label: "Auth",
                                    value: agent.isChecking ? "Checking…" : agent.authStatus,
                                    tint: agent.isChecking ? NaradaTheme.muted : agent.authColor
                                )

                                MetricChip(
                                    label: "MCP",
                                    value: agent.isChecking ? "Checking…" : (agent.registered ? "Connected" : "Unregistered"),
                                    tint: (agent.isChecking || !agent.registered) ? NaradaTheme.muted : NaradaTheme.success
                                )

                                Spacer(minLength: 0)
                            }

                            if !agent.isChecking && agent.installed && agent.authStatus == "Not logged in",
                               let fix = agent.fixCommand {
                                NaradaCommandChip(command: fix)
                                    .padding(.leading, 122)
                            }
                        }
                        .padding(.vertical, 2)
                    }
                }
            }

            SettingsGroup(
                title: "Global Supervisor Defaults",
                subtitle: "Default execution limits saved locally for newly supervised tasks."
            ) {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Max cycles")
                            .font(NaradaType.bodyEmphasis)
                            .foregroundStyle(NaradaTheme.ink)
                        Text("Maximum supervisor loops before pausing for review (1–1,000)")
                            .font(NaradaType.meta)
                            .foregroundStyle(NaradaTheme.muted)
                    }
                    Spacer()
                    TextField("20", value: $maxCycles, format: .number)
                        .font(NaradaType.mono)
                        .monospacedDigit()
                        .naradaInputField(height: 28)
                        .frame(width: 78)
                        .onChange(of: maxCycles) { _, newValue in
                            let clamped = max(1, min(1000, newValue))
                            if clamped != newValue { maxCycles = clamped }
                        }
                    Stepper("", value: $maxCycles, in: 1...1000)
                        .labelsHidden()
                }

                NaradaHairline(subtle: true)

                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Max minutes")
                            .font(NaradaType.bodyEmphasis)
                            .foregroundStyle(NaradaTheme.ink)
                        Text("Total session time limit per supervisor run (1–2,880)")
                            .font(NaradaType.meta)
                            .foregroundStyle(NaradaTheme.muted)
                    }
                    Spacer()
                    TextField("240", value: $maxMinutes, format: .number)
                        .font(NaradaType.mono)
                        .monospacedDigit()
                        .naradaInputField(height: 28)
                        .frame(width: 78)
                        .onChange(of: maxMinutes) { _, newValue in
                            let clamped = max(1, min(2880, newValue))
                            if clamped != newValue { maxMinutes = clamped }
                        }
                    Stepper("", value: $maxMinutes, in: 1...2880)
                        .labelsHidden()
                }
            }

            SettingsGroup(
                title: "Background Scheduler",
                subtitle: "Runs the macOS LaunchAgent loop to dispatch unattended tasks when ready."
            ) {
                HStack(spacing: 10) {
                    ActionButton(
                        title: isUpdatingDaemon ? "Updating…" : "Install LaunchAgent",
                        kind: .secondary
                    ) {
                        runDaemonCommand(["daemon", "install"])
                    }
                    .disabled(isUpdatingDaemon)

                    ActionButton(
                        title: "Uninstall LaunchAgent",
                        kind: .secondary
                    ) {
                        runDaemonCommand(["daemon", "uninstall"])
                    }
                    .disabled(isUpdatingDaemon)
                }

                if let daemonStatus, !daemonStatus.isEmpty {
                    Text(daemonStatus)
                        .font(NaradaType.mono)
                        .foregroundStyle(NaradaTheme.muted)
                        .textSelection(.enabled)
                }
            }
        }
        .environment(\.naradaHubChrome, true)
        .onAppear {
            loadAgentStatus()
        }
    }

    private func runDaemonCommand(_ args: [String]) {
        isUpdatingDaemon = true
        let binary = NaradaPaths.naradaCLIBinary
        let bun = NaradaPaths.bun
        let cliScript = NaradaPaths.cli
        let exportDir = NaradaPaths.vault
        Task {
            let res = await Task.detached {
                SettingsBackgroundOps.runCLI(args, binary: binary, bun: bun, cliScript: cliScript, exportDir: exportDir)
            }.value
            await MainActor.run {
                daemonStatus = res.output.trimmingCharacters(in: .whitespacesAndNewlines)
                isUpdatingDaemon = false
            }
        }
    }

    /// Loads agent statuses off the main thread via HubStore.loadAgentStatuses(),
    /// supplementing with direct PATH checks for any CLI not returned (such as `gemini`).
    private func loadAgentStatus() {
        let searchDirs = NaradaPaths.defaultSearchDirs
        Task {
            let (statuses, detectedBins) = await Task.detached {
                let dtos = HubStore.loadAgentStatuses()
                let bins = Set(SettingsBackgroundOps.detectCLIBinaries(
                    names: SettingsBackgroundOps.monitoredCLIs.map(\.binary),
                    searchDirs: searchDirs
                ))
                return (dtos, bins)
            }.value

            await MainActor.run {
                let byId = Dictionary(statuses.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
                agents = SettingsBackgroundOps.monitoredCLIs.map { spec in
                    if let dto = byId[spec.id] {
                        let (label, color): (String, Color) = switch dto.authStatus {
                        case .yes: ("Ready", NaradaTheme.success)
                        case .no: ("Not logged in", NaradaTheme.warning)
                        default: ("Can't verify", NaradaTheme.muted)
                        }
                        return AgentRowModel(
                            id: spec.id,
                            name: spec.name,
                            isChecking: false,
                            installed: dto.installed,
                            authStatus: label,
                            authColor: color,
                            registered: dto.registered,
                            fixCommand: dto.fixCommand ?? spec.defaultFix
                        )
                    } else {
                        let found = detectedBins.contains(spec.binary)
                        return AgentRowModel(
                            id: spec.id,
                            name: spec.name,
                            isChecking: false,
                            installed: found,
                            authStatus: found ? "Can't verify" : "Missing",
                            authColor: NaradaTheme.muted,
                            registered: false,
                            fixCommand: spec.defaultFix
                        )
                    }
                }
            }
        }
    }
}

// MARK: - Storage & Vault Section (embedded in General; retained for callers)

struct StorageSettingsSection: View {
    @ObservedObject var projectStore: ProjectStore
    @State private var projectionMode: String = NaradaPaths.projectionMode
    @State private var dbSizeText: String? = nil
    @State private var cacheSizeText: String? = nil
    @State private var copiedDbPath = false

    private var dbDisplayPath: String { "~/.narada/narada.db" }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            SettingsGroup(
                title: "Storage & Vault",
                subtitle: "All project state stays in a local SQLite WAL database. Markdown export is optional.",
                infoTip: "SQLite stores tasks, approvals, leases, and events on disk inside ~/.narada/narada.db with zero cloud sync."
            ) {
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("SQLite database")
                            .font(NaradaType.bodyEmphasis)
                            .foregroundStyle(NaradaTheme.ink)
                        Text(dbSizeText.map { "Local WAL store · \($0)" } ?? "Local WAL store · retained on disk until removed")
                            .font(NaradaType.meta)
                            .foregroundStyle(NaradaTheme.muted)
                    }
                    Spacer(minLength: 8)
                    Text(dbDisplayPath)
                        .font(NaradaType.monoSmall)
                        .foregroundStyle(NaradaTheme.body)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .naradaSquircle(
                            cornerRadius: NaradaTheme.radiusChrome,
                            fill: NaradaTheme.canvasSoft,
                            strokeColor: NaradaTheme.adaptiveHairline,
                            litTop: false
                        )
                    ActionButton(
                        title: copiedDbPath ? "Copied" : "Copy",
                        icon: copiedDbPath ? .check : .copy,
                        kind: .secondary
                    ) {
                        NSPasteboard.copyText(dbDisplayPath)
                        NaradaSound.shared.play(.copy)
                        copiedDbPath = true
                        Task { @MainActor in
                            try? await Task.sleep(nanoseconds: 1_400_000_000)
                            copiedDbPath = false
                        }
                    }
                }

                NaradaHairline(subtle: true)

                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Local index cache")
                            .font(NaradaType.bodyEmphasis)
                            .foregroundStyle(NaradaTheme.ink)
                        Text("Cached metadata and snapshots (~/.narada/cache)")
                            .font(NaradaType.meta)
                            .foregroundStyle(NaradaTheme.muted)
                    }
                    Spacer(minLength: 8)
                    Text(cacheSizeText ?? "None")
                        .font(NaradaType.monoSmall)
                        .monospacedDigit()
                        .foregroundStyle(NaradaTheme.muted)
                    ActionButton(title: "Reveal data folder", icon: .folderOpen, kind: .secondary) {
                        NSWorkspace.shared.open(URL(fileURLWithPath: NaradaPaths.naradaHome))
                    }
                }

                NaradaHairline(subtle: true)

                VStack(alignment: .leading, spacing: 8) {
                    Text("Markdown export folder")
                        .font(NaradaType.bodyEmphasis)
                        .foregroundStyle(NaradaTheme.ink)
                    Text(NaradaPaths.exportDir)
                        .font(NaradaType.monoSmall)
                        .foregroundStyle(NaradaTheme.body)
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .naradaSquircle(
                            cornerRadius: NaradaTheme.radiusChrome,
                            fill: NaradaTheme.canvasSoft,
                            strokeColor: NaradaTheme.adaptiveHairline,
                            litTop: false
                        )
                    Text("Source: \(NaradaPaths.vaultSource)")
                        .font(NaradaType.meta)
                        .foregroundStyle(NaradaTheme.muted)

                    HStack(spacing: 8) {
                        ActionButton(title: "Choose folder…", kind: .secondary) {
                            let panel = NSOpenPanel()
                            panel.canChooseFiles = false
                            panel.canChooseDirectories = true
                            panel.allowsMultipleSelection = false
                            panel.prompt = "Select Export Folder"
                            if panel.runModal() == .OK, let url = panel.url {
                                projectStore.updateExportFolder(url.path)
                            }
                        }

                        ActionButton(title: "Reveal in Finder", icon: .folderOpen, kind: .secondary) {
                            projectStore.openExportFolder()
                        }
                    }
                }

                NaradaHairline(subtle: true)

                VStack(alignment: .leading, spacing: 8) {
                    Text("Projection mode")
                        .font(NaradaType.bodyEmphasis)
                        .foregroundStyle(NaradaTheme.ink)
                    ForEach([
                        ("store", "Store mode (default)", "Exports markdown context notes whenever project state changes."),
                        ("off", "Database only", "Keeps all state inside SQLite without writing markdown files.")
                    ], id: \.0) { mode, title, subtitle in
                        let selected = projectionMode == mode
                        Button {
                            NaradaSound.shared.play(.select)
                            withAnimation(Motion.animation(.state)) {
                                projectionMode = mode
                                projectStore.updateProjectionMode(mode)
                            }
                        } label: {
                            HStack(alignment: .top, spacing: 10) {
                                NaradaIcon(selected ? .checkCircle : .circle, size: NaradaIconSize.compact)
                                    .foregroundStyle(selected ? NaradaTheme.accent : NaradaTheme.muted)
                                    .padding(.top, 2)

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(title)
                                        .font(NaradaType.bodyEmphasis)
                                        .foregroundStyle(NaradaTheme.ink)
                                    Text(subtitle)
                                        .font(NaradaType.meta)
                                        .foregroundStyle(NaradaTheme.muted)
                                }
                                Spacer(minLength: 0)
                            }
                            .padding(10)
                            .background(
                                RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                                    .fill(selected ? NaradaTheme.selectionWash : Color.clear)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                                    .strokeBorder(selected ? NaradaTheme.accentBorder : NaradaTheme.adaptiveHairline, lineWidth: 1)
                            )
                        }
                        .buttonStyle(.plain)
                        .accessibilityElement(children: .combine)
                        .accessibilityAddTraits(selected ? [.isSelected] : [])
                    }
                }

                if NaradaPaths.isObsidianConfigured {
                    NaradaHairline(subtle: true)
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 8) {
                            Circle()
                                .fill(NaradaTheme.success)
                                .frame(width: 6, height: 6)
                            Text("Obsidian vault linked")
                                .font(NaradaType.bodyEmphasis)
                                .foregroundStyle(NaradaTheme.ink)
                            Spacer()
                            ActionButton(title: "Unlink vault", kind: .secondary) {
                                projectStore.clearObsidianVaultConfig()
                            }
                        }

                        Toggle("Enable vault shortcut buttons in UI", isOn: Binding(
                            get: { projectStore.enableObsidianIntegration },
                            set: { projectStore.enableObsidianIntegration = $0 }
                        ))
                        .toggleStyle(NaradaSwitchToggleStyle(trailingAligned: true))
                        .tint(NaradaTheme.accent)
                        .font(NaradaType.body)
                        .foregroundStyle(NaradaTheme.ink)
                    }
                }
            }
        }
        .environment(\.naradaHubChrome, true)
        .onAppear {
            loadStorageSizes()
        }
    }

    private func loadStorageSizes() {
        let dbPath = "\(NaradaPaths.naradaHome)/narada.db"
        let cachePath = "\(NaradaPaths.naradaHome)/cache"
        Task {
            let (dbStr, cacheStr) = await Task.detached { () -> (String?, String?) in
                let db = SettingsBackgroundOps.fileSizeBytes(at: dbPath).map(SettingsBackgroundOps.formatByteCount)
                let cache = SettingsBackgroundOps.directorySizeBytes(at: cachePath).map(SettingsBackgroundOps.formatByteCount)
                return (db, cache)
            }.value
            await MainActor.run {
                dbSizeText = dbStr
                cacheSizeText = cacheStr
            }
        }
    }
}

// MARK: - 3. Shortcuts Section

struct ShortcutsSettingsSection: View {
    private let globalShortcuts: [(label: String, keys: String)] = [
        ("Command Palette", "⌘K"),
        ("App Settings", "⌘,"),
        ("Back / Close", "Esc"),
    ]

    private let projectViewShortcuts: [(label: String, keys: String)] = [
        ("Live", "⌘1"),
        ("Attention", "⌘2"),
        ("Activity", "⌘3"),
        ("Story", "⌘4"),
        ("Recipes", "⌘5"),
        ("Memory", "⌘6"),
        ("Usage", "⌘7"),
        ("Capacity", "⌘8"),
        ("Settings", "⌘9"),
    ]

    private let actionShortcuts: [(label: String, keys: String)] = [
        ("Approve (two-step)", "⌘↩"),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            SettingsGroup(
                title: "Global Navigation",
                subtitle: "Jump anywhere across projects, settings, and quick actions."
            ) {
                VStack(spacing: 0) {
                    ForEach(Array(globalShortcuts.enumerated()), id: \.element.keys) { idx, item in
                        HStack(spacing: 12) {
                            Text(item.label)
                                .font(NaradaType.body)
                                .foregroundStyle(NaradaTheme.ink)
                            Spacer(minLength: 12)
                            NaradaKeycap(label: item.keys)
                                .monospacedDigit()
                        }
                        .padding(.vertical, 8)

                        if idx < globalShortcuts.count - 1 {
                            NaradaHairline(subtle: true)
                        }
                    }
                }
            }

            SettingsGroup(
                title: "Project Views",
                subtitle: "Switch tabs inside the active project."
            ) {
                LazyVGrid(
                    columns: [
                        GridItem(.flexible(), spacing: 24),
                        GridItem(.flexible(), spacing: 24),
                        GridItem(.flexible(), spacing: 24),
                    ],
                    spacing: 12
                ) {
                    ForEach(projectViewShortcuts, id: \.keys) { item in
                        HStack(spacing: 8) {
                            Text(item.label)
                                .font(NaradaType.body)
                                .foregroundStyle(NaradaTheme.ink)
                                .lineLimit(1)
                            Spacer(minLength: 8)
                            NaradaKeycap(label: item.keys)
                                .monospacedDigit()
                        }
                        .padding(.vertical, 4)
                    }
                }
            }

            SettingsGroup(
                title: "Approvals & Actions",
                subtitle: "Keyboard confirmation shortcuts for gated actions."
            ) {
                VStack(spacing: 0) {
                    ForEach(Array(actionShortcuts.enumerated()), id: \.element.keys) { idx, item in
                        HStack(spacing: 12) {
                            Text(item.label)
                                .font(NaradaType.body)
                                .foregroundStyle(NaradaTheme.ink)
                            Spacer(minLength: 12)
                            NaradaKeycap(label: item.keys)
                                .monospacedDigit()
                        }
                        .padding(.vertical, 8)

                        if idx < actionShortcuts.count - 1 {
                            NaradaHairline(subtle: true)
                        }
                    }
                }
            }
        }
        .environment(\.naradaHubChrome, true)
    }
}

// MARK: - 4. Local sync & Security Section

enum DoctorCheckTone: Equatable {
    case ok
    case warn
    case neutral
}

struct DoctorCheckItem: Identifiable, Equatable {
    let id: String
    let title: String
    let detail: String
    let badge: String
    let tone: DoctorCheckTone

    var ok: Bool { tone == .ok }

    init(id: String, title: String, detail: String, badge: String, ok: Bool) {
        self.id = id
        self.title = title
        self.detail = detail
        self.badge = badge
        self.tone = ok ? .ok : .warn
    }

    init(id: String, title: String, detail: String, badge: String, tone: DoctorCheckTone) {
        self.id = id
        self.title = title
        self.detail = detail
        self.badge = badge
        self.tone = tone
    }
}

struct BridgeSecuritySettingsSection: View {
    @ObservedObject var projectStore: ProjectStore
    @State private var tokenRotatedMessage: String? = nil
    @State private var tokenRotatedIsError: Bool = false
    @State private var isTokenRevealed: Bool = false
    @State private var isRotatingToken: Bool = false
    @State private var copiedField: String? = nil
    @State private var isConfirmingRotate: Bool = false
    @State private var isRunningDoctor: Bool = false
    @State private var doctorOutput: String? = nil
    @State private var showRawDoctor: Bool = false
    @State private var lastCheckedAt: Date? = nil
    @State private var bridgeLatencyMs: Int? = nil
    @State private var auditSummaryText: String = "Checking…"
    @State private var checks: [DoctorCheckItem] = [
        DoctorCheckItem(id: "bridge", title: "Local sync", detail: "127.0.0.1:\(String(NaradaPaths.bridgePort))", badge: "Checking…", tone: .neutral),
        DoctorCheckItem(id: "otlp", title: "OTLP receiver", detail: "127.0.0.1:4318", badge: "Checking…", tone: .neutral),
        DoctorCheckItem(id: "agentsview", title: "AgentsView replay", detail: "127.0.0.1:8080 · Optional", badge: "Checking…", tone: .neutral),
        DoctorCheckItem(id: "ccusage", title: "ccusage CLI", detail: "Scanning PATH…", badge: "Checking…", tone: .neutral),
        DoctorCheckItem(id: "plans", title: "Capacity config", detail: "~/.narada/plans.toml", badge: "Checking…", tone: .neutral),
        DoctorCheckItem(id: "token", title: "Access token & auth", detail: "Checking permissions…", badge: "Checking…", tone: .neutral),
        DoctorCheckItem(id: "audit", title: "Activity log file", detail: "~/.narada/audit.jsonl", badge: "Checking…", tone: .neutral),
        DoctorCheckItem(id: "clis", title: "AI tool CLIs", detail: "claude · grok · agy · gemini", badge: "Checking…", tone: .neutral),
    ]
    @State private var grokTrustSummary: String = "Checking ~/.grok/trusted_folders.json…"
    @State private var grokTrustTone: DoctorCheckTone = .neutral

    private var endpointText: String {
        "127.0.0.1:\(String(NaradaPaths.bridgePort))"
    }

    private var rawToken: String? {
        guard let t = try? String(contentsOfFile: NaradaPaths.bridgeTokenPath, encoding: .utf8) else { return nil }
        let trimmed = t.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private var maskedTokenDisplay: String {
        guard let raw = rawToken else { return "Not generated" }
        if isTokenRevealed { return raw }
        let tail = String(raw.suffix(4))
        return "••••••••••••\(tail)"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            // Card 1: Local HTTP Bridge + Bearer Token
            NaradaHairlineCard(padding: 0, cornerRadius: NaradaTheme.radiusCard, fill: NaradaTheme.canvasCard) {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(alignment: .center, spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                Text("Local sync")
                                    .font(NaradaType.sectionLarge)
                                    .foregroundStyle(NaradaTheme.ink)
                                NaradaInfoTip(text: "Background Mac service that keeps file edits, approvals, and live status in sync across your AI tools. Binds strictly to 127.0.0.1.")
                            }
                            Text("Local background service for coordinating AI tools on your Mac")
                                .font(NaradaType.meta)
                                .foregroundStyle(NaradaTheme.muted)
                        }
                        Spacer(minLength: 8)
                        HStack(spacing: 6) {
                            Circle()
                                .fill(projectStore.isBridgeRunning ? NaradaTheme.success : NaradaTheme.warning)
                                .frame(width: 6, height: 6)
                            Text(projectStore.isBridgeRunning ? "Online" : "Offline")
                                .font(NaradaType.meta)
                                .foregroundStyle(projectStore.isBridgeRunning ? NaradaTheme.success : NaradaTheme.warning)
                        }
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(
                            RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                                .fill((projectStore.isBridgeRunning ? NaradaTheme.success : NaradaTheme.warning).opacity(0.12))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                                .strokeBorder((projectStore.isBridgeRunning ? NaradaTheme.success : NaradaTheme.warning).opacity(0.25), lineWidth: 1)
                        )
                    }
                    .padding(.horizontal, 18)
                    .padding(.vertical, 14)

                    NaradaHairline(subtle: false)

                    VStack(alignment: .leading, spacing: 12) {
                        LazyVGrid(
                            columns: [GridItem(.adaptive(minimum: 270), spacing: 12)],
                            spacing: 12
                        ) {
                            // Sync Address tile
                            HStack(spacing: 10) {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text("Local sync address")
                                        .font(NaradaType.meta)
                                        .foregroundStyle(NaradaTheme.muted)
                                    Text(endpointText)
                                        .font(NaradaType.monoSmall)
                                        .foregroundStyle(NaradaTheme.ink)
                                        .lineLimit(1)
                                }
                                Spacer(minLength: 6)
                                ActionButton(
                                    title: copiedField == "endpoint" ? "Copied" : "Copy",
                                    icon: copiedField == "endpoint" ? .check : .copy,
                                    kind: .secondary
                                ) {
                                    NSPasteboard.copyText(endpointText)
                                    flashCopied("endpoint")
                                }
                            }
                            .padding(12)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                            .naradaSquircle(
                                cornerRadius: NaradaTheme.radiusChrome + 2,
                                fill: NaradaTheme.chrome,
                                strokeColor: NaradaTheme.adaptiveHairline,
                                litTop: false
                            )

                            // Bearer Token tile
                            VStack(alignment: .leading, spacing: 10) {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text("Access token")
                                        .font(NaradaType.meta)
                                        .foregroundStyle(NaradaTheme.muted)
                                    Text(maskedTokenDisplay)
                                        .font(NaradaType.monoSmall)
                                        .foregroundStyle(rawToken == nil ? NaradaTheme.warning : NaradaTheme.ink)
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                        .textSelection(.enabled)
                                }

                                HStack(spacing: 6) {
                                    if rawToken != nil {
                                        ActionButton(
                                            title: isTokenRevealed ? "Hide" : "Reveal",
                                            icon: isTokenRevealed ? .eyeSlash : .eye,
                                            kind: .ghost
                                        ) {
                                            withAnimation(Motion.micro) { isTokenRevealed.toggle() }
                                        }
                                        ActionButton(
                                            title: copiedField == "token" ? "Copied" : "Copy",
                                            icon: copiedField == "token" ? .check : .copy,
                                            kind: .secondary
                                        ) {
                                            if let raw = rawToken {
                                                NSPasteboard.copyText(raw)
                                                flashCopied("token")
                                            }
                                        }
                                    }
                                    if !isConfirmingRotate {
                                        ActionButton(
                                            title: isRotatingToken ? "Rotating…" : "Rotate",
                                            icon: .arrowsClockwise,
                                            kind: .secondary
                                        ) {
                                            isConfirmingRotate = true
                                        }
                                        .disabled(isRotatingToken)
                                    }
                                    Spacer(minLength: 0)
                                }
                            }
                            .padding(12)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                            .naradaSquircle(
                                cornerRadius: NaradaTheme.radiusChrome + 2,
                                fill: NaradaTheme.chrome,
                                strokeColor: NaradaTheme.adaptiveHairline,
                                litTop: false
                            )
                        }

                        if isConfirmingRotate {
                            HStack(spacing: 10) {
                                Text("Rotate the local bearer token? Existing CLI sessions will re-read the new token file.")
                                    .font(NaradaType.meta)
                                    .foregroundStyle(NaradaTheme.body)
                                Spacer(minLength: 8)
                                ActionButton(title: "Cancel", kind: .ghost) {
                                    isConfirmingRotate = false
                                }
                                ActionButton(title: "Confirm rotate", kind: .destructive) {
                                    rotateToken()
                                }
                            }
                            .padding(10)
                            .naradaSquircle(
                                cornerRadius: NaradaTheme.radiusChrome,
                                fill: NaradaTheme.danger.opacity(0.08),
                                strokeColor: NaradaTheme.danger.opacity(0.28),
                                litTop: false
                            )
                        }

                        if let msg = tokenRotatedMessage, !msg.isEmpty {
                            Text(msg)
                                .font(NaradaType.meta)
                                .foregroundStyle(tokenRotatedIsError ? NaradaTheme.danger : NaradaTheme.success)
                        }
                    }
                    .padding(18)
                }
            }

            // Card 2: Security & Audit Log
            NaradaHairlineCard(padding: 0, cornerRadius: NaradaTheme.radiusCard, fill: NaradaTheme.canvasCard) {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(alignment: .center, spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                Text("Security & Activity history")
                                    .font(NaradaType.sectionLarge)
                                    .foregroundStyle(NaradaTheme.ink)
                                NaradaInfoTip(text: "Local append-only activity log recording sign-in checks, AI tool actions, and SHA-256 token fingerprints.")
                            }
                            Text("Records security checks, tool actions, and key fingerprints")
                                .font(NaradaType.meta)
                                .foregroundStyle(NaradaTheme.muted)
                        }
                        Spacer(minLength: 8)
                        Text(auditSummaryText)
                            .font(NaradaType.mono)
                            .monospacedDigit()
                            .foregroundStyle(NaradaTheme.muted)
                    }
                    .padding(.horizontal, 18)
                    .padding(.vertical, 14)

                    NaradaHairline(subtle: false)

                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Activity log path")
                                .font(NaradaType.bodyEmphasis)
                                .foregroundStyle(NaradaTheme.ink)
                            Text("Append-only local history · never leaves your Mac")
                                .font(NaradaType.meta)
                                .foregroundStyle(NaradaTheme.muted)
                        }
                        Spacer(minLength: 8)
                        Text("~/.narada/audit.jsonl")
                            .font(NaradaType.monoSmall)
                            .foregroundStyle(NaradaTheme.body)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .naradaSquircle(
                                cornerRadius: NaradaTheme.radiusChrome,
                                fill: NaradaTheme.chrome,
                                strokeColor: NaradaTheme.adaptiveHairline,
                                litTop: false
                            )
                        ActionButton(
                            title: copiedField == "audit" ? "Copied" : "Copy",
                            icon: copiedField == "audit" ? .check : .copy,
                            kind: .secondary
                        ) {
                            NSPasteboard.copyText("~/.narada/audit.jsonl")
                            flashCopied("audit")
                        }
                    }
                    .padding(18)
                }
            }

            // Card 3: Observability Doctor
            NaradaHairlineCard(padding: 0, cornerRadius: NaradaTheme.radiusCard, fill: NaradaTheme.canvasCard) {
                VStack(alignment: .leading, spacing: 0) {
                    ViewThatFits(in: .horizontal) {
                        HStack(alignment: .center, spacing: 12) {
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 6) {
                                    Text("Observability Doctor")
                                        .font(NaradaType.sectionLarge)
                                        .foregroundStyle(NaradaTheme.ink)
                                    NaradaInfoTip(text: "Checks local sync (127.0.0.1:4040), optional OTLP receiver (127.0.0.1:4318), AgentsView replay (127.0.0.1:8080), ccusage CLI, plans.toml, access token, activity log, AI tool CLIs (claude, grok, agy, gemini), and Grok trusted folders.")
                                }
                                Text("Verify local sync, OTLP telemetry, git hooks, and installed AI tools")
                                    .font(NaradaType.meta)
                                    .foregroundStyle(NaradaTheme.muted)
                            }
                            Spacer(minLength: 8)
                            if let lastCheckedAt {
                                Text("Last checked \(NaradaTimeFormat.human(lastCheckedAt))")
                                    .font(NaradaType.meta)
                                    .foregroundStyle(NaradaTheme.muted)
                            }
                            ActionButton(
                                title: isRunningDoctor ? "Checking…" : "Run health check",
                                icon: .stethoscope,
                                kind: .primary
                            ) {
                                runDoctor()
                            }
                            .disabled(isRunningDoctor)
                        }

                        VStack(alignment: .leading, spacing: 10) {
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 6) {
                                    Text("Observability Doctor")
                                        .font(NaradaType.sectionLarge)
                                        .foregroundStyle(NaradaTheme.ink)
                                    NaradaInfoTip(text: "Checks local sync (127.0.0.1:4040), optional OTLP receiver (127.0.0.1:4318), AgentsView replay (127.0.0.1:8080), ccusage CLI, plans.toml, access token, activity log, AI tool CLIs (claude, grok, agy, gemini), and Grok trusted folders.")
                                }
                                Text("Verify local sync, OTLP telemetry, git hooks, and installed AI tools")
                                    .font(NaradaType.meta)
                                    .foregroundStyle(NaradaTheme.muted)
                            }
                            HStack(spacing: 10) {
                                ActionButton(
                                    title: isRunningDoctor ? "Checking…" : "Run health check",
                                    icon: .stethoscope,
                                    kind: .primary
                                ) {
                                    runDoctor()
                                }
                                .disabled(isRunningDoctor)

                                if let lastCheckedAt {
                                    Text("Last checked \(NaradaTimeFormat.human(lastCheckedAt))")
                                        .font(NaradaType.meta)
                                        .foregroundStyle(NaradaTheme.muted)
                                }
                                Spacer(minLength: 0)
                            }
                        }
                    }
                    .padding(.horizontal, 18)
                    .padding(.vertical, 14)

                    NaradaHairline(subtle: false)

                    LazyVGrid(
                        columns: [
                            GridItem(.flexible(), spacing: 10),
                            GridItem(.flexible(), spacing: 10),
                        ],
                        spacing: 10
                    ) {
                        ForEach(checks) { item in
                            let toneColor: Color = switch item.tone {
                            case .ok: NaradaTheme.success
                            case .warn: NaradaTheme.warning
                            case .neutral: NaradaTheme.muted
                            }
                            let toneIcon: NaradaIconName = switch item.tone {
                            case .ok: .checkCircle
                            case .warn: .warning
                            case .neutral: .info
                            }
                            HStack(alignment: .center, spacing: 10) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.title)
                                        .font(NaradaType.bodyEmphasis)
                                        .foregroundStyle(NaradaTheme.ink)
                                        .lineLimit(1)
                                    Text(item.detail)
                                        .font(NaradaType.mono)
                                        .foregroundStyle(NaradaTheme.muted)
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                }
                                Spacer(minLength: 6)
                                HStack(spacing: 4) {
                                    NaradaIcon(toneIcon, size: NaradaIconSize.small)
                                    Text(item.badge)
                                        .font(NaradaType.meta)
                                        .lineLimit(1)
                                }
                                .foregroundStyle(toneColor)
                            }
                            .padding(12)
                            .naradaSquircle(
                                cornerRadius: NaradaTheme.radiusChrome + 2,
                                fill: NaradaTheme.chrome,
                                strokeColor: NaradaTheme.adaptiveHairline,
                                litTop: false
                            )
                        }
                    }
                    .padding(.horizontal, 18)
                    .padding(.top, 18)
                    .padding(.bottom, 12)

                    // Grok trusted folders note (/hooks-trust)
                    HStack(alignment: .center, spacing: 10) {
                        NaradaIcon(grokTrustTone == .ok ? .checkCircle : .info, size: NaradaIconSize.small)
                            .foregroundStyle(grokTrustTone == .ok ? NaradaTheme.success : NaradaTheme.warning)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Grok trusted folders")
                                .font(NaradaType.bodyEmphasis)
                                .foregroundStyle(NaradaTheme.ink)
                            Text(grokTrustSummary)
                                .font(NaradaType.meta)
                                .foregroundStyle(NaradaTheme.muted)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: 8)
                        NaradaCommandChip(command: "/hooks-trust")
                    }
                    .padding(12)
                    .naradaSquircle(
                        cornerRadius: NaradaTheme.radiusChrome + 2,
                        fill: NaradaTheme.chrome,
                        strokeColor: NaradaTheme.adaptiveHairline,
                        litTop: false
                    )
                    .padding(.horizontal, 18)
                    .padding(.bottom, 18)

                    if let doctorOutput, !doctorOutput.isEmpty {
                        NaradaHairline(subtle: true)
                        VStack(alignment: .leading, spacing: 10) {
                            Button {
                                withAnimation(Motion.micro) { showRawDoctor.toggle() }
                            } label: {
                                HStack(spacing: 6) {
                                    NaradaIcon(showRawDoctor ? .caretDown : .caretRight, size: 11)
                                    Text(showRawDoctor ? "Hide raw health check output" : "View raw health check output")
                                        .font(NaradaType.legend)
                                }
                                .foregroundStyle(NaradaTheme.body)
                            }
                            .buttonStyle(.plain)

                            if showRawDoctor {
                                ScrollView {
                                    Text(doctorOutput)
                                        .font(NaradaType.mono)
                                        .foregroundStyle(NaradaTheme.body)
                                        .textSelection(.enabled)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                }
                                .frame(maxHeight: 160)
                                .padding(12)
                                .naradaSquircle(
                                    cornerRadius: NaradaTheme.radiusChrome,
                                    fill: NaradaTheme.chrome,
                                    strokeColor: NaradaTheme.adaptiveHairline,
                                    litTop: false
                                )
                            }
                        }
                        .padding(.horizontal, 18)
                        .padding(.vertical, 12)
                        .background(NaradaTheme.chrome.opacity(0.45))
                    }
                }
            }
        }
        .environment(\.naradaHubChrome, true)
        .onAppear {
            refreshChecks()
            loadAuditSummary()
        }
    }

    private func flashCopied(_ key: String) {
        NaradaSound.shared.play(.copy)
        copiedField = key
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_400_000_000)
            if copiedField == key { copiedField = nil }
        }
    }

    private func loadAuditSummary() {
        let auditPath = "\(NaradaPaths.naradaHome)/audit.jsonl"
        Task {
            let summary = await Task.detached {
                SettingsBackgroundOps.auditLogSummary(at: auditPath)
            }.value
            await MainActor.run {
                auditSummaryText = summary
            }
        }
    }

    private func rotateToken() {
        isConfirmingRotate = false
        isRotatingToken = true
        tokenRotatedMessage = nil
        tokenRotatedIsError = false
        let binary = NaradaPaths.naradaCLIBinary
        let bun = NaradaPaths.bun
        let cliScript = NaradaPaths.cli
        let exportDir = NaradaPaths.vault
        Task {
            let res = await Task.detached {
                SettingsBackgroundOps.runCLI(
                    ["token", "rotate"],
                    binary: binary,
                    bun: bun,
                    cliScript: cliScript,
                    exportDir: exportDir
                )
            }.value
            await MainActor.run {
                isTokenRevealed = false
                isRotatingToken = false
                if res.status == 0 {
                    tokenRotatedIsError = false
                    tokenRotatedMessage = "Token rotated"
                    NaradaSound.shared.play(.complete)
                } else {
                    // Never echo raw CLI output for secret-rotation failures
                    tokenRotatedIsError = true
                    tokenRotatedMessage = "Could not rotate token (exit \(res.status))"
                    NaradaSound.shared.play(.error)
                }
                refreshChecks()
            }
        }
    }

    private func refreshChecks() {
        let tokenPath = NaradaPaths.bridgeTokenPath
        let tokenPresent = rawToken != nil
        let auditPath = "\(NaradaPaths.naradaHome)/audit.jsonl"
        let naradaHome = NaradaPaths.naradaHome
        let plansPath = "\(naradaHome)/plans.toml"
        let grokTrustPath = "\(NaradaPaths.home)/.grok/trusted_folders.json"
        let searchDirs = NaradaPaths.defaultSearchDirs
        let bridgeOnline = projectStore.isBridgeRunning
        let latencyMs = bridgeLatencyMs
        let endpoint = endpointText
        let requiredCLIs = ["claude", "grok", "agy", "gemini"]

        Task {
            let snapshot = await Task.detached {
                let fm = FileManager.default
                let tokenExists = fm.fileExists(atPath: tokenPath) && tokenPresent
                let tokenMode = tokenExists ? SettingsBackgroundOps.posixModeOctal(at: tokenPath) : nil
                let auditWritable = fm.fileExists(atPath: auditPath)
                    ? fm.isWritableFile(atPath: auditPath)
                    : fm.isWritableFile(atPath: naradaHome)
                let otlpMs = SettingsBackgroundOps.probeLocalPortMs(port: 4318)
                let agentsViewMs = SettingsBackgroundOps.probeLocalPortMs(port: 8080)
                let ccusagePath = SettingsBackgroundOps.findExecutablePath(name: "ccusage", searchDirs: searchDirs)
                let plansInfo = SettingsBackgroundOps.checkPlansToml(at: plansPath)
                let foundCLIs = SettingsBackgroundOps.detectCLIBinaries(names: requiredCLIs, searchDirs: searchDirs)
                let grokTrust = SettingsBackgroundOps.checkGrokTrustedFolders(at: grokTrustPath)
                return (tokenExists, tokenMode, auditWritable, otlpMs, agentsViewMs, ccusagePath, plansInfo, foundCLIs, grokTrust)
            }.value

            await MainActor.run {
                let bridgeDetail: String
                if bridgeOnline {
                    if let ms = latencyMs {
                        bridgeDetail = "\(endpoint) · \(ms) ms"
                    } else {
                        bridgeDetail = "\(endpoint) · online"
                    }
                } else {
                    bridgeDetail = "\(endpoint) · offline"
                }

                let otlpDetail: String
                let otlpBadge: String
                let otlpTone: DoctorCheckTone
                if let ms = snapshot.3 {
                    otlpDetail = "127.0.0.1:4318 · \(ms) ms"
                    otlpBadge = "Active"
                    otlpTone = .ok
                } else {
                    otlpDetail = "127.0.0.1:4318 · Optional (offline)"
                    otlpBadge = "Not running"
                    otlpTone = .neutral
                }

                let avDetail: String
                let avBadge: String
                let avTone: DoctorCheckTone
                if let ms = snapshot.4 {
                    avDetail = "127.0.0.1:8080 · \(ms) ms"
                    avBadge = "Online"
                    avTone = .ok
                } else {
                    avDetail = "127.0.0.1:8080 · Optional"
                    avBadge = "Not running"
                    avTone = .neutral
                }

                let ccusageDetail = snapshot.5.map { SettingsBackgroundOps.abbreviateHomePath($0) } ?? "not found on PATH"
                let ccusageBadge = snapshot.5 != nil ? "Installed" : "Missing"
                let ccusageTone: DoctorCheckTone = snapshot.5 != nil ? .ok : .neutral

                let plansDetail: String
                let plansBadge: String
                let plansTone: DoctorCheckTone
                if snapshot.6.exists {
                    let countLabel = snapshot.6.planCount == 1 ? "1 plan" : "\(snapshot.6.planCount) plans"
                    plansDetail = snapshot.6.planCount > 0 ? "~/.narada/plans.toml · \(countLabel)" : "~/.narada/plans.toml · present"
                    plansBadge = "Valid"
                    plansTone = .ok
                } else {
                    plansDetail = "~/.narada/plans.toml · missing"
                    plansBadge = "Optional"
                    plansTone = .neutral
                }

                let grokInstalled = snapshot.7.contains("grok")
                if snapshot.8.exists {
                    let folderWord = snapshot.8.count == 1 ? "1 folder" : "\(snapshot.8.count) folders"
                    grokTrustSummary = "~/.grok/trusted_folders.json (\(folderWord)). Run /hooks-trust inside Grok for any new repo so hooks fire."
                    grokTrustTone = snapshot.8.count > 0 ? .ok : .warn
                } else if grokInstalled {
                    grokTrustSummary = "~/.grok/trusted_folders.json not found yet. Run /hooks-trust inside Grok to trust a repo and enable hooks."
                    grokTrustTone = .warn
                } else {
                    grokTrustSummary = "Grok CLI not detected. When installed, run /hooks-trust inside Grok to trust each repo."
                    grokTrustTone = .neutral
                }

                checks = [
                    DoctorCheckItem(
                        id: "bridge",
                        title: "Local sync",
                        detail: bridgeDetail,
                        badge: bridgeOnline ? "Healthy" : "Offline",
                        tone: bridgeOnline ? .ok : .warn
                    ),
                    DoctorCheckItem(
                        id: "otlp",
                        title: "OTLP receiver",
                        detail: otlpDetail,
                        badge: otlpBadge,
                        tone: otlpTone
                    ),
                    DoctorCheckItem(
                        id: "agentsview",
                        title: "AgentsView replay",
                        detail: avDetail,
                        badge: avBadge,
                        tone: avTone
                    ),
                    DoctorCheckItem(
                        id: "ccusage",
                        title: "ccusage CLI",
                        detail: ccusageDetail,
                        badge: ccusageBadge,
                        tone: ccusageTone
                    ),
                    DoctorCheckItem(
                        id: "plans",
                        title: "Capacity config",
                        detail: plansDetail,
                        badge: plansBadge,
                        tone: plansTone
                    ),
                    DoctorCheckItem(
                        id: "token",
                        title: "Access token & auth",
                        detail: snapshot.0 ? "present · mode \(snapshot.1 ?? "600")" : "missing token file",
                        badge: snapshot.0 ? "Valid" : "Missing",
                        tone: snapshot.0 ? .ok : .warn
                    ),
                    DoctorCheckItem(
                        id: "audit",
                        title: "Activity log file",
                        detail: snapshot.2 ? "~/.narada/audit.jsonl · writable" : "not writable",
                        badge: snapshot.2 ? "OK" : "Check",
                        tone: snapshot.2 ? .ok : .warn
                    ),
                    DoctorCheckItem(
                        id: "clis",
                        title: "AI tool CLIs",
                        detail: snapshot.7.isEmpty ? "claude, grok, agy, gemini missing" : snapshot.7.joined(separator: " · "),
                        badge: "\(snapshot.7.count)/\(requiredCLIs.count) ready",
                        tone: snapshot.7.isEmpty ? .warn : .ok
                    ),
                ]
            }
        }
    }

    private func runDoctor() {
        isRunningDoctor = true
        let binary = NaradaPaths.naradaCLIBinary
        let bun = NaradaPaths.bun
        let cliScript = NaradaPaths.cli
        let exportDir = NaradaPaths.vault
        let port = NaradaPaths.bridgePort
        Task {
            await projectStore.syncBridgeStatus()
            let latency = await SettingsBackgroundOps.measureBridgeHealthMs(port: port)
            let res = await Task.detached {
                SettingsBackgroundOps.runCLI(
                    ["doctor"],
                    binary: binary,
                    bun: bun,
                    cliScript: cliScript,
                    exportDir: exportDir
                )
            }.value
            await MainActor.run {
                bridgeLatencyMs = latency
                doctorOutput = res.output
                showRawDoctor = false
                lastCheckedAt = Date()
                refreshChecks()
                loadAuditSummary()
                isRunningDoctor = false
                NaradaSound.shared.play(res.status == 0 ? .complete : .error)
            }
        }
    }
}

// MARK: - 5. About Section

struct AboutSettingsSection: View {
    @ObservedObject var projectStore: ProjectStore

    private var shortVersion: String {
        (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? projectStore.appVersion
    }

    private var buildNumber: String? {
        guard let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String,
              !build.isEmpty,
              build != shortVersion else { return nil }
        return build
    }

    private var versionBadgeText: String {
        if let buildNumber {
            return "v\(shortVersion) (\(buildNumber))"
        }
        return "v\(shortVersion)"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            // Card 1: Brand identity, version, and harmonic wave strip
            NaradaHairlineCard(padding: 0, cornerRadius: NaradaTheme.radiusCard, fill: NaradaTheme.canvasCard) {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(alignment: .center, spacing: 16) {
                        KartalAppIcon(size: 56, cornerRadius: NaradaTheme.radiusCard)

                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 8) {
                                Text("Narada")
                                    .font(.system(size: 16, weight: .semibold))
                                    .tracking(-0.2)
                                    .foregroundStyle(NaradaTheme.ink)
                                Text(versionBadgeText)
                                    .font(NaradaType.mono)
                                    .monospacedDigit()
                                    .foregroundStyle(NaradaTheme.body)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 2)
                                    .naradaSquircle(
                                        cornerRadius: NaradaTheme.radiusChrome,
                                        fill: NaradaTheme.canvasSoft,
                                        strokeColor: NaradaTheme.adaptiveHairline,
                                        litTop: false
                                    )
                            }
                            Text("Shared project context & coordination for local AI tools")
                                .font(NaradaType.body)
                                .foregroundStyle(NaradaTheme.body)
                        }

                        Spacer(minLength: 12)

                        ActionButton(title: "Open setup wizard", kind: .secondary) {
                            NaradaSound.shared.play(.select)
                            projectStore.isShowingWelcomeWizard = true
                        }
                    }
                    .padding(20)

                    NaradaHairline(subtle: true)

                    HarmonicWaveStrip(height: 22, tint: NaradaTheme.accent)
                        .padding(.horizontal, 20)
                        .padding(.vertical, 4)
                        .background(NaradaTheme.chrome.opacity(0.4))
                }
            }

            // Card 2: Origin & Philosophy + local-first privacy facts
            NaradaHairlineCard(padding: 0, cornerRadius: NaradaTheme.radiusCard, fill: NaradaTheme.canvasCard) {
                VStack(alignment: .leading, spacing: 0) {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(spacing: 10) {
                            KartalHarmonicEmblem(size: 32, tint: NaradaTheme.accent)
                            Text("Origin & Philosophy")
                                .font(NaradaType.sectionLarge)
                                .foregroundStyle(NaradaTheme.ink)
                        }

                        Text("Named after **Sage Narada**, the wandering messenger who travels between worlds carrying the right message at the right moment so every listener stays in sync.")
                            .font(NaradaType.body)
                            .foregroundStyle(NaradaTheme.body)
                            .lineSpacing(3)
                            .fixedSize(horizontal: false, vertical: true)

                        Text("In his hands, Narada clasps paired wooden **kartal** clappers with brass **manjira** cymbals — bringing them together to create a clear, resonant chime whenever he speaks *“Narayana, Narayana.”* The app icon reimagines those clappers joined by converging harmonic threads: bringing independent AI tools into shared context, memory, and rhythm on your Mac.")
                            .font(NaradaType.body)
                            .foregroundStyle(NaradaTheme.body)
                            .lineSpacing(3)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(20)

                    NaradaHairline(subtle: false)

                    LazyVGrid(
                        columns: [
                            GridItem(.flexible(), spacing: 16),
                            GridItem(.flexible(), spacing: 16),
                            GridItem(.flexible(), spacing: 16),
                        ],
                        spacing: 12
                    ) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Architecture")
                                .font(NaradaType.meta)
                                .foregroundStyle(NaradaTheme.muted)
                            Text("Local-first · macOS Native")
                                .font(NaradaType.bodyEmphasis)
                                .foregroundStyle(NaradaTheme.ink)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)

                        VStack(alignment: .leading, spacing: 3) {
                            Text("Sync endpoint")
                                .font(NaradaType.meta)
                                .foregroundStyle(NaradaTheme.muted)
                            Text("127.0.0.1:\(String(NaradaPaths.bridgePort))")
                                .font(NaradaType.monoSmall)
                                .foregroundStyle(NaradaTheme.ink)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)

                        VStack(alignment: .leading, spacing: 3) {
                            Text("Privacy")
                                .font(NaradaType.meta)
                                .foregroundStyle(NaradaTheme.muted)
                            Text("SQLite WAL · Zero cloud calls")
                                .font(NaradaType.bodyEmphasis)
                                .foregroundStyle(NaradaTheme.success)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(.horizontal, 20)
                    .padding(.vertical, 14)

                    NaradaHairline(subtle: true)

                    HStack(spacing: 12) {
                        Text("Local data directory")
                            .font(NaradaType.meta)
                            .foregroundStyle(NaradaTheme.muted)
                        Text(NaradaPaths.naradaHome)
                            .font(NaradaType.mono)
                            .foregroundStyle(NaradaTheme.body)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer(minLength: 8)
                        ActionButton(title: "Reveal in Finder", icon: .folderOpen, kind: .secondary) {
                            NSWorkspace.shared.open(URL(fileURLWithPath: NaradaPaths.naradaHome))
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.vertical, 12)
                    .background(NaradaTheme.chrome.opacity(0.4))
                }
            }
        }
        .environment(\.naradaHubChrome, true)
    }
}
