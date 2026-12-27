import AppKit
import SwiftUI

/// Dims every screen for 20 seconds, with a button to skip.
@MainActor
enum EyeBreak {
    static let length: TimeInterval = 20
    private static var windows: [NSWindow] = []
    private static var timeout: Task<Void, Never>?

    static func show() {
        guard windows.isEmpty else { return }
        let end = Date().addingTimeInterval(length)
        windows = NSScreen.screens.map { screen in
            let window = NSPanel(
                contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false
            )
            window.level = .screenSaver
            window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            window.isOpaque = false
            window.backgroundColor = .clear
            window.hidesOnDeactivate = false
            window.isReleasedWhenClosed = false
            window.contentView = NotchHostingView(rootView: EyeBreakView(end: end, skip: hide))
            window.setFrame(screen.frame, display: true)
            window.orderFrontRegardless()
            return window
        }
        timeout = Task {
            try? await Task.sleep(for: .seconds(length))
            if !Task.isCancelled { hide() }
        }
    }

    static func hide() {
        timeout?.cancel()
        windows.forEach { $0.orderOut(nil) }
        windows = []
    }
}

private struct EyeBreakView: View {
    let end: Date
    let skip: () -> Void

    var body: some View {
        ZStack {
            Color.black.opacity(0.88)
            VStack(spacing: 18) {
                Image(systemName: "eye").font(.system(size: 44))
                Text("Look at something far away").font(.largeTitle.weight(.semibold))
                Text(timerInterval: Date()...max(end, Date()), countsDown: true).font(.title.monospacedDigit())
                Button("Skip", action: skip).controlSize(.large)
            }
            .foregroundStyle(.white)
        }
        .environment(\.colorScheme, .dark)
    }
}
