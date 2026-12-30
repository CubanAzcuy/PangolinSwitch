import Foundation

/// Where launchd keeps an item: a system service of its own, or a launch agent this app writes for a `run` command.
struct LaunchTarget {
    let label: String
    let plistPath: String
    /// `system`, or `gui/501` for the person's own.
    let domain: String

    var target: String { domain + "/" + label }
    var needsRoot: Bool { domain == "system" }

    static let ownDomain = "gui/\(getuid())"
    static let ownPrefix = "local.pangolin-switch."
    static let agentsFolder = NSHomeDirectory() + "/Library/LaunchAgents"

    init(_ item: Item) {
        if let service = item.service {
            label = service.label
            plistPath = service.plist
            domain = "system"
        } else {
            label = Self.ownPrefix + Self.slug(item.name)
            plistPath = Self.agentsFolder + "/" + label + ".plist"
            domain = Self.ownDomain
        }
    }

    static func slug(_ name: String) -> String {
        String(name.lowercased().map { $0.isASCII && ($0.isLetter || $0.isNumber) ? $0 : "-" })
    }
}

enum LaunchAgent {
    static func logPath(_ item: Item) -> String {
        if let log = item.log { return expandingHome(log) }
        return NSHomeDirectory() + "/Library/Logs/Pangolin Switch/" + LaunchTarget.slug(item.name) + ".log"
    }

    /// Writes the launch agent of a `run` item, if it is not there as wanted. launchd starts it at login and again when it ends.
    static func write(_ item: Item) {
        guard let run = item.run, !run.isEmpty else { return }
        let target = LaunchTarget(item)
        let log = logPath(item)
        var environment = ["PATH": "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"]
        environment.merge(item.env ?? [:]) { _, new in new }
        var plist: [String: Any] = [
            "Label": target.label,
            "ProgramArguments": run.map(expandingHome),
            "RunAtLoad": true,
            "KeepAlive": true,
            "StandardOutPath": log,
            "StandardErrorPath": log,
            "EnvironmentVariables": environment,
        ]
        if let folder = item.folder { plist["WorkingDirectory"] = expandingHome(folder) }
        guard let data = try? PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0) else { return }
        if FileManager.default.contents(atPath: target.plistPath) == data { return }
        for folder in [LaunchTarget.agentsFolder, (log as NSString).deletingLastPathComponent] {
            try? FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        }
        try? data.write(to: URL(fileURLWithPath: target.plistPath))
    }

    /// Stops and removes the launch agents this app wrote for items that are no longer in the list.
    static func removeAllBut(_ items: [Item]) {
        let kept = Set(items.filter { $0.service == nil }.map { LaunchTarget($0).label + ".plist" })
        let files = (try? FileManager.default.contentsOfDirectory(atPath: LaunchTarget.agentsFolder)) ?? []
        for file in files where file.hasPrefix(LaunchTarget.ownPrefix) && file.hasSuffix(".plist") && !kept.contains(file) {
            let label = String(file.dropLast(".plist".count))
            _ = Shell.run("/bin/launchctl", ["bootout", LaunchTarget.ownDomain + "/" + label])
            _ = Shell.run("/bin/launchctl", ["enable", LaunchTarget.ownDomain + "/" + label])
            try? FileManager.default.removeItem(atPath: LaunchTarget.agentsFolder + "/" + file)
        }
    }
}

/// Starts and stops an item. A system service needs root for each change: `sudo` without a password when the
/// sudoers rule is installed (see pangolin-switch.sudoers), else the macOS administrator password dialog.
enum Control {
    /// Returns nil on success, else a message for the user.
    /// An item that is set not to start at login keeps that setting: launchd only loads an enabled one, so it is
    /// enabled for the start and disabled again after it.
    static func start(_ item: Item) -> String? {
        let target = LaunchTarget(item)
        LaunchAgent.write(item)
        if Probe.runningPid(of: target.target) != nil { return nil }
        var steps: [[String]] = [
            ["enable", target.target],
            ["bootstrap", target.domain, target.plistPath],
            ["kickstart", target.target],
        ]
        if Probe.isDisabledAtLogin(target) { steps.append(["disable", target.target]) }
        runSteps(steps, target)
        return waitUntilRunning(target, true) ? nil : "Could not start \(item.name)."
    }

    /// Returns nil on success, else a message for the user.
    static func stop(_ item: Item) -> String? {
        let target = LaunchTarget(item)
        if Probe.runningPid(of: target.target) == nil && !Probe.isLoaded(target) { return nil }
        runSteps([["bootout", target.target]], target)
        return waitUntilRunning(target, false) ? nil : "Could not quit \(item.name)."
    }

    /// Returns nil on success, else a message for the user.
    static func setStartsAtLogin(_ item: Item, _ on: Bool) -> String? {
        let target = LaunchTarget(item)
        LaunchAgent.write(item)
        runSteps([[on ? "enable" : "disable", target.target]], target)
        return Probe.isDisabledAtLogin(target) != on ? nil : "Could not change Open at Login for \(item.name)."
    }

    /// Whether a change would go through without asking for a password.
    static func isSilent(_ item: Item) -> Bool {
        let target = LaunchTarget(item)
        return !target.needsRoot || canSudoWithoutPassword(["bootout", target.target])
    }

    /// launchd needs a moment to start or stop the process: look for up to 8 seconds.
    static func waitUntilRunning(_ target: LaunchTarget, _ wanted: Bool) -> Bool {
        for _ in 0..<16 {
            if (Probe.runningPid(of: target.target) != nil) == wanted { return true }
            Thread.sleep(forTimeInterval: 0.5)
        }
        return (Probe.runningPid(of: target.target) != nil) == wanted
    }

    /// Runs every step. A single step may fail without harm (bootstrap of a loaded service, for example), so the
    /// callers judge by the state afterwards.
    static func runSteps(_ steps: [[String]], _ target: LaunchTarget) {
        if !target.needsRoot {
            for step in steps { _ = Shell.run("/bin/launchctl", step) }
        } else if canSudoWithoutPassword(steps[0]) {
            for step in steps { _ = Shell.run("/usr/bin/sudo", ["-n", "/bin/launchctl"] + step) }
        } else {
            runWithPasswordDialog(steps)
        }
    }

    static func canSudoWithoutPassword(_ step: [String]) -> Bool {
        Shell.run("/usr/bin/sudo", ["-n", "-l", "/bin/launchctl"] + step).status == 0
    }

    static func runWithPasswordDialog(_ steps: [[String]]) {
        let command = steps
            .map { "/bin/launchctl " + $0.joined(separator: " ") }
            .joined(separator: "; ") + "; true"
        let script = "do shell script \"\(command)\" "
            + "with prompt \"Pangolin Switch wants to change a system service.\" "
            + "with administrator privileges"
        _ = Shell.run("/usr/bin/osascript", ["-e", script])
    }
}
