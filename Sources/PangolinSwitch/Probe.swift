import Foundation

enum ItemState: Equatable {
    /// A system service whose launch file is not there.
    case notInstalled
    case stopped
    /// The process runs, but its check fails.
    case notAlive
    /// The process runs and its check, if it has one, passes.
    case alive

    var title: String {
        switch self {
        case .notInstalled: return "Not installed"
        case .stopped: return "Stopped"
        case .notAlive: return "Running, not answering"
        case .alive: return "Running"
        }
    }
}

struct ItemStatus: Equatable {
    var state = ItemState.stopped
    var pid: Int?
    var disabledAtLogin = false
}

enum Probe {
    static func read(_ item: Item) -> ItemStatus {
        let target = LaunchTarget(item)
        let disabled = isDisabledAtLogin(target)
        if item.service != nil && !FileManager.default.fileExists(atPath: target.plistPath) {
            return ItemStatus(state: .notInstalled, pid: nil, disabledAtLogin: disabled)
        }
        guard let pid = runningPid(of: target.target) else {
            return ItemStatus(state: .stopped, pid: nil, disabledAtLogin: disabled)
        }
        return ItemStatus(state: passes(item.check, pid: pid) ? .alive : .notAlive, pid: pid, disabledAtLogin: disabled)
    }

    static func passes(_ check: Item.Check?, pid: Int) -> Bool {
        guard let check else { return true }
        if let tcp = check.tcp {
            let parts = tcp.split(separator: ":")
            guard parts.count == 2 else { return false }
            return Shell.run("/usr/bin/nc", ["-z", "-G", "2", String(parts[0]), String(parts[1])]).status == 0
        }
        if let http = check.http {
            let result = Shell.run("/usr/bin/curl", ["-s", "-o", "/dev/null", "-m", "2", "-w", "%{http_code}", http])
            return (Int(result.output.trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0) >= 100
        }
        if let command = check.command, let path = command.first {
            return Shell.run(expandingHome(path), command.dropFirst().map(expandingHome)).status == 0
        }
        if let port = check.connection { return hasConnection(pid: pid, port: port) }
        return true
    }

    /// The pid of the service when launchd reports it running.
    /// Only the state and pid lines are kept: the rest of the output can hold secrets.
    static func runningPid(of target: String) -> Int? {
        let result = Shell.run("/bin/launchctl", ["print", target])
        guard result.status == 0 else { return nil }
        var running = false
        var pid: Int?
        for rawLine in result.output.split(separator: "\n") {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line == "state = running" { running = true }
            if pid == nil, line.hasPrefix("pid = ") {
                pid = Int(line.dropFirst("pid = ".count))
            }
        }
        return running ? pid : nil
    }

    /// launchd knows it, running or between two runs.
    static func isLoaded(_ target: LaunchTarget) -> Bool {
        Shell.run("/bin/launchctl", ["print", target.target]).status == 0
    }

    /// True when the process holds an established TCP connection, not to this Mac itself, on that port.
    /// `nettop` lists the connections of a root process without needing root (`netstat` prints nothing when an app
    /// runs it on macOS 27).
    static func hasConnection(pid: Int, port: Int) -> Bool {
        let result = Shell.run("/usr/bin/nettop", ["-m", "tcp", "-L", "1", "-n", "-p", "\(pid)"])
        for line in result.output.split(separator: "\n") {
            // "16:58:49.897009,tcp4 192.168.1.20:49176<->203.0.113.10:443,en0,Established,..."
            let fields = line.split(separator: ",", omittingEmptySubsequences: false)
            guard fields.contains("Established") else { continue }
            guard let connection = fields.first(where: { $0.contains("<->") }),
                  let arrow = connection.range(of: "<->")
            else { continue }
            let remote = connection[arrow.upperBound...]
            guard remote.hasSuffix(":\(port)") || remote.hasSuffix(".\(port)") else { continue }
            if remote.hasPrefix("127.") || remote.hasPrefix("::1") || remote.hasPrefix("localhost") { continue }
            return true
        }
        return false
    }

    static func isDisabledAtLogin(_ target: LaunchTarget) -> Bool {
        let result = Shell.run("/bin/launchctl", ["print-disabled", target.domain])
        for line in result.output.split(separator: "\n") where line.contains("\"\(target.label)\"") {
            return line.contains("disabled") || line.contains("=> true")
        }
        return false
    }
}
