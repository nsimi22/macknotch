import AppKit
import Observation
import PerchCore
import SwiftUI

/// Places the notch window and opens and closes it.
///
/// The window is only as big as what it shows, so clicks beside the closed notch still
/// reach the menu bar. It grows before the opening animation and shrinks after the closing one.
@MainActor
final class NotchController {
    private static let animationDuration = 0.35

    private let model: AppModel
    private let panel = NotchPanel()
    private var machine = NotchStateMachine()
    private var pointerTimer: Timer?
    private var shrinkTask: Task<Void, Never>?

    init(model: AppModel) {
        self.model = model

        let container = NotchContainerView(frame: .zero)
        let content = NotchHostingView(rootView: NotchView(model: model))
        content.sizingOptions = []
        content.safeAreaRegions = []
        content.autoresizingMask = [.width, .height]
        container.addSubview(content)
        panel.contentView = container

        container.onPointerEntered = { [weak self] in self?.startWatchingPointer() }
        container.acceptsFiles = { [weak model] in model?.modules.enabled.contains(.shelf) ?? false }
        container.onFilesEntered = { [weak self] in
            self?.model.modules.select(.shelf)
            self?.show(.open)
        }
        container.onFilesExited = { [weak self] in
            // Growing the window mid-drag can report an exit that did not happen.
            guard let self, !self.pointerIsInside else { return }
            self.show(.closed)
        }
        container.onFilesDropped = { [weak model] in model?.shelf.add($0) }

        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.updateScreen() }
        }

        updateScreen()
        panel.orderFrontRegardless()
        observeStrip()
    }

    // MARK: Placement

    private func updateScreen() {
        guard let screen = NSScreen.screens.first(where: { $0.safeAreaInsets.top > 0 }) ?? NSScreen.screens.first
        else { return }
        model.geometry = NotchGeometry(screen: ScreenMetrics(screen))
        panel.setFrame(visibleFrame, display: true)
    }

    /// Where the notch shape is on screen for the current state.
    private var visibleFrame: CGRect {
        let geometry = model.geometry
        return geometry.windowFrame(
            for: model.isOpen ? geometry.openSize : geometry.closedSize(showsStrip: model.showsStrip)
        )
    }

    private func observeStrip() {
        withObservationTracking {
            _ = model.showsStrip
        } onChange: { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                if !self.model.isOpen { self.resizeForClosedState() }
                self.observeStrip()
            }
        }
    }

    // MARK: Opening and closing

    private var pointerIsInside: Bool {
        // At the very top of the screen the pointer sits on maxY, which `contains` excludes.
        visibleFrame.insetBy(dx: 0, dy: -1).contains(NSEvent.mouseLocation)
    }

    /// Polls only while the pointer is over the notch or the notch is open. The timer runs in
    /// the default run loop mode, so it pauses while a context menu is showing.
    private func startWatchingPointer() {
        guard pointerTimer == nil else { return }
        pointerTimer = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkPointer() }
        }
    }

    private func checkPointer() {
        let inside = pointerIsInside
        let phase = machine.tick(
            inside: inside,
            held: NSEvent.pressedMouseButtons != 0,
            now: ProcessInfo.processInfo.systemUptime
        )
        if (phase == .open) != model.isOpen { show(phase) }
        if phase == .closed, !inside {
            pointerTimer?.invalidate()
            pointerTimer = nil
        }
    }

    private func show(_ phase: NotchStateMachine.Phase) {
        machine.set(phase)
        let isOpen = phase == .open
        guard isOpen != model.isOpen else { return }
        if isOpen {
            shrinkTask?.cancel()
            let geometry = model.geometry
            panel.setFrame(geometry.windowFrame(for: geometry.openSize), display: true)
            model.media.refresh()
            model.calendar.refresh()
            model.shelf.removeMissing()
            startWatchingPointer()
        }
        withAnimation(.spring(duration: Self.animationDuration, bounce: isOpen ? 0.15 : 0)) {
            model.isOpen = isOpen
        }
        if !isOpen { resizeForClosedState() }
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
            guard let self, !Task.isCancelled, !self.model.isOpen else { return }
            self.panel.setFrame(self.visibleFrame, display: true)
        }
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
