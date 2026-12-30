import Foundation

// From a terminal: `PangolinSwitch status`, `start NAME`, `quit NAME`, `login-on NAME`, `login-off NAME`, with the names of
// items.json, and
// `forward PORT SOCKET`, which passes 127.0.0.1:PORT on to a socket file until it is stopped.
// With no argument the menu bar app starts.
let arguments = Array(CommandLine.arguments.dropFirst())

switch arguments.first {
case "status":
    let loaded = Config.load()
    if let problem = loaded.problem { print(problem) }
    var fine = loaded.problem == nil
    for (index, item) in loaded.config.items.enumerated() {
        let status = Probe.read(item)
        print("\(item.name): \(status.state.title)" + (status.pid.map { " (pid \($0))" } ?? "")
              + (status.disabledAtLogin ? ", does not start at login" : ""))
        if status.state == .notAlive || (index == 0 && status.state != .alive) { fine = false }
    }
    exit(fine ? 0 : 1)
case "start", "quit", "login-on", "login-off":
    let name = arguments.dropFirst().joined(separator: " ").lowercased()
    guard let item = Config.load().config.items.first(where: { $0.name.lowercased() == name }) else {
        print("No item named \"\(name)\" in \(Config.path)")
        exit(1)
    }
    let error: String?
    switch arguments[0] {
    case "start": error = Control.start(item)
    case "quit": error = Control.stop(item)
    default: error = Control.setStartsAtLogin(item, arguments[0] == "login-on")
    }
    print(error ?? "Done.")
    exit(error == nil ? 0 : 1)
case "forward":
    guard arguments.count == 3, let port = UInt16(arguments[1]) else {
        print("forward PORT SOCKET")
        exit(2)
    }
    let state = RexForward(port: port, socketPath: expandingHome(arguments[2])).start()
    print(state)
    if state != "forwarding" { exit(1) }
    while true { sleep(1000) }
default:
    PangolinSwitchApp.main()
}
