import AppKit

/// Two copies of Narada.app (~/Applications, mirrored to /Applications by
/// scripts/build-app.sh) share one bundle id, and each launch used to start a
/// full second instance: a second menu bar icon, SSE client, and bridge owner.
enum SingleInstance {
    struct Instance: Equatable {
        let pid: pid_t
        let launched: Date
    }

    /// Decides whether this process should step aside. Returns the pid of the
    /// instance to hand off to, or nil to keep running as the only instance.
    /// `others` excludes `me` and may be empty.
    static func instanceToDeferTo(me: Instance, others: [Instance]) -> pid_t? {
        // Oldest wins: it already owns the bridge. Lower pid breaks ties so two
        // simultaneous launches can't both exit.
        func precedes(_ a: Instance, _ b: Instance) -> Bool {
            a.launched != b.launched ? a.launched < b.launched : a.pid < b.pid
        }
        let oldest = others.filter { precedes($0, me) }.min { precedes($0, $1) }
        return oldest?.pid
    }

    /// Call first thing in applicationDidFinishLaunching, before ProjectStore
    /// starts or adopts a bridge. Exits the process if it should not run.
    @MainActor
    static func enforce() {
        guard let bundleId = Bundle.main.bundleIdentifier else { return }
        let current = NSRunningApplication.current
        let me = Instance(pid: current.processIdentifier, launched: current.launchDate ?? Date())
        let running = NSRunningApplication.runningApplications(withBundleIdentifier: bundleId)
        let others = running
            .filter { $0.processIdentifier != me.pid && !$0.isTerminated }
            .map { Instance(pid: $0.processIdentifier, launched: $0.launchDate ?? .distantPast) }

        guard let target = instanceToDeferTo(me: me, others: others),
              let app = running.first(where: { $0.processIdentifier == target }) else { return }
        app.activate()
        // Nothing is initialised yet (no store, no bridge), so a plain exit is clean.
        exit(0)
    }
}
