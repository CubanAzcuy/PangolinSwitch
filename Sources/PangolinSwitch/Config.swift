import Foundation

/// One line of the menu: something this app starts, quits, sets to start at login and watches.
/// The list is `~/.config/pangolin-switch/items.json`; the app reads it again whenever the file changes.
struct Item: Codable, Equatable {
    /// The heading in the menu, and the name for `start NAME` and `quit NAME` in a terminal.
    var name: String
    /// A system launch service that is already installed (needs root to change). Either this or `run`.
    var service: Service?
    /// A command with its arguments, such as a script. The app makes a launch agent of the person's own from it,
    /// so macOS keeps it running and starts it at login. `~` at the start of an argument is the home folder.
    var run: [String]?
    /// The folder `run` starts in.
    var folder: String?
    /// More environment variables for `run`.
    var env: [String: String]?
    /// The log the menu opens. For `run`, what the command prints goes there; without it, to
    /// `~/Library/Logs/Pangolin Switch/NAME.log`.
    var log: String?
    /// How to tell that it is alive, beyond the process running.
    var check: Check?
    /// Start it again when the check has failed three times in a row.
    var restart: Bool?

    struct Service: Codable, Equatable {
        var label: String
        var plist: String
    }

    /// Exactly one of these.
    struct Check: Codable, Equatable {
        /// Something accepts a connection on this `host:port`.
        var tcp: String?
        /// This address gives any HTTP answer.
        var http: String?
        /// This command ends with 0.
        var command: [String]?
        /// The process holds an open connection to another computer's port with this number.
        var connection: Int?
    }
}

struct Config: Codable, Equatable {
    var items: [Item]

    static let path = NSHomeDirectory() + "/.config/pangolin-switch/items.json"

    static let standard = Config(items: [
        Item(name: "Pangolin",
             service: .init(label: "net.pangolin.site", plist: "/Library/LaunchDaemons/net.pangolin.site.plist"),
             log: "/var/log/pangolin/pangolin-site.log", check: .init(connection: 443)),
        Item(name: "Caddy",
             service: .init(label: "sh.brew.caddy", plist: "/Library/LaunchDaemons/sh.brew.caddy.plist"),
             log: "/opt/homebrew/var/log/caddy.log", check: .init(http: "http://127.0.0.1:80/")),
        Item(name: "Rex forward",
             run: ["/Applications/Pangolin Switch.app/Contents/MacOS/PangolinSwitch", "forward", "7777",
                   "~/Library/Application Support/rex/server.sock"],
             check: .init(tcp: "127.0.0.1:7777"), restart: true),
    ])

    /// The list from the file. Without a file, the standard list is written there and returned.
    /// The message says what is wrong with a file that cannot be read; the list is then empty.
    static func load() -> (config: Config, problem: String?) {
        guard let data = FileManager.default.contents(atPath: path) else {
            write(standard)
            return (standard, nil)
        }
        do {
            return (try JSONDecoder().decode(Config.self, from: data), nil)
        } catch {
            return (Config(items: []), "items.json: \(describe(error))")
        }
    }

    static func write(_ config: Config) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .withoutEscapingSlashes]
        guard let data = try? encoder.encode(config) else { return }
        try? FileManager.default.createDirectory(atPath: (path as NSString).deletingLastPathComponent,
                                                 withIntermediateDirectories: true)
        try? data.write(to: URL(fileURLWithPath: path))
    }

    static func modified() -> Date? {
        (try? FileManager.default.attributesOfItem(atPath: path))?[.modificationDate] as? Date
    }

    private static func describe(_ error: Error) -> String {
        guard let error = error as? DecodingError else { return error.localizedDescription }
        switch error {
        case .keyNotFound(let key, let context): return "\"\(key.stringValue)\" is missing" + place(context)
        case .typeMismatch(_, let context), .valueNotFound(_, let context): return "wrong kind of value" + place(context)
        case .dataCorrupted(let context): return context.debugDescription
        @unknown default: return error.localizedDescription
        }
    }

    private static func place(_ context: DecodingError.Context) -> String {
        let path = context.codingPath.map { $0.intValue.map { "item \($0 + 1)" } ?? $0.stringValue }
        return path.isEmpty ? "" : " in " + path.joined(separator: ", ")
    }
}

func expandingHome(_ text: String) -> String {
    text == "~" || text.hasPrefix("~/") ? NSHomeDirectory() + text.dropFirst() : text
}
