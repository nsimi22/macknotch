import AppKit
import Observation
import PerchCore
import SwiftUI

/// Places the notch window on one screen and opens and closes it.
///
/// The window is only as big as what it shows, so clicks beside the closed notch still
/// reach the menu bar. It grows before the opening animation and shrinks after the closing one.
@MainActor
final class NotchController {
    private static let animationDuration = 0.35

    let screen: ScreenMetrics
    let state: NotchState
    private let model: AppModel
    private let panel = NotchPanel()
    private var machine = NotchStateMachine()
    private var pointerTimer: Timer?
    private var shrinkTask: Task<Void, Never>?

    init(model: AppModel, screen: ScreenMetrics) {
        self.model = model
        self.screen = screen
        state = NotchState(geometry: NotchGeometry(screen: screen))

        let container = NotchContainerView(frame: .zero)
        let content = NotchHostingView(rootView: NotchView(model: model, state: state))
        content.sizingOptions = []
        content.safeAreaRegions = []
        content.autoresizingMask = [.width, .height]
        container.addSubview(content)
        panel.contentView = container
        panel.onCancel = { [weak self] in self?.close() }

        container.onPointerEntered = { [weak self] in self?.startWatchingPointer() }
        container.onFilesOver = { [weak self] in self?.filesMoved() }
        container.onFilesExited = { [weak self] in
            // Growing the window mid-drag can report an exit that did not happen.
            guard let self, !self.pointerIsInside else { return }
            self.close()
        }
        container.onFilesEnded = { [weak self] in self?.endFileDrag() }
        container.onFilesDropped = { [weak self] in self?.filesDropped($0) }

        panel.setFrame(visibleFrame, display: true)
        panel.orderFrontRegardless()
        observeActivity()
    }

    /// Takes the notch off its screen for good.
    func remove() {
        pointerTimer?.invalidate()
        shrinkTask?.cancel()
        panel.orderOut(nil)
    }

    // MARK: Opening and closing

    /// Opens and stays open until toggled again, for the keyboard shortcut.
    func toggle() {
        if state.isOpen {
            close()
        } else {
            state.isPinned = true
            show(.open)
        }
    }

    func close() {
        state.isPinned = false
        show(.closed)
        machine.dismiss()
    }

    private func show(_ phase: NotchStateMachine.Phase) {
        machine.set(phase)
        let isOpen = phase == .open
        guard isOpen != state.isOpen else { return }
        if isOpen {
            shrinkTask?.cancel()
            panel.setFrame(state.geometry.windowFrame(for: state.geometry.openSize), display: true)
            model.notchWillOpen()
            startWatchingPointer()
        } else if panel.isKeyWindow {
            // Hiding is the only way to hand the keyboard back to the app the user was in.
            panel.orderOut(nil)
            panel.orderFrontRegardless()
        }
        withAnimation(.spring(duration: Self.animationDuration, bounce: isOpen ? 0.15 : 0)) {
            state.isOpen = isOpen
            if !isOpen { state.overlay = nil }
        }
        if !isOpen { resizeForClosedState() }
    }

    // MARK: Pointer

    private var pointerIsInside: Bool {
        // At the very top of the screen the pointer sits on maxY, which `contains` excludes.
        visibleFrame.insetBy(dx: 0, dy: -1).contains(NSEvent.mouseLocation)
    }

