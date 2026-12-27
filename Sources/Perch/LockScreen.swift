import AppKit
import PerchCore
import SwiftUI

/// Shows what is playing on the lock screen. Apple offers no official way to draw there, so this
/// looks private functions up while running, and shows nothing if they are gone.
@MainActor
final class LockScreenPlayer {
    private let model: AppModel
    private var panel: NSPanel?
    private var space: Int32?

    init(model: AppModel) {
        self.model = model
        let center = DistributedNotificationCenter.default()
        center.addObserver(forName: .init("com.apple.screenIsLocked"), object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.show() }
        }
        center.addObserver(forName: .init("com.apple.screenIsUnlocked"), object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.hide() }
        }
    }

    private func show() {
        guard model.showsLockScreen, model.media.nowPlaying != nil, panel == nil,
              let screen = NSScreen.screens.first, let windows = LockScreenWindows.shared,
              let space = space ?? windows.makeSpace() else { return }
        self.space = space
        let size = CGSize(width: 360, height: 104)
        let panel = NSPanel(
            contentRect: CGRect(
                x: screen.frame.midX - size.width / 2, y: screen.frame.minY + screen.frame.height * 0.2,
                width: size.width, height: size.height
            ),
            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false
        )
        panel.level = .screenSaver
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary]
        panel.contentView = NotchHostingView(rootView: LockScreenView(media: model.media))
        panel.orderFrontRegardless()
        windows.add(panel, to: space)
        self.panel = panel
    }

    private func hide() {
        panel?.orderOut(nil)
        panel = nil
    }
}

/// A window layer that macOS keeps above the lock screen.
struct LockScreenWindows {
    static let shared = LockScreenWindows()

    private typealias Connection = @convention(c) () -> Int32
    private typealias Create = @convention(c) (Int32, Int32, Int32) -> Int32
    private typealias SetLevel = @convention(c) (Int32, Int32, Int32) -> Int32
    private typealias Show = @convention(c) (Int32, CFArray) -> Int32
    private typealias Add = @convention(c) (Int32, Int32, CFArray, Int32) -> Int32

    private let connection: Int32
    private let create: Create
    private let setLevel: SetLevel
    private let show: Show
    private let add: Add

    private init?() {
        guard let library = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY),
              let connection = dlsym(library, "SLSMainConnectionID"), let create = dlsym(library, "SLSSpaceCreate"),
              let setLevel = dlsym(library, "SLSSpaceSetAbsoluteLevel"), let show = dlsym(library, "SLSShowSpaces"),
              let add = dlsym(library, "SLSSpaceAddWindowsAndRemoveFromSpaces") else { return nil }
        self.connection = unsafeBitCast(connection, to: Connection.self)()
        self.create = unsafeBitCast(create, to: Create.self)
        self.setLevel = unsafeBitCast(setLevel, to: SetLevel.self)
        self.show = unsafeBitCast(show, to: Show.self)
        self.add = unsafeBitCast(add, to: Add.self)
    }

    func makeSpace() -> Int32? {
        let space = create(connection, 1, 0)
        guard space != 0 else { return nil }
        // The level of notifications on the lock screen.
        _ = setLevel(connection, space, 400)
        _ = show(connection, [space] as CFArray)
        return space
    }

    @MainActor
    func add(_ window: NSWindow, to space: Int32) {
        _ = add(connection, space, [window.windowNumber] as CFArray, 7)
    }
}

struct LockScreenView: View {
    let media: MediaController

    var body: some View {
        HStack(spacing: 14) {
            if let track = media.nowPlaying {
                Artwork(url: track.artworkURL, cornerRadius: 10).frame(width: 72, height: 72)
                VStack(alignment: .leading, spacing: 3) {
                    Text(track.title).font(.headline)
                    Text(track.artist).font(.subheadline).foregroundStyle(.white.opacity(0.7))
                    HStack(spacing: 18) {
                        button("backward.fill", "Previous", .previous)
                        button(track.isPlaying ? "pause.fill" : "play.fill", track.isPlaying ? "Pause" : "Play", .playPause)
                        button("forward.fill", "Next", .next)
                    }
                }
                .lineLimit(1)
                Spacer(minLength: 0)
            }
        }
        .padding(16)
        .frame(width: 360, height: 104)
        .foregroundStyle(.white)
        .background(.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 24))
        .environment(\.colorScheme, .dark)
    }

    private func button(_ symbol: String, _ label: LocalizedStringKey, _ command: MediaPlayer.Command) -> some View {
        Button { media.send(command) } label: {
            Image(systemName: symbol).frame(width: 28, height: 24).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}
