import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// Equal tiles in a row. Drawing and hit testing both use it, because a drag never reaches
/// the views themselves.
public struct TileRow: Equatable, Sendable {
    public let count: Int
    public let bounds: CGRect
    public let spacing: CGFloat

    public init(count: Int, bounds: CGRect, spacing: CGFloat = 10) {
        self.count = count
        self.bounds = bounds
        self.spacing = spacing
    }

    public var tileWidth: CGFloat {
        guard count > 0 else { return 0 }
        return (bounds.width - spacing * CGFloat(count - 1)) / CGFloat(count)
    }

    public func index(at point: CGPoint) -> Int? {
        guard count > 0, bounds.contains(point) else { return nil }
        let offset = point.x - bounds.minX
        let index = Int(offset / (tileWidth + spacing))
        return index < count && offset - CGFloat(index) * (tileWidth + spacing) <= tileWidth ? index : nil
    }
}
