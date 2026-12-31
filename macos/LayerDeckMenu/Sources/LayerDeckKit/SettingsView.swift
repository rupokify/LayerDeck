import ServiceManagement
import SwiftUI

struct SettingsView: View {
    @ObservedObject var store: Store
    var done: () -> Void
    @State private var address = ""
    @State private var username = ""
    @State private var password = ""
    @State private var busy = false
    @State private var message: String?
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(store.phase == .needsSetup ? "Connect to LayerDeck" : "Settings").font(.headline)
            if store.phase == .needsSetup {
                Text("Type the address you use to open LayerDeck in your browser. If LayerDeck asks you to sign in, add the same user name and password.")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            field("Address", "192.168.1.20:8080") { TextField("", text: $address, prompt: Text("192.168.1.20:8080")).disableAutocorrection(true) }
            field("User name", "optional") { TextField("", text: $username, prompt: Text("Leave empty if LayerDeck has no login")).disableAutocorrection(true) }
            field("Password", "") { SecureField("", text: $password) }
            Toggle("Show progress in the menu bar", isOn: $store.showProgressInMenuBar)
            Toggle("Open when I log in", isOn: Binding(get: { launchAtLogin }, set: { setLaunch($0) }))
            VStack(alignment: .leading, spacing: 2) {
                Toggle("Tell me when a new version is out", isOn: $store.checkForUpdates)
                Text("Once a day this app asks github.com for the newest version number. It sends nothing about you, your printers or your prints, and does nothing without internet.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            if let message { Text(message).font(.callout).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true) }
            HStack {
                if store.phase != .needsSetup { Button("Cancel") { done() } }
                Spacer()
                if busy { ProgressView().controlSize(.small) }
                Button(store.phase == .needsSetup ? "Connect" : "Save") { Task { await save() } }
                    .keyboardShortcut(.defaultAction).disabled(busy || address.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            if store.phase == .needsSetup {
                Divider()
                HStack { Spacer(); Button("Quit") { NSApplication.shared.terminate(nil) }.buttonStyle(.borderless).foregroundStyle(.secondary) }.font(.callout)
            }
        }
        .onAppear {
            address = store.address
            username = store.username
            password = store.savedPassword
        }
    }

    private func field<C: View>(_ label: String, _ hint: String, @ViewBuilder _ c: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label).font(.caption).foregroundStyle(.secondary)
            c().textFieldStyle(.roundedBorder)
        }
    }

    private func save() async {
        busy = true; message = nil
        defer { busy = false }
        do {
            try await store.connect(address: address, username: username, password: password)
            done()
        } catch {
            message = error.localizedDescription
        }
    }

    private func setLaunch(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            launchAtLogin = SMAppService.mainApp.status == .enabled
            message = nil
        } catch {
            launchAtLogin = SMAppService.mainApp.status == .enabled
            message = "macOS wouldn't change this. Move the app to your Applications folder and try again."
        }
    }
}
