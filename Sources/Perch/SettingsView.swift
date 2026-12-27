import PerchCore
import ServiceManagement
import SwiftUI

struct SettingsView: View {
    @Bindable var model: AppModel
    @State private var launchesAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?

    var body: some View {
        Form {
            Section("Modules") {
                ForEach(NotchModule.allCases) { module in
                    Toggle(isOn: Binding(
                        get: { model.modules.enabled.contains(module) },
                        set: { model.modules.setEnabled(module, $0) }
                    )) {
                        Label(module.title, systemImage: module.symbolName)
                    }
                }
            }
            Section("General") {
                Toggle("Show what is playing when closed", isOn: $model.stripEnabled)
                Toggle("Open at login", isOn: Binding(get: { launchesAtLogin }, set: setLaunchesAtLogin))
                if let loginError {
                    Text(loginError).font(.caption).foregroundStyle(.red)
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 380, height: 340)
    }

    private func setLaunchesAtLogin(_ isOn: Bool) {
        do {
            if isOn {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            loginError = nil
        } catch {
            loginError = "Could not change this: \(error.localizedDescription)"
        }
        launchesAtLogin = SMAppService.mainApp.status == .enabled
    }
}
