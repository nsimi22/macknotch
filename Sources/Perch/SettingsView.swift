import PerchCore
import ServiceManagement
import SwiftUI

struct SettingsView: View {
    @Bindable var model: AppModel
    @State private var launchesAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?
    @State private var languageChanged = false
    @State private var language: String = {
        let own = Bundle.main.bundleIdentifier.flatMap { UserDefaults.standard.persistentDomain(forName: $0) }
        return (own?["AppleLanguages"] as? [String])?.first ?? ""
    }()
    @Bindable private var lyrics: LyricsStore
    @Bindable private var updates: UpdatesStore

    init(model: AppModel) {
        self.model = model
        lyrics = model.lyrics
        updates = model.updates
    }

    private var activeProfile: Binding<ModuleProfile>? {
        guard let id = model.activeProfile, let found = model.profiles.first(where: { $0.id == id }) else { return nil }
        return Binding(
            get: { model.profiles.first { $0.id == id } ?? found },
            set: { new in
                if let index = model.profiles.firstIndex(where: { $0.id == id }) { model.profiles[index] = new }
            }
        )
    }

    private func hourPicker(_ title: LocalizedStringKey, _ hour: Binding<Int>) -> some View {
        Picker(title, selection: hour) {
            ForEach(0..<24, id: \.self) { hour in
                Text(Calendar.current.startOfDay(for: Date()).addingTimeInterval(Double(hour) * 3600), format: .dateTime.hour())
                    .tag(hour)
            }
        }
    }

    var body: some View {
        Form {
            Section("General") {
                Toggle("Show live activities when closed", isOn: $model.stripEnabled)
                Toggle("Show on all displays", isOn: $model.usesAllDisplays)
                Toggle("Open with \(Shortcut.label)", isOn: $model.shortcutEnabled)
                Picker("Language", selection: $language) {
                    Text("Same as macOS").tag("")
                    ForEach(Bundle.main.localizations.filter { $0 != "Base" }.sorted(), id: \.self) { code in
                        Text(verbatim: Locale(identifier: code).localizedString(forIdentifier: code) ?? code).tag(code)
                    }
                }
                .onChange(of: language) { _, code in
                    // macOS reads this key when an app starts.
                    if code.isEmpty {
                        UserDefaults.standard.removeObject(forKey: "AppleLanguages")
                    } else {
                        UserDefaults.standard.set([code], forKey: "AppleLanguages")
                    }
                    languageChanged = true
                }
                if languageChanged {
                    Text("Quit and open \(AppInfo.name) again to change the language.").font(.caption)
                }
                Toggle("Open at login", isOn: Binding(get: { launchesAtLogin }, set: setLaunchesAtLogin))
                if let loginError {
                    Text(loginError).font(.caption).foregroundStyle(.red)
                }
            }
            Section("Profile") {
                Picker("Modules to show", selection: Binding(
                    get: { model.activeProfile }, set: { model.activateProfile($0) }
                )) {
                    Text("Standard").tag(UUID?.none)
                    ForEach(model.profiles) { Text(verbatim: $0.name).tag(Optional($0.id)) }
                }
                if let profile = activeProfile {
                    TextField("Name", text: profile.name)
                    Toggle("Switch on by the clock", isOn: profile.isScheduled)
                    if profile.wrappedValue.isScheduled {
                        hourPicker("From", profile.startHour)
                        hourPicker("Until", profile.endHour)
                    }
                    Button("Delete Profile", role: .destructive) { model.deleteActiveProfile() }
                }
                Button("New Profile") { model.addProfile() }
            }
            Section {
                Toggle("Snap windows by dragging them to the notch", isOn: $model.snapsWindows)
                    .onChange(of: model.snapsWindows) { _, isOn in
                        if isOn, !WindowSnapper.isAllowed { WindowSnapper.requestAccess() }
                    }
                Toggle("Replace the volume and brightness display", isOn: $model.handlesMediaKeys)
                    .onChange(of: model.handlesMediaKeys) { _, isOn in
                        if isOn, !WindowSnapper.isAllowed { WindowSnapper.requestAccess() }
                    }
                Toggle("Show music on the lock screen", isOn: $model.showsLockScreen)
                Toggle("Show lyrics", isOn: $lyrics.isEnabled)
            } header: {
                Text("Extras")
            } footer: {
                Text("""
                    Snapping and the volume display need Accessibility permission. Brightness and the lock \
                    screen use parts of macOS that Apple can change at any time. Lyrics send the song's title \
                    and artist to lrclib.net.
                    """)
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
            Section("Updates") {
                Toggle("Check once a day", isOn: $updates.checksDaily)
                HStack {
                    Text("Version \(UpdatesStore.installed)")
                    Spacer()
                    if let release = updates.available {
                        Link("Get Version \(release.version)", destination: release.page)
                    } else {
                        Button("Check Now") { Task { await updates.check() } }
                    }
                }
                if let message = updates.message { Text(message).font(.caption).foregroundStyle(.secondary) }
            }
        }
        .formStyle(.grouped)
        .frame(width: 420)
        .frame(minHeight: 560, idealHeight: 620, maxHeight: .infinity)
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
            loginError = localized("Could not change this: %@", error.localizedDescription)
        }
        launchesAtLogin = SMAppService.mainApp.status == .enabled
    }
}
