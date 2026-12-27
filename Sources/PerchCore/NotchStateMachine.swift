import Foundation

/// Decides when the notch opens and closes. It has no timers of its own: the app calls
/// `tick` with the pointer's position while the pointer is near or the notch is open.
public struct NotchStateMachine: Equatable, Sendable {
    public enum Phase: Equatable, Sendable {
        case closed
        case open
    }

    public private(set) var phase: Phase = .closed

    /// Hover time before opening, so passing over on the way to the menu bar does nothing.
    public var openDelay: TimeInterval
    /// Time outside before closing, so a small slip does not close it.
    public var closeDelay: TimeInterval

    /// When the pointer began arguing for the other phase.
    private var pendingSince: TimeInterval?

    public init(openDelay: TimeInterval = 0.12, closeDelay: TimeInterval = 0.35) {
        self.openDelay = openDelay
        self.closeDelay = closeDelay
    }

    /// - Parameters:
    ///   - inside: whether the pointer is over the notch.
    ///   - held: whether a mouse button is down. A drag that starts in the shelf leaves the
    ///     notch with the button held, and must not close it halfway through.
    ///   - now: a monotonic time in seconds.
    @discardableResult
    public mutating func tick(inside: Bool, held: Bool, now: TimeInterval) -> Phase {
        let wantsChange = phase == .closed ? inside && !held : !inside && !held
        guard wantsChange else {
            pendingSince = nil
            return phase
        }
        let since = pendingSince ?? now
        pendingSince = since
        if now - since >= (phase == .closed ? openDelay : closeDelay) {
            set(phase == .closed ? .open : .closed)
        }
        return phase
    }

    /// Opens or closes at once, for clicks and file drags.
    public mutating func set(_ newPhase: Phase) {
        phase = newPhase
        pendingSince = nil
    }
}
