import Foundation

/// A rectangle expressed in normalized coordinates relative to a window or display.
///
/// The origin is the top-left corner and every component is expressed in the
/// closed range `0...1`. Keeping crop geometry normalized makes watchers resilient
/// to window resizing, display scale changes, and window movement.
public struct NormalizedRect: Codable, Hashable, Sendable {
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double

    public static let full = NormalizedRect(x: 0, y: 0, width: 1, height: 1)
    public static let zero = NormalizedRect(x: 0, y: 0, width: 0, height: 0)

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }

    public init(rect: CGRect) {
        self.init(
            x: Double(rect.origin.x),
            y: Double(rect.origin.y),
            width: Double(rect.size.width),
            height: Double(rect.size.height)
        )
    }

    /// Returns the intersection of this rectangle with the unit square.
    public var clamped: NormalizedRect {
        let rawX = x.isFinite ? x : 0
        let rawY = y.isFinite ? y : 0
        let rawWidth = width.isFinite ? width : 0
        let rawHeight = height.isFinite ? height : 0

        let left = min(max(rawX, 0), 1)
        let right = min(max(rawX + max(rawWidth, 0), 0), 1)
        let top = min(max(rawY, 0), 1)
        let bottom = min(max(rawY + max(rawHeight, 0), 0), 1)

        return NormalizedRect(
            x: left,
            y: top,
            width: max(0, right - left),
            height: max(0, bottom - top)
        )
    }

    public var isEmpty: Bool {
        let rect = clamped
        return rect.width <= 0 || rect.height <= 0
    }

    public var cgRect: CGRect {
        CGRect(x: x, y: y, width: width, height: height)
    }

    public var center: (x: Double, y: Double) {
        (x + width / 2, y + height / 2)
    }

    /// Scales this unit-space rectangle into a pixel or point coordinate space
    /// with a top-left origin, which is the native layout for `CGImage` and
    /// ScreenCaptureKit output.
    public func scaled(to size: CGSize) -> CGRect {
        let rect = clamped
        return CGRect(
            x: rect.x * size.width,
            y: rect.y * size.height,
            width: rect.width * size.width,
            height: rect.height * size.height
        )
    }
}

extension NormalizedRect: CustomDebugStringConvertible {
    public var debugDescription: String {
        String(
            format: "NormalizedRect(x: %.3f, y: %.3f, w: %.3f, h: %.3f)",
            x,
            y,
            width,
            height
        )
    }
}
