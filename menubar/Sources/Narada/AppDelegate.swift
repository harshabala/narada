import AppKit
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    var statusItem: NSStatusItem!
    var popover: NSPopover!
    var store: ProjectStore!
    private var eventMonitor: Any?
    private var termSource: DispatchSourceSignal?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        store = ProjectStore()
        installTerminationTrap()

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
            switch store.appearanceMode {
            case .system: popover.appearance = nil
            case .light, .parchment: popover.appearance = NSAppearance(named: .aqua)
            case .dark: popover.appearance = NSAppearance(named: .darkAqua)
            }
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

            let obsidianItem = NSMenuItem(
                title: "Open in Obsidian — \(project.name)",
                action: #selector(openProjectInObsidianAction(_:)),
                keyEquivalent: ""
            )
            obsidianItem.target = self
            obsidianItem.representedObject = project
            menu.addItem(obsidianItem)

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

                let pObsidian = NSMenuItem(title: "Open in Obsidian", action: #selector(openProjectInObsidianAction(_:)), keyEquivalent: "")
                pObsidian.target = self
                pObsidian.representedObject = project
                submenu.addItem(pObsidian)

                projectItem.submenu = submenu
                menu.addItem(projectItem)
            }
            menu.addItem(NSMenuItem.separator())
        }

        let openVault = NSMenuItem(title: "Open Vault in Obsidian", action: #selector(openVaultAction), keyEquivalent: "")
        openVault.target = self
        menu.addItem(openVault)

        let openHub = NSMenuItem(title: "Open Hub", action: #selector(openHubAction), keyEquivalent: "")
        openHub.target = self
        menu.addItem(openHub)

        let openNarada = NSMenuItem(title: "Open Narada", action: #selector(openNaradaAction), keyEquivalent: "")
        openNarada.target = self
        menu.addItem(openNarada)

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

    @objc func openProjectInObsidianAction(_ sender: NSMenuItem) {
        if let project = sender.representedObject as? ProjectItem {
            store.openProjectInObsidian(project)
        }
    }

    @objc func openVaultAction() {
        store.openVaultInObsidian()
    }

    @objc func openHubAction() {
        store.openHub()
    }

    @objc func openNaradaAction() {
        showPopover()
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
}
