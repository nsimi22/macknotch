import AppKit
import ApplicationServices
import PerchCore

/// Lets the user drag any window to the notch and drop it on a layout. Needs Accessibility.
@MainActor
final class WindowSnapper {
    private let model: AppModel
    private let notches: NotchManager
    private var monitor: Any?

    /// The window under the drag, and where it was when the pointer reached the notch.
    private var candidate: (window: AXUIElement, position: CGPoint)?
    private var active: NotchController?
    private var hovered: SnapLayout?

    static var isAllowed: Bool { AXIsProcessTrusted() }

    static func requestAccess() {
        _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
    }

    init(model: AppModel, notches: NotchManager) {
        self.model = model
        self.notches = notches
        monitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDragged, .leftMouseUp]) { [weak self] event in
            let isUp = event.type == .leftMouseUp
            MainActor.assumeIsolated { isUp ? self?.released() : self?.dragged() }
        }
    }

    private func dragged() {
        guard model.snapsWindows, let notch = notches.current else { return }
        if let active {
            if active.pointerIsNearNotch {
                hovered = active.windowMoved()
            } else {
                active.close()
                self.active = nil
                candidate = nil
            }
            return
        }
        guard notch.pointerIsNearNotch, Self.isAllowed else {
            candidate = nil
            return
        }
        // Dragging text or files leaves the window in place. Only a moving window counts.
        if let candidate {
            if let position = Self.position(of: candidate.window), position != candidate.position {
                active = notch
                hovered = notch.windowMoved()
            }
        } else if let window = Self.focusedWindow(), let position = Self.position(of: window) {
            candidate = (window, position)
        }
    }

    private func released() {
        defer {
            candidate = nil
            active = nil
            hovered = nil
        }
        guard let active, let candidate else { return }
        let layout = hovered
        active.close()
        guard let layout, let primary = NSScreen.screens.first,
              let screen = NSScreen.screens.first(where: { $0.frame == active.screen.frame }) else { return }
        let frame = layout.accessibilityFrame(
            visibleFrame: screen.visibleFrame, primaryScreenHeight: primary.frame.height
        )
        // The app finishes its own drag after this event, so it would undo an earlier move.
        Task {
            try? await Task.sleep(for: .milliseconds(80))
            Self.move(candidate.window, to: frame)
        }
    }

    // MARK: Accessibility

    private static func focusedWindow() -> AXUIElement? {
        guard let app = NSWorkspace.shared.frontmostApplication else { return nil }
        let element = AXUIElementCreateApplication(app.processIdentifier)
        // An app that hangs must not hang the notch.
        AXUIElementSetMessagingTimeout(element, 0.2)
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXFocusedWindowAttribute as CFString, &value) == .success,
              let value, CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return (value as! AXUIElement)
    }

    private static func position(of window: AXUIElement) -> CGPoint? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(window, kAXPositionAttribute as CFString, &value) == .success,
              let value, CFGetTypeID(value) == AXValueGetTypeID() else { return nil }
        var point = CGPoint.zero
        return AXValueGetValue(value as! AXValue, .cgPoint, &point) ? point : nil
    }

    private static func move(_ window: AXUIElement, to frame: CGRect) {
        var origin = frame.origin
        var size = frame.size
        guard let position = AXValueCreate(.cgPoint, &origin), let extent = AXValueCreate(.cgSize, &size) else { return }
        // Size goes in twice: macOS limits it to the screen the window is on before the move.
        AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, extent)
        AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, position)
        AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, extent)
    }
}
