import Carbon.HIToolbox
import Foundation

/// The Control-Option-N shortcut, which works in every app without any permission.
@MainActor
final class Shortcut {
    static let label = "⌃⌥N"

    private let action: () -> Void
    private var hotKey: EventHotKeyRef?
    private var handler: EventHandlerRef?

    init(action: @escaping () -> Void) {
        self.action = action
        var event = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(
            GetApplicationEventTarget(),
            { _, _, context in
                guard let context else { return noErr }
                let shortcut = Unmanaged<Shortcut>.fromOpaque(context).takeUnretainedValue()
                MainActor.assumeIsolated { shortcut.action() }
                return noErr
            },
            1, &event, Unmanaged.passUnretained(self).toOpaque(), &handler
        )
    }

    /// The object must live as long as the app, because the handler points to it.
    func setEnabled(_ isEnabled: Bool) {
        if let hotKey {
            UnregisterEventHotKey(hotKey)
            self.hotKey = nil
        }
        guard isEnabled else { return }
        RegisterEventHotKey(
            UInt32(kVK_ANSI_N), UInt32(controlKey | optionKey), EventHotKeyID(signature: 0x5052_4348, id: 1),
            GetApplicationEventTarget(), 0, &hotKey
        )
    }
}
