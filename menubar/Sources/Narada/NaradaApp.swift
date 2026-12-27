import AppKit
import SwiftUI

@main
enum NaradaMain {
    nonisolated(unsafe) static var delegate: AppDelegate?

    @MainActor
    static func main() {
        if CommandLine.arguments.contains("--render-stitch") {
            let outDir: String
            if let idx = CommandLine.arguments.firstIndex(of: "--render-stitch"),
               idx + 1 < CommandLine.arguments.count {
                outDir = CommandLine.arguments[idx + 1]
            } else {
                outDir = "docs/screenshots/stitch"
            }
            _ = StateRenderer.renderStitchExport(to: outDir)
            exit(0)
        }

        if CommandLine.arguments.contains("--render-polish") {
            let outDir: String
            if let idx = CommandLine.arguments.firstIndex(of: "--render-polish"),
               idx + 1 < CommandLine.arguments.count {
                outDir = CommandLine.arguments[idx + 1]
            } else {
                outDir = "docs/screenshots/polish"
            }
            _ = StateRenderer.renderPolish(to: outDir)
            exit(0)
        }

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
        // Persisted appearance (Dark / Light / System) is applied by AppDelegate/ProjectStore.
        let delegate = AppDelegate()
        NaradaMain.delegate = delegate
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        app.run()
    }
}
