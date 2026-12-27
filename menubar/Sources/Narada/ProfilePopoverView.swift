import AppKit
import SwiftUI

/// Fixed 340×360 Profile & Workspace popover matching Stitch `ProfilePopover.html`.
/// Derived strictly from local macOS identity and live Narada state — never fabricates
/// cloud accounts, billing tiers, or non-existent multi-workspace switching.
struct ProfilePopoverView: View {
    @ObservedObject var projectStore: ProjectStore
    @ObservedObject var hubStore: HubStore
    let onDismiss: () -> Void

    @State private var hoveredRow: String? = nil

    private var displayName: String {
        let full = NSFullUserName().trimmingCharacters(in: .whitespacesAndNewlines)
        if !full.isEmpty { return full }
        let user = NSUserName().trimmingCharacters(in: .whitespacesAndNewlines)
        return user.isEmpty ? "Local User" : user
    }

    private var userInitial: String {
        let trimmed = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.first.map { String($0).uppercased() } ?? "N"
    }

    private var localHandle: String {
        let user = NSUserName().trimmingCharacters(in: .whitespacesAndNewlines)
        return user.isEmpty ? "local.mac" : "\(user)@local.mac"
    }

    private var shortVaultPath: String {
        let home = NSHomeDirectory()
        let path = NaradaPaths.vault
        if path.hasPrefix(home) {
            return "~" + path.dropFirst(home.count)
        }
        return path
    }

    private var readyAgentsCount: Int {
        hubStore.agents.filter { $0.installed && $0.registered }.count
    }

    private var aiToolsTab: AppSettingsTab? {
        AppSettingsTab.allCases.first {
            let name = $0.rawValue.lowercased()
            return name.contains("ai") || name.contains("agent")
        }
    }

