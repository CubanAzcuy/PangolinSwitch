import SwiftUI

struct PangolinSwitchApp: App {
    @StateObject private var model = StatusModel()

    var body: some Scene {
        MenuBarExtra {
            MenuContent(model: model)
        } label: {
            Image(systemName: model.symbolName)
                .accessibilityLabel(model.summary)
        }
        .menuBarExtraStyle(.menu)
    }
}

struct MenuContent: View {
    @ObservedObject var model: StatusModel

    var body: some View {
        ForEach(Array(zip(model.items, model.statuses).enumerated()), id: \.offset) { _, pair in
            ItemSection(model: model, item: pair.0, status: pair.1)
        }
        Section("Pangolin Switch") {
            if let problem = model.configProblem {
                Text(problem)
            } else if model.items.isEmpty {
                Text("No items yet")
            }
            if let error = model.lastError {
                Text(error)
            }
            Button("Edit Items…") { model.openConfig() }
            Toggle("Open at Login", isOn: Binding(
                get: { model.opensAtLogin },
                set: { model.setOpensAtLogin($0) }
            ))
            Button("Quit Pangolin Switch") { NSApplication.shared.terminate(nil) }
                .keyboardShortcut("q")
        }
    }
}

struct ItemSection: View {
    @ObservedObject var model: StatusModel
    let item: Item
    let status: ItemStatus

    var body: some View {
        Section(item.name) {
            Text(model.busy ? "Working…" : status.state.title)
            if status.state != .notInstalled {
                if status.state == .stopped {
                    Button("Start \(item.name)") { model.start(item) }
                        .disabled(model.busy)
                } else {
                    Button("Quit \(item.name)") { model.stop(item) }
                        .disabled(model.busy)
                }
                Toggle("Open at Login", isOn: Binding(
                    get: { !status.disabledAtLogin },
                    set: { model.setStartsAtLogin(item, $0) }
                ))
                .disabled(model.busy)
            }
            if item.log != nil || item.run != nil {
                Button("Open Log") { model.openLog(item) }
            }
        }
    }
}
