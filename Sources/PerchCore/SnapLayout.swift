import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// Places a window can snap to.
public enum SnapLayout: String, CaseIterable, Identifiable, Sendable {
    case leftHalf, rightHalf, leftThird, centerThird, rightThird
    case topLeft, topRight, bottomLeft, bottomRight, maximize

    public var id: String { rawValue }

    public var title: String { localized(englishTitle) }

    private var englishTitle: String {
        switch self {
        case .leftHalf: "Left half"
        case .rightHalf: "Right half"
        case .leftThird: "Left third"
        case .centerThird: "Center third"
        case .rightThird: "Right third"
        case .topLeft: "Top left"
        case .topRight: "Top right"
        case .bottomLeft: "Bottom left"
        case .bottomRight: "Bottom right"
        case .maximize: "Fill"
        }
    }

    /// The part of the screen this covers, from 0 to 1, with y measured down from the top.
    public var unitRect: CGRect {
        let third = 1.0 / 3
        return switch self {
        case .leftHalf: CGRect(x: 0, y: 0, width: 0.5, height: 1)
        case .rightHalf: CGRect(x: 0.5, y: 0, width: 0.5, height: 1)
        case .leftThird: CGRect(x: 0, y: 0, width: third, height: 1)
        case .centerThird: CGRect(x: third, y: 0, width: third, height: 1)
        case .rightThird: CGRect(x: 2 * third, y: 0, width: third, height: 1)
        case .topLeft: CGRect(x: 0, y: 0, width: 0.5, height: 0.5)
        case .topRight: CGRect(x: 0.5, y: 0, width: 0.5, height: 0.5)
        case .bottomLeft: CGRect(x: 0, y: 0.5, width: 0.5, height: 0.5)
        case .bottomRight: CGRect(x: 0.5, y: 0.5, width: 0.5, height: 0.5)
        case .maximize: CGRect(x: 0, y: 0, width: 1, height: 1)
        }
    }

    /// The window frame for the Accessibility API, which measures down from the top of the
    /// primary screen, while AppKit's `visibleFrame` measures up from its bottom.
    public func accessibilityFrame(visibleFrame: CGRect, primaryScreenHeight: CGFloat) -> CGRect {
        let top = primaryScreenHeight - visibleFrame.maxY
        let unit = unitRect
        let minX = (visibleFrame.minX + unit.minX * visibleFrame.width).rounded()
        let maxX = (visibleFrame.minX + unit.maxX * visibleFrame.width).rounded()
        let minY = (top + unit.minY * visibleFrame.height).rounded()
        let maxY = (top + unit.maxY * visibleFrame.height).rounded()
        return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }
}
