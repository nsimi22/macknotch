import AppKit
import PerchCore

/// Handles the volume and brightness keys itself, so the notch shows the level and the macOS
/// display does not appear. Needs Accessibility.
@MainActor
final class MediaKeys {
    var volume: VolumeMonitor?
    var onBrightness: (Double) -> Void = { _ in }

    private var tap: CFMachPort?
    private var source: CFRunLoopSource?

    /// Safe to call often. Starts once the user has given permission.
    func setEnabled(_ isEnabled: Bool) {
        if !isEnabled {
            if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
            if let tap { CFMachPortInvalidate(tap) }
            tap = nil
            source = nil
            return
        }
        guard tap == nil, AXIsProcessTrusted() else { return }
        let systemEvents = CGEventMask(1 << NSEvent.EventType.systemDefined.rawValue)
        tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
            eventsOfInterest: systemEvents,
            callback: { _, type, event, context in
                guard let context else { return Unmanaged.passUnretained(event) }
                let keys = Unmanaged<MediaKeys>.fromOpaque(context).takeUnretainedValue()
                let isHandled = MainActor.assumeIsolated { keys.handle(type, event) }
                return isHandled ? nil : Unmanaged.passUnretained(event)
            },
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        )
        guard let tap else { return }
        source = CFMachPortCreateRunLoopSource(nil, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
    }

    /// Returns false to let macOS handle the key as usual.
    private func handle(_ type: CGEventType, _ cgEvent: CGEvent) -> Bool {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return false
        }
        // Subtype 8 is a key such as volume or play.
        guard let event = NSEvent(cgEvent: cgEvent), event.type == .systemDefined, event.subtype.rawValue == 8,
              let key = MediaKey(eventData: event.data1), MediaKey.isPress(eventData: event.data1) else { return false }
        let isFine = event.modifierFlags.contains([.shift, .option])
        // Option alone opens System Settings.
        if event.modifierFlags.contains(.option), !isFine { return false }
        switch key {
        case .volumeUp, .volumeDown: return volume?.step(up: key == .volumeUp, fine: isFine) ?? false
        case .mute: return volume?.toggleMute() ?? false
        case .brightnessUp, .brightnessDown:
            guard let level = Brightness.step(up: key == .brightnessUp, fine: isFine) else { return false }
            onBrightness(level)
            return true
        }
    }
}

/// The built-in screen's brightness. Apple offers no official way to set it, so this looks the
/// functions up while running, and does nothing if they are gone.
enum Brightness {
    private typealias Get = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    private typealias Set = @convention(c) (CGDirectDisplayID, Float) -> Int32

    private static let functions: (get: Get, set: Set)? = {
        let path = "/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices"
        guard let library = dlopen(path, RTLD_LAZY), let get = dlsym(library, "DisplayServicesGetBrightness"),
              let set = dlsym(library, "DisplayServicesSetBrightness") else { return nil }
        return (unsafeBitCast(get, to: Get.self), unsafeBitCast(set, to: Set.self))
    }()

    static var isSupported: Bool { functions != nil }

    /// The new level, or nil if it could not be changed.
    static func step(up: Bool, fine: Bool) -> Double? {
        var displays = [CGDirectDisplayID](repeating: 0, count: 8)
        var count: UInt32 = 0
        guard let functions, CGGetOnlineDisplayList(8, &displays, &count) == .success,
              let screen = displays.prefix(Int(count)).first(where: { CGDisplayIsBuiltin($0) != 0 }) else { return nil }
        var level: Float = 0
        guard functions.get(screen, &level) == 0 else { return nil }
        let new = MediaKey.level(Double(level), up: up, fine: fine)
        return functions.set(screen, Float(new)) == 0 ? new : nil
    }
}