    private var activeAppearance: NaradaAppearance {
        if projectStore.appearanceMode == .parchment { return .light }
        return projectStore.appearanceMode
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Identity Header
            HStack(spacing: 10) {
                Text(userInitial)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(NaradaTheme.ink)
                    .frame(width: 36, height: 36)
                    .background(
                        Circle()
                            .fill(NaradaTheme.canvasCard)
                    )
                    .overlay(
                        Circle()
                            .strokeBorder(NaradaTheme.adaptiveHairlineStrong, lineWidth: 1)
                    )
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 2) {
                    Text(displayName)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(NaradaTheme.ink)
                        .lineLimit(1)
                        .truncationMode(.tail)

                    Text(localHandle)
                        .font(NaradaType.meta)
                        .foregroundStyle(NaradaTheme.muted)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }

                Spacer(minLength: 6)

                HStack(spacing: 5) {
                    Circle()
                        .fill(projectStore.isBridgeRunning ? NaradaTheme.success : NaradaTheme.warning)
                        .frame(width: 6, height: 6)
                    Text(projectStore.isBridgeRunning ? "Synced" : "Offline")
                        .font(NaradaType.legend)
                        .foregroundStyle(projectStore.isBridgeRunning ? NaradaTheme.success : NaradaTheme.warning)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(
                    RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                        .fill((projectStore.isBridgeRunning ? NaradaTheme.success : NaradaTheme.warning).opacity(0.14))
                )
            }
            .padding(.horizontal, 8)
            .padding(.top, 6)
            .padding(.bottom, 12)

            NaradaHairline(subtle: false)

            // Workspace section (single real local root — no fake Work workspace switcher)
            VStack(alignment: .leading, spacing: 6) {
                Text("Workspace")
                    .font(NaradaType.legend)
                    .foregroundStyle(NaradaTheme.muted)
                    .padding(.horizontal, 8)

                // Active Personal workspace card
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Personal")
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(NaradaTheme.ink)
                        Text("\(projectStore.projects.count) local project\(projectStore.projects.count == 1 ? "" : "s") · \(shortVaultPath)")
                            .font(NaradaType.meta)
                            .foregroundStyle(NaradaTheme.muted)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    Spacer(minLength: 6)
                    Circle()
                        .fill(NaradaTheme.accent)
                        .frame(width: 7, height: 7)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 9)
                .naradaSquircle(
                    cornerRadius: NaradaTheme.radiusMd,
                    fill: NaradaTheme.canvasCard,
                    strokeColor: NaradaTheme.adaptiveHairlineStrong,
                    litTop: false
                )

                // Real local action: open setup wizard (mirrors EmptyProjects.html popover)
                Button {
                    NaradaSound.shared.play(.select)
                    onDismiss()
                    projectStore.isShowingWelcomeWizard = true
                } label: {
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Setup wizard")
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundStyle(NaradaTheme.body)
                            Text("Check bridge, AI tools, and folders")
                                .font(NaradaType.meta)
                                .foregroundStyle(NaradaTheme.muted)
                        }
                        Spacer(minLength: 6)
                        NaradaIcon(.caretRight, size: NaradaIconSize.small)
                            .foregroundStyle(NaradaTheme.muted)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .background(
                        RoundedRectangle(cornerRadius: NaradaTheme.radiusMd, style: .continuous)
                            .fill(hoveredRow == "wizard" ? NaradaTheme.hoverWash : Color.clear)
                    )
                    .contentShape(RoundedRectangle(cornerRadius: NaradaTheme.radiusMd, style: .continuous))
                }
                .buttonStyle(.plain)
                .onHover { hoveredRow = $0 ? "wizard" : (hoveredRow == "wizard" ? nil : hoveredRow) }
            }
            .padding(.vertical, 12)

            Spacer(minLength: 0)

            NaradaHairline(subtle: false)

            // Quick links & Appearance switcher
            VStack(alignment: .leading, spacing: 4) {
                Button {
                    NaradaSound.shared.play(.select)
                    onDismiss()
                    hubStore.showSettings(tab: aiToolsTab)
                } label: {
                    HStack {
                        Text("Connected AI tools")
                            .font(NaradaType.chrome)
                            .foregroundStyle(NaradaTheme.body)
                        Spacer()
                        Text(hubStore.agents.isEmpty ? "Check" : "\(readyAgentsCount) ready")
                            .font(NaradaType.mono)
                            .monospacedDigit()
                            .foregroundStyle(NaradaTheme.muted)
                    }
                    .padding(.horizontal, 10)
                    .frame(height: 30)
                    .background(
                        RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                            .fill(hoveredRow == "tools" ? NaradaTheme.hoverWash : Color.clear)
                    )
                    .contentShape(RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous))
                }
                .buttonStyle(.plain)
                .onHover { hoveredRow = $0 ? "tools" : (hoveredRow == "tools" ? nil : hoveredRow) }

                // Appearance row: System / Dark / Light wired to projectStore.setAppearance
                HStack(spacing: 8) {
                    Text("Appearance")
                        .font(NaradaType.chrome)
                        .foregroundStyle(NaradaTheme.body)

                    Spacer(minLength: 4)

                    HStack(spacing: 2) {
                        ForEach([NaradaAppearance.system, .dark, .light], id: \.self) { mode in
                            let selected = activeAppearance == mode
                            Button {
                                NaradaSound.shared.play(.toggle)
                                projectStore.setAppearance(mode)
                            } label: {
                                Text(mode.label)
                                    .font(NaradaType.legend)
                                    .foregroundStyle(selected ? NaradaTheme.ink : NaradaTheme.muted)
                                    .padding(.horizontal, 8)
                                    .frame(height: 22)
                                    .background(
                                        RoundedRectangle(cornerRadius: NaradaTheme.radiusSm, style: .continuous)
                                            .fill(selected ? NaradaTheme.canvasCard : Color.clear)
                                            .overlay(
                                                RoundedRectangle(cornerRadius: NaradaTheme.radiusSm, style: .continuous)
                                                    .strokeBorder(selected ? NaradaTheme.adaptiveHairlineStrong : Color.clear, lineWidth: 1)
                                            )
                                    )
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(selected ? [.isSelected] : [])
                        }
                    }
                    .padding(2)
                    .background(
                        RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                            .fill(NaradaTheme.chrome)
                            .overlay(
                                RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                                    .strokeBorder(NaradaTheme.adaptiveHairline, lineWidth: 1)
                            )
                    )
                }
                .padding(.horizontal, 10)
                .frame(height: 32)

                Button {
                    NaradaSound.shared.play(.select)
                    onDismiss()
                    hubStore.showSettings()
                } label: {
                    HStack {
                        Text("Settings")
                            .font(NaradaType.chrome)
                            .foregroundStyle(NaradaTheme.ink)
                        Spacer()
                        NaradaKeycap(label: "⌘,")
                    }
                    .padding(.horizontal, 10)
                    .frame(height: 30)
                    .background(
                        RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                            .fill(hoveredRow == "settings" ? NaradaTheme.hoverWash : Color.clear)
                    )
                    .contentShape(RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous))
                }
                .buttonStyle(.plain)
                .onHover { hoveredRow = $0 ? "settings" : (hoveredRow == "settings" ? nil : hoveredRow) }
            }
            .padding(.top, 8)
        }
        .padding(12)
        .frame(width: NaradaLayout.profilePopoverWidth, height: NaradaLayout.profilePopoverHeight)
        .background(NaradaTheme.canvasSoft)
    }
}
