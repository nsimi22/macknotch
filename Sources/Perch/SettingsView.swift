import PerchCore
import ServiceManagement
import SwiftUI

struct SettingsView: View {
    @Bindable var model: AppModel
    @State private var launchesAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?
    @Bindable private var lyrics: LyricsStore

    init(model: AppModel) {
        self.model = model
        lyrics = model.lyrics
    }

    var body: some View {
        Form {
            Section("General") {
                Toggle("Show live activities when closed", isOn: $model.stripEnabled)
                Toggle("Show on all displays", isOn: $model.usesAllDisplays)
                Toggle("Open with \(Shortcut.label)", isOn: $model.shortcutEnabled)
                Toggle("Open at login", isOn: Binding(get: { launchesAtLogin }, set: setLaunchesAtLogin))
                if let loginError {
                    Text(loginError).font(.caption).foregroundStyle(.red)
                }
            }
            Section {
                Toggle("Snap windows by dragging them to the notch", isOn: $model.snapsWindows)
                    .onChange(of: model.snapsWindows) { _, isOn in
                        if isOn, !WindowSnapper.isAllowed { WindowSnapper.requestAccess() }
                    }
                Toggle("Show lyrics", isOn: $lyrics.isEnabled)
            } header: {
                Text("Extras")
            } footer: {
                Text("Snapping needs Accessibility permission. Lyrics send the song's title and artist to lrclib.net.")
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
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
        }
        .formStyle(.grouped)
        .frame(width: 420, height: 560)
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