    /// Polls only while the pointer is over the notch or the notch is open. The timer runs in
    /// the default run loop mode, so it pauses while a menu is showing.
    private func startWatchingPointer() {
        guard pointerTimer == nil else { return }
        pointerTimer = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkPointer() }
        }
    }

    private func checkPointer() {
        let inside = pointerIsInside
        // A cancelled drag does not always report its end.
        if !inside || NSEvent.pressedMouseButtons == 0 { endFileDrag() }
        let staysOpen = state.isOpen && (state.isPinned || panel.isKeyWindow || state.overlay != nil)
        let phase = machine.tick(
            inside: inside,
            held: NSEvent.pressedMouseButtons != 0 || staysOpen,
            now: ProcessInfo.processInfo.systemUptime
        )
        if (phase == .open) != state.isOpen { show(phase) }
        if phase == .closed, !inside {
            pointerTimer?.invalidate()
            pointerTimer = nil
        }
    }

    // MARK: Dragging files and windows

    private func filesMoved() {
        let index = state.tiles(count: DropAction.allCases.count).index(at: NSEvent.mouseLocation)
        setOverlay(.drop(hovered: state.isOpen ? index.map { DropAction.allCases[$0] } : nil))
    }

    /// Puts the module back, and lets the pointer decide whether the notch closes.
    private func endFileDrag() {
        if case .drop = state.overlay { state.overlay = nil }
    }

    private func filesDropped(_ files: [URL]) {
        let index = state.tiles(count: DropAction.allCases.count).index(at: NSEvent.mouseLocation)
        let action = index.map { DropAction.allCases[$0] } ?? .shelf
        FileActions.perform(action, on: files, model: model)
        if action == .shelf, model.modules.enabled.contains(.shelf) {
            model.modules.select(.shelf)
            state.overlay = nil
        } else {
            close()
        }
    }

    /// Shows the snap tiles, and returns the one under the pointer.
    @discardableResult
    func windowMoved() -> SnapLayout? {
        let index = state.isOpen
            ? state.tiles(count: SnapLayout.allCases.count).index(at: NSEvent.mouseLocation) : nil
        let layout = index.map { SnapLayout.allCases[$0] }
        setOverlay(.snap(hovered: layout))
        return layout
    }

    /// Whether the pointer is close enough to the notch for a dragged window to open it.
    var pointerIsNearNotch: Bool {
        if state.isOpen { return pointerIsInside }
        let pointer = NSEvent.mouseLocation
        let notch = visibleFrame
        return abs(pointer.x - notch.midX) < 180 && pointer.y <= notch.maxY + 1 && pointer.y > notch.minY - 12
    }

    private func setOverlay(_ overlay: NotchState.Overlay) {
        if state.overlay != overlay { state.overlay = overlay }
        if !state.isOpen { show(.open) }
    }

    // MARK: Placement

    /// Where the notch shape is on screen for the current state.
    private var visibleFrame: CGRect {
        let geometry = state.geometry
        return geometry.windowFrame(
            for: state.isOpen ? geometry.openSize : geometry.closedSize(showsStrip: model.activity != nil)
        )
    }

    private func observeActivity() {
        withObservationTracking {
            _ = model.activity
        } onChange: { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                if !self.state.isOpen, self.panel.frame != self.visibleFrame { self.resizeForClosedState() }
                self.observeActivity()
            }
        }
    }

    /// Fits the window to the closed notch once the animation has finished drawing.
    private func resizeForClosedState() {
        shrinkTask?.cancel()
        let target = visibleFrame
        if target.width > panel.frame.width {
            panel.setFrame(target, display: true)
            return
        }
        shrinkTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(Self.animationDuration + 0.05))
            guard let self, !Task.isCancelled, !self.state.isOpen else { return }
            self.panel.setFrame(self.visibleFrame, display: true)
        }
    }
}

/// Keeps one notch on each chosen screen.
@MainActor
final class NotchManager {
    private let model: AppModel
    private(set) var controllers: [NotchController] = []

    init(model: AppModel) {
        self.model = model
        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.update() }
        }
        update()
    }

    func update() {
        let screens = NSScreen.screens
        let main = screens.first { $0.safeAreaInsets.top > 0 } ?? screens.first
        let wanted = (model.usesAllDisplays ? screens : [main].compactMap { $0 }).map(ScreenMetrics.init)
        // This also runs when the Dock moves, which changes nothing here.
        guard wanted != controllers.map(\.screen) else { return }
        controllers.forEach { $0.remove() }
        controllers = wanted.map { NotchController(model: model, screen: $0) }
    }

    /// The notch on the screen the pointer is on, or else the first.
    var current: NotchController? {
        controllers.first { $0.screen.frame.insetBy(dx: 0, dy: -1).contains(NSEvent.mouseLocation) }
            ?? controllers.first
    }
}

private extension ScreenMetrics {
    @MainActor
    init(_ screen: NSScreen) {
        self.init(
            frame: screen.frame,
            notchHeight: screen.safeAreaInsets.top,
            leftAreaWidth: screen.auxiliaryTopLeftArea?.width ?? 0,
            rightAreaWidth: screen.auxiliaryTopRightArea?.width ?? 0,
            menuBarHeight: screen.frame.maxY - screen.visibleFrame.maxY
        )
    }
}
