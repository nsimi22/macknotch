import Foundation
import Observation
import PerchCore

/// Everything the notch and the settings window show.
@MainActor
@Observable
final class AppModel {
    let media = MediaController()
    let calendar = CalendarStore()
    let shelf = ShelfStore()

    var isOpen = false
    var geometry = NotchGeometry(screen: ScreenMetrics(
        frame: .zero, notchHeight: 0, leftAreaWidth: 0, rightAreaWidth: 0, menuBarHeight: 0
    ))

    var modules: ModuleSelection {
        didSet { UserDefaults.standard.set(modules.visible.map(\.rawValue), forKey: Keys.modules) }
    }

    var stripEnabled: Bool {
        didSet { UserDefaults.standard.set(stripEnabled, forKey: Keys.strip) }
    }

    @ObservationIgnored var openSettings: () -> Void = {}

    /// Whether the closed notch is widened to show what is playing.
    var showsStrip: Bool {
        stripEnabled && modules.enabled.contains(.media) && media.nowPlaying?.isPlaying == true
    }

    init() {
        let defaults = UserDefaults.standard
        if let saved = defaults.stringArray(forKey: Keys.modules) {
            modules = ModuleSelection(enabled: Set(saved.compactMap(NotchModule.init(rawValue:))))
        } else {
            modules = ModuleSelection()
        }
        stripEnabled = defaults.object(forKey: Keys.strip) as? Bool ?? true
    }

    private enum Keys {
        static let modules = "enabledModules"
        static let strip = "showsStrip"
    }
}
