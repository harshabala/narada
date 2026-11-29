import AppKit
import SwiftUI

@main
enum NaradaMain {
    nonisolated(unsafe) static var delegate: AppDelegate?

    @MainActor
    static func main() {
        if CommandLine.arguments.contains("--render-states") {
            let outDir: String
            if let idx = CommandLine.arguments.firstIndex(of: "--render-states"),
               idx + 1 < CommandLine.arguments.count {
                outDir = CommandLine.arguments[idx + 1]
            } else {
                outDir = "docs/screenshots"
            }
            if outDir.hasSuffix(".png") {
                _ = StateRenderer.renderCapacityTab(to: outDir)
            } else {
                _ = StateRenderer.renderAll(to: outDir)
            }
            exit(0)
        }

        let app = NSApplication.shared
        // Force x.ai dark theme unconditionally — no light/parchment mode.
        app.appearance = NSAppearance(named: .darkAqua)
        let delegate = AppDelegate()
        NaradaMain.delegate = delegate
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        app.run()
    }
}
