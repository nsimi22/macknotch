import AppKit
import SwiftUI

/// A borderless window that floats over the menu bar and never takes keyboard focus.
final class NotchPanel: NSPanel {
    init() {
        super.init(
            contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false
        )
        level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 3)
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        backgroundColor = .clear
        isOpaque = false
        hasShadow = false
        isMovable = false
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    /// AppKit would otherwise push the window down below the menu bar.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

/// The panel never becomes key, so without this every first click would be swallowed.
final class NotchHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Reports the pointer arriving and files being dragged in.
final class NotchContainerView: NSView {
    var onPointerEntered: () -> Void = {}
    var acceptsFiles: () -> Bool = { false }
    var onFilesEntered: () -> Void = {}
    var onFilesExited: () -> Void = {}
    var onFilesDropped: ([URL]) -> Void = { _ in }

    override init(frame: NSRect) {
        super.init(frame: frame)
        registerForDraggedTypes([.fileURL])
        addTrackingArea(NSTrackingArea(
            rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self
        ))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func mouseEntered(with event: NSEvent) { onPointerEntered() }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        // A drag with a source inside this app is a file on its way out of the shelf.
        guard sender.draggingSource == nil, acceptsFiles(), !files(in: sender).isEmpty else { return [] }
        onFilesEntered()
        return .copy
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        sender.draggingSource == nil && acceptsFiles() ? .copy : []
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        if sender?.draggingSource == nil { onFilesExited() }
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let urls = files(in: sender)
        guard !urls.isEmpty else { return false }
        onFilesDropped(urls)
        return true
    }

    private func files(in sender: NSDraggingInfo) -> [URL] {
        sender.draggingPasteboard.readObjects(
            forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]
        ) as? [URL] ?? []
    }
}
