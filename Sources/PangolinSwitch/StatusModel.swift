import AppKit
import Foundation
import ServiceManagement

final class StatusModel: ObservableObject {
    @Published var items: [Item] = []
    /// One for each item, in the same order.
    @Published var statuses: [ItemStatus] = []
    @Published var busy = false
    @Published var lastError: String?
    @Published var configProblem: String?
    @Published var opensAtLogin = SMAppService.mainApp.status == .enabled

    private var timer: Timer?
    private let queue = DispatchQueue(label: "pangolin-switch.probe")
    private var configDate: Date?
    /// How many times in a row each item's check has failed, by name.
    private var failures: [String: Int] = [:]

    init() {
        loadConfig()
        refresh()
        let timer = Timer(timeInterval: 3, repeats: true) { [weak self] _ in self?.refresh() }
        // Common mode keeps the status fresh while the menu is open.
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    /// The first item is the main one: the icon is struck through when it is not running. Any running item whose
    /// check fails gives the warning sign.
    var symbolName: String {
        if busy { return "ellipsis.circle" }
        guard let first = statuses.first else { return "network.slash" }
        if first.state == .stopped || first.state == .notInstalled { return "network.slash" }
        return statuses.contains { $0.state == .notAlive } ? "exclamationmark.triangle" : "network"
    }

    var summary: String {
        zip(items, statuses).map { "\($0.name): \($1.state.title)" }.joined(separator: ", ")
    }

    private func loadConfig() {
        let loaded = Config.load()
        configDate = Config.modified()
        configProblem = loaded.problem
        items = loaded.config.items
        statuses = items.map { _ in ItemStatus() }
        // With a file that cannot be read, nothing is removed.
        if loaded.problem == nil {
            let kept = items
            queue.async { LaunchAgent.removeAllBut(kept) }
        }
    }

    func refresh() {
        if Config.modified() != configDate { loadConfig() }
        let items = self.items
        queue.async { [weak self] in
            let statuses = items.map(Probe.read)
            DispatchQueue.main.async { self?.took(statuses, for: items) }
        }
    }

    private func took(_ read: [ItemStatus], for readItems: [Item]) {
        guard readItems == items else { return }
        statuses = read
        if busy { return }
        for (item, status) in zip(items, read) {
            failures[item.name] = status.state == .notAlive ? (failures[item.name] ?? 0) + 1 : 0
            if item.restart == true && failures[item.name] == 3 { restart(item) }
        }
    }

    /// The watchdog's restart. It never brings up a password dialog by itself.
    private func restart(_ item: Item) {
        change {
            guard Control.isSilent(item) else { return "\(item.name) is not answering." }
            if let error = Control.stop(item) { return error }
            return Control.start(item)
        }
    }

    func start(_ item: Item) {
        change { Control.start(item) }
    }

    func stop(_ item: Item) {
        change { Control.stop(item) }
    }

    func setStartsAtLogin(_ item: Item, _ on: Bool) {
        change { Control.setStartsAtLogin(item, on) }
    }

    private func change(_ action: @escaping () -> String?) {
        busy = true
        lastError = nil
        let items = self.items
        queue.async { [weak self] in
            let error = action()
            let statuses = items.map(Probe.read)
            DispatchQueue.main.async {
                self?.busy = false
                self?.took(statuses, for: items)
                self?.lastError = error
            }
        }
    }

    func openLog(_ item: Item) {
        NSWorkspace.shared.open(URL(fileURLWithPath: LaunchAgent.logPath(item)))
    }

    func openConfig() {
        Config.makeIfMissing()
        NSWorkspace.shared.open([URL(fileURLWithPath: Config.path)],
                                withApplicationAt: URL(fileURLWithPath: "/System/Applications/TextEdit.app"),
                                configuration: NSWorkspace.OpenConfiguration())
    }

    func setOpensAtLogin(_ on: Bool) {
        do {
            if on {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            lastError = "Open at login: \(error.localizedDescription)"
        }
        opensAtLogin = SMAppService.mainApp.status == .enabled
    }
}
