import CoreGraphics
import Foundation

/// A rectangle in global screen coordinates, stored with plain numeric fields so
/// persisted watcher JSON stays portable and readable.
///
/// Coordinates are in points and follow the coordinate-space documented by the
/// property that owns them. Window descriptors use CoreGraphics' top-left global
/// space, while live overlay selections use AppKit's bottom-left global space.
public struct ScreenRect: Codable, Hashable, Sendable {
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }

    public init(_ rect: CGRect) {
        self.init(
            x: Double(rect.origin.x),
            y: Double(rect.origin.y),
            width: Double(rect.size.width),
            height: Double(rect.size.height)
        )
    }

    public var cgRect: CGRect {
        CGRect(x: x, y: y, width: width, height: height)
    }

    public var isEmpty: Bool {
        width <= 0 || height <= 0
    }
}

extension ScreenRect: CustomDebugStringConvertible {
    public var debugDescription: String {
        String(
            format: "ScreenRect(x: %.3f, y: %.3f, w: %.3f, h: %.3f)",
            x,
            y,
            width,
            height
        )
    }
}
