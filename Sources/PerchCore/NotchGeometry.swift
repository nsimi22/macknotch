#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation

/// The facts about a screen that decide where the notch goes. Coordinates are AppKit's:
/// the origin is bottom-left and y grows upward.
public struct ScreenMetrics: Equatable, Sendable {
    public var frame: CGRect
    /// Height of the physical notch, or 0 when the screen has none.
    public var notchHeight: CGFloat
    /// Width of the usable menu bar to the left and right of a physical notch.
    public var leftAreaWidth: CGFloat
    public var rightAreaWidth: CGFloat
    public var menuBarHeight: CGFloat

    public init(
        frame: CGRect,
        notchHeight: CGFloat,
        leftAreaWidth: CGFloat,
        rightAreaWidth: CGFloat,
        menuBarHeight: CGFloat
    ) {
        self.frame = frame
        self.notchHeight = notchHeight
        self.leftAreaWidth = leftAreaWidth
        self.rightAreaWidth = rightAreaWidth
        self.menuBarHeight = menuBarHeight
    }

    public var hasNotch: Bool {
        notchHeight > 0 && leftAreaWidth > 0 && rightAreaWidth > 0
    }
}

public struct NotchGeometry: Equatable, Sendable {
    public static let openContentSize = CGSize(width: 720, height: 244)
    static let fallbackNotchWidth: CGFloat = 190
    static let minimumBarHeight: CGFloat = 24

    public let screen: ScreenMetrics

    public init(screen: ScreenMetrics) {
        self.screen = screen
    }

    /// The physical notch, or a drawn stand-in on screens without one.
    public var notchSize: CGSize {
        guard screen.hasNotch else {
            return CGSize(
                width: Self.fallbackNotchWidth,
                height: max(screen.menuBarHeight, Self.minimumBarHeight)
            )
        }
        return CGSize(
            width: screen.frame.width - screen.leftAreaWidth - screen.rightAreaWidth,
            height: screen.notchHeight
        )
    }

    /// Width added on each side of the closed notch while the live strip is showing.
    public var stripWingWidth: CGFloat { max(notchSize.height + 8, 52) }

    public func closedSize(showsStrip: Bool) -> CGSize {
        CGSize(
            width: notchSize.width + (showsStrip ? 2 * stripWingWidth : 0),
            height: notchSize.height
        )
    }

    /// Open content sits below the notch, so the notch's own height is added on top.
    public var openSize: CGSize {
        CGSize(
            width: min(Self.openContentSize.width, screen.frame.width),
            height: Self.openContentSize.height + notchSize.height
        )
    }

    /// Centers a window of the given size on the notch, flush with the top of the screen.
    public func windowFrame(for size: CGSize) -> CGRect {
        let centerX = screen.hasNotch
            ? screen.frame.minX + screen.leftAreaWidth + notchSize.width / 2
            : screen.frame.midX
        return CGRect(
            x: (centerX - size.width / 2).rounded(),
            y: screen.frame.maxY - size.height,
            width: size.width,
            height: size.height
        )
    }
}
