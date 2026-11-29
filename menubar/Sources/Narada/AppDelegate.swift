import AppKit
import SwiftUI
import UserNotifications

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate, UNUserNotificationCenterDelegate {
    static weak var shared: AppDelegate?

    static let approvalCategoryIdentifier = "narada.approval"
    static let approveActionIdentifier = "APPROVE"
    static let denyActionIdentifier = "DENY"

    static func makeApprovalCategory() -> UNNotificationCategory {
        let approveAction = UNNotificationAction(
            identifier: approveActionIdentifier,
            title: "Approve",
            options: [.authenticationRequired]
        )
        let denyAction = UNNotificationAction(
            identifier: denyActionIdentifier,
            title: "Deny",
            options: [.destructive]
        )
        return UNNotificationCategory(
            identifier: approvalCategoryIdentifier,
            actions: [approveAction, denyAction],
            intentIdentifiers: [],
            options: [.customDismissAction]
        )
    }

    var statusItem: NSStatusItem!
    var popover: NSPopover!
    var store: ProjectStore!
    private var eventMonitor: Any?
    private var termSource: DispatchSourceSignal?

    func applicationDidFinishLaunching(_ notification: Notification) {
        SingleInstance.enforce()
        AppDelegate.shared = self
        store = ProjectStore()
        installTerminationTrap()
        setupMainMenu()
        updateActivationPolicy()

        // Enforce x.ai dark theme on all windows globally.
        NSApp.appearance = NSAppearance(named: .darkAqua)

        UNUserNotificationCenter.current().delegate = self
        UNUserNotificationCenter.current().setNotificationCategories([Self.makeApprovalCategory()])

        let popover = NSPopover()
        popover.behavior = .transient
        popover.animates = false
        popover.contentSize = NSSize(width: NaradaTheme.popoverWidth, height: NaradaTheme.popoverHeight)
        popover.contentViewController = NSHostingController(rootView: HubView(store: store))
        self.popover = popover

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem.button {
            let img = menubarMarkImage()
            img.accessibilityDescription = "Narada"
            button.image = img
            button.action = #selector(handleStatusItemClick(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            button.target = self
        }

        eventMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            guard let self, self.popover.isShown, self.store.isPopoverPinned != true else { return }
            self.popover.performClose(nil)
        }

        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.popover.isShown, event.keyCode == 53 else { return event }
            if self.store.dismissLayer() {
                return nil
            }
            self.popover.performClose(nil)
            return nil
        }

        // First run check: if welcome wizard not completed and no projects exist, open Hub with wizard
        let welcomeCompleted = UserDefaults.standard.bool(forKey: "narada.welcomeWizardCompleted")
        if !welcomeCompleted && store.projects.isEmpty {
            UserDefaults.standard.set(true, forKey: "narada.hasLaunchedBefore")
            openHubAction()
            store.isShowingWelcomeWizard = true
        } else {
            let hasLaunched = UserDefaults.standard.bool(forKey: "narada.hasLaunchedBefore")
            if !hasLaunched || store.projects.isEmpty || CommandLine.arguments.contains("--open-hub") {
                UserDefaults.standard.set(true, forKey: "narada.hasLaunchedBefore")
                openHubAction()
            }
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        openHubAction()
        return true
    }

    func updateActivationPolicy(hubWindowOpen: Bool? = nil) {
        let isHubOpen = hubWindowOpen ?? (store?.hubWindowController?.window?.isVisible == true)
        let isSettingsOpen = store?.settingsWindowController?.window?.isVisible == true
        let shouldBeRegular = (store?.showInDock == true) || isHubOpen || isSettingsOpen
        if shouldBeRegular {
            if NSApp.activationPolicy() != .regular {
                NSApp.setActivationPolicy(.regular)
            }
        } else {
            if NSApp.activationPolicy() != .accessory {
                NSApp.setActivationPolicy(.accessory)
            }
        }
    }

    func setupMainMenu() {
        let mainMenu = NSMenu()

        // 1. Narada App Menu
        let appMenuItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "About Narada", action: #selector(showAboutAction), keyEquivalent: "")
        appMenu.addItem(NSMenuItem.separator())
        let settingsItem = NSMenuItem(title: "Settings…", action: #selector(openSettingsAction), keyEquivalent: ",")
        settingsItem.keyEquivalentModifierMask = .command
        appMenu.addItem(settingsItem)
        appMenu.addItem(NSMenuItem.separator())
        let servicesItem = NSMenuItem(title: "Services", action: nil, keyEquivalent: "")
        let servicesMenu = NSMenu()
        servicesItem.submenu = servicesMenu
        NSApp.servicesMenu = servicesMenu
        appMenu.addItem(servicesItem)
        appMenu.addItem(NSMenuItem.separator())
        appMenu.addItem(withTitle: "Hide Narada", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        let hideOthersItem = NSMenuItem(title: "Hide Others", action: #selector(NSApplication.hideOtherApplications(_:)), keyEquivalent: "h")
        hideOthersItem.keyEquivalentModifierMask = [.command, .option]
        appMenu.addItem(hideOthersItem)
        appMenu.addItem(withTitle: "Show All", action: #selector(NSApplication.unhideAllApplications(_:)), keyEquivalent: "")
        appMenu.addItem(NSMenuItem.separator())
        appMenu.addItem(withTitle: "Quit Narada", action: #selector(quitNaradaAction), keyEquivalent: "q")
        appMenuItem.submenu = appMenu
        mainMenu.addItem(appMenuItem)

        // 2. File Menu
        let fileMenuItem = NSMenuItem()
        let fileMenu = NSMenu(title: "File")
        let newProjectItem = NSMenuItem(title: "New Project…", action: #selector(newProjectAction), keyEquivalent: "n")
        newProjectItem.keyEquivalentModifierMask = .command
        fileMenu.addItem(newProjectItem)
        fileMenu.addItem(NSMenuItem.separator())
        let closeItem = NSMenuItem(title: "Close Window", action: #selector(closeWindowAction), keyEquivalent: "w")
        closeItem.keyEquivalentModifierMask = .command
        fileMenu.addItem(closeItem)
        fileMenuItem.submenu = fileMenu
        mainMenu.addItem(fileMenuItem)

        // 3. View Menu
        let viewMenuItem = NSMenuItem()
        let viewMenu = NSMenu(title: "View")
        let tabs = [
            ("Activity", "1"),
            ("Attention", "2"),
        ]
        for (idx, tab) in tabs.enumerated() {
            let item = NSMenuItem(title: tab.0, action: #selector(switchTabAction(_:)), keyEquivalent: tab.1)
            item.tag = idx
            viewMenu.addItem(item)
        }
        let capacityItem = NSMenuItem(title: "Capacity", action: #selector(switchTabAction(_:)), keyEquivalent: "4")
        capacityItem.tag = HubTab.allCases.firstIndex(of: .capacity) ?? 3
        viewMenu.addItem(capacityItem)
        viewMenu.addItem(NSMenuItem.separator())
        let refreshItem = NSMenuItem(title: "Refresh", action: #selector(refreshAction), keyEquivalent: "r")
        refreshItem.keyEquivalentModifierMask = .command
        viewMenu.addItem(refreshItem)
        let toggleSidebarItem = NSMenuItem(title: "Toggle Sidebar", action: #selector(toggleSidebarAction), keyEquivalent: "s")
        toggleSidebarItem.keyEquivalentModifierMask = [.command, .option]
        viewMenu.addItem(toggleSidebarItem)
        viewMenuItem.submenu = viewMenu
        mainMenu.addItem(viewMenuItem)

        // 4. Window Menu
        let windowMenuItem = NSMenuItem()
        let windowMenu = NSMenu(title: "Window")
        windowMenu.addItem(withTitle: "Minimize", action: #selector(NSWindow.miniaturize(_:)), keyEquivalent: "m")
        windowMenu.addItem(withTitle: "Zoom", action: #selector(NSWindow.performZoom(_:)), keyEquivalent: "")
        windowMenu.addItem(NSMenuItem.separator())
        windowMenu.addItem(withTitle: "Bring All to Front", action: #selector(NSApplication.arrangeInFront(_:)), keyEquivalent: "")
        windowMenuItem.submenu = windowMenu
        mainMenu.addItem(windowMenuItem)
        NSApp.windowsMenu = windowMenu

        // 5. Help Menu
        let helpMenuItem = NSMenuItem()
        let helpMenu = NSMenu(title: "Help")
        helpMenu.addItem(withTitle: "Welcome Tour…", action: #selector(openWelcomeTour), keyEquivalent: "")
        helpMenu.addItem(NSMenuItem.separator())
        helpMenu.addItem(withTitle: "Narada Help", action: #selector(openHelpAction), keyEquivalent: "?")
        helpMenuItem.submenu = helpMenu
        mainMenu.addItem(helpMenuItem)
        NSApp.helpMenu = helpMenu

        NSApp.mainMenu = mainMenu
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls {
            handleIncomingURL(url)
        }
    }

    func showPopover() {
        guard let button = statusItem.button else { return }
        if !popover.isShown {
            store.refresh()
            store.launchesAtLogin = LoginLaunch.isEnabled
            popover.behavior = store.isPopoverPinned ? .applicationDefined : .transient
            Task { await store.syncBridgeStatus() }
            // Always enforce x.ai dark appearance on the popover.
            popover.appearance = NSAppearance(named: .darkAqua)
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            if let window = popover.contentViewController?.view.window {
                window.makeKey()
            }
        }
    }

    @objc func togglePopover(_ sender: AnyObject?) {
        if popover.isShown {
            popover.performClose(sender)
        } else {
            showPopover()
        }
    }

    @objc func handleStatusItemClick(_ sender: NSStatusBarButton) {
        guard let event = NSApp.currentEvent else {
            togglePopover(sender)
            return
        }
        if event.type == .rightMouseUp || event.modifierFlags.contains(.control) {
            showContextMenu()
        } else {
            togglePopover(sender)
        }
    }

    func showContextMenu() {
        if popover.isShown {
            popover.performClose(nil)
        }

        store.refresh()

        let menu = NSMenu()
        menu.delegate = self

        let activeProject = store.projects.first { $0.status != .completed } ?? store.projects.first

        if let project = activeProject {
            let contextItem = NSMenuItem(title: "Copy Context — \(project.name)", action: #selector(copyContextAction(_:)), keyEquivalent: "")
            contextItem.target = self
            contextItem.representedObject = project
            menu.addItem(contextItem)

            let handoffItem = NSMenuItem(title: "Copy Handoff — \(project.name)", action: #selector(copyHandoffAction(_:)), keyEquivalent: "")
            handoffItem.target = self
            handoffItem.representedObject = project
            menu.addItem(handoffItem)

            let folderItem = NSMenuItem(title: "Open Folder — \(project.name)", action: #selector(openProjectFolderAction(_:)), keyEquivalent: "")
            folderItem.target = self
            folderItem.representedObject = project
            menu.addItem(folderItem)

            if store.enableObsidianIntegration && NaradaPaths.isObsidianConfigured {
                let obsidianItem = NSMenuItem(
                    title: "Open in Obsidian — \(project.name)",
                    action: #selector(openProjectInObsidianAction(_:)),
                    keyEquivalent: ""
                )
                obsidianItem.target = self
                obsidianItem.representedObject = project
                menu.addItem(obsidianItem)
            }

            menu.addItem(NSMenuItem.separator())
        }

        let otherProjects = store.projects.filter { $0.id != activeProject?.id && $0.status != .completed }.prefix(3)
        if !otherProjects.isEmpty {
            for project in otherProjects {
                let projectItem = NSMenuItem(title: project.name, action: nil, keyEquivalent: "")
                let submenu = NSMenu()

                let pContext = NSMenuItem(title: "Copy Context", action: #selector(copyContextAction(_:)), keyEquivalent: "")
                pContext.target = self
                pContext.representedObject = project
                submenu.addItem(pContext)

                let pHandoff = NSMenuItem(title: "Copy Handoff", action: #selector(copyHandoffAction(_:)), keyEquivalent: "")
                pHandoff.target = self
                pHandoff.representedObject = project
                submenu.addItem(pHandoff)

                let pFolder = NSMenuItem(title: "Open Folder", action: #selector(openProjectFolderAction(_:)), keyEquivalent: "")
                pFolder.target = self
                pFolder.representedObject = project
                submenu.addItem(pFolder)

                if store.enableObsidianIntegration && NaradaPaths.isObsidianConfigured {
                    let pObsidian = NSMenuItem(title: "Open in Obsidian", action: #selector(openProjectInObsidianAction(_:)), keyEquivalent: "")
                    pObsidian.target = self
                    pObsidian.representedObject = project
                    submenu.addItem(pObsidian)
                }

                projectItem.submenu = submenu
                menu.addItem(projectItem)
            }
            menu.addItem(NSMenuItem.separator())
        }

        let openExportFolder = NSMenuItem(title: "Open Export Folder", action: #selector(openExportFolderAction), keyEquivalent: "")
        openExportFolder.target = self
        menu.addItem(openExportFolder)

        let openHub = NSMenuItem(title: "Open Hub", action: #selector(openHubAction), keyEquivalent: "")
        openHub.target = self
        menu.addItem(openHub)

        let settingsMenuItem = NSMenuItem(title: "Settings…", action: #selector(openSettingsAction), keyEquivalent: ",")
        settingsMenuItem.target = self
        menu.addItem(settingsMenuItem)

        menu.addItem(NSMenuItem.separator())

        let quitItem = NSMenuItem(title: "Quit Narada", action: #selector(quitNaradaAction), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)

        if let button = statusItem.button {
            menu.popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.height), in: button)
        }
    }

    @objc func copyContextAction(_ sender: NSMenuItem) {
        if let project = sender.representedObject as? ProjectItem {
            store.copyContext(for: project)
        }
    }

    @objc func copyHandoffAction(_ sender: NSMenuItem) {
        if let project = sender.representedObject as? ProjectItem {
            store.copyHandoff(for: project)
        }
    }

    @objc func openProjectFolderAction(_ sender: NSMenuItem) {
        if let project = sender.representedObject as? ProjectItem {
            store.openProjectFolder(project)
        }
    }

    @objc func openProjectInObsidianAction(_ sender: NSMenuItem) {
        if let project = sender.representedObject as? ProjectItem {
            store.openProjectInObsidian(project)
        }
    }

    @objc func openExportFolderAction() {
        store.openExportFolder()
    }

    @objc func openHubAction() {
        store.openHub()
    }

    @objc func openSettingsAction() {
        store.openSettings()
    }

    @objc func newProjectAction() {
        store.openHub()
        store.isShowingNewProject = true
    }

    @objc func closeWindowAction() {
        NSApp.keyWindow?.performClose(nil)
    }

    @objc func switchTabAction(_ sender: NSMenuItem) {
        let tabs = HubTab.allCases
        guard sender.tag >= 0, sender.tag < tabs.count else { return }
        store.openHub(tab: tabs[sender.tag])
    }

    @objc func refreshAction() {
        store.refresh()
        Task {
            await store.syncBridgeStatus()
            await store.refreshApprovals()
        }
    }

    @objc func toggleSidebarAction() {
        NSApp.keyWindow?.firstResponder?.tryToPerform(#selector(NSSplitViewController.toggleSidebar(_:)), with: nil)
    }

    @objc func showAboutAction() {
        NSApp.orderFrontStandardAboutPanel(nil)
    }

    @objc func openWelcomeTour() {
        openHubAction()
        store.isShowingWelcomeWizard = true
    }

    @objc func openHelpAction() {
        if let url = URL(string: "https://github.com/harshabala/narada") {
            NSWorkspace.shared.open(url)
        }
    }

    @objc func quitNaradaAction() {
        NSApplication.shared.terminate(nil)
    }

    func handleURLEvent(_ url: URL) {
        handleIncomingURL(url)
    }

    func handleIncomingURL(_ url: URL) {
        guard url.scheme?.lowercased() == "narada" else { return }

        let wasShown = popover.isShown
        showPopover()
        if wasShown {
            store.refresh()
        }

        let host = url.host?.lowercased()
        if host == "hub" || host == "open" {
            openHubAction()
            return
        }
        let path = url.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let name = path.removingPercentEncoding ?? path
        guard !name.isEmpty else { return }

        guard let project = store.projects.first(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) else {
            store.lastError = "Project '\(name)' not found."
            return
        }

        switch host {
        case "project":
            store.copyContext(for: project)
        case "handoff":
            store.copyHandoff(for: project)
        default:
            break
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        store.stopBridge()
        if let eventMonitor {
            NSEvent.removeMonitor(eventMonitor)
        }
    }

    private func installTerminationTrap() {
        signal(SIGTERM, SIG_IGN)
        let source = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
        source.setEventHandler { [weak self] in
            self?.store.stopBridge()
            NSApp.terminate(nil)
        }
        source.resume()
        termSource = source
    }

    // MARK: - UNUserNotificationCenterDelegate

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .sound, .badge])
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let actionIdentifier = response.actionIdentifier
        let userInfo = response.notification.request.content.userInfo
        Task { @MainActor in
            await self.handleNotificationAction(identifier: actionIdentifier, userInfo: userInfo)
            completionHandler()
        }
    }

    func handleNotificationAction(identifier: String, userInfo: [AnyHashable: Any]) async {
        guard let store else { return }
        if identifier == Self.approveActionIdentifier {
            if let approvalId = userInfo["approvalId"] as? String, !approvalId.isEmpty {
                do {
                    try await store.resolveApprovalAsync(id: approvalId, approve: true)
                } catch {
                    store.lastError = "Could not resolve approval: \(error.localizedDescription)"
                }
            }
        } else if identifier == Self.denyActionIdentifier {
            if let approvalId = userInfo["approvalId"] as? String, !approvalId.isEmpty {
                do {
                    try await store.resolveApprovalAsync(id: approvalId, approve: false)
                } catch {
                    store.lastError = "Could not resolve approval: \(error.localizedDescription)"
                }
            }
        } else if identifier == UNNotificationDefaultActionIdentifier {
            if let projectName = userInfo["project"] as? String,
               let project = store.projects.first(where: {
                   $0.name == projectName || $0.name.caseInsensitiveCompare(projectName) == .orderedSame
               }) {
                store.openHub(focusOn: project, tab: .attention)
            } else {
                store.openHub(tab: .attention)
            }
        }
    }
}
