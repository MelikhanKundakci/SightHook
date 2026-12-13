import CoreGraphics
import Foundation

/// Conversions between the coordinate spaces SightHook touches:
///
/// - AppKit global space: origin at the bottom-left of the primary display,
///   positive Y upward, used by `NSScreen` and the selection overlay.
/// - CoreGraphics global space: origin at the top-left of the primary display,
///   positive Y downward, used by ScreenCaptureKit and `CGWindowList`.
/// - Image pixel space: origin at the top-left, used by `CGImage` crops.
/// - Normalized unit space: origin at the top-left with components in `0...1`.
public enum CoordinateMath {
    public static func cgGlobalRect(fromAppKitGlobal rect: CGRect, primaryDisplayHeight: CGFloat) -> CGRect {
        CGRect(
            x: rect.origin.x,
            y: primaryDisplayHeight - rect.origin.y - rect.size.height,
            width: rect.size.width,
            height: rect.size.height
        )
    }

    public static func appKitGlobalRect(fromCGGlobal rect: CGRect, primaryDisplayHeight: CGFloat) -> CGRect {
        cgGlobalRect(fromAppKitGlobal: rect, primaryDisplayHeight: primaryDisplayHeight)
    }

    public static func normalizedRect(
        forSelectionInAppKit selection: CGRect,
        relativeTo container: CGRect
    ) -> NormalizedRect {
        let selection = selection.standardized
        let container = container.standardized

        guard container.width > 0, container.height > 0 else {
            return .zero
        }

        let clipped = selection.intersection(container)
        guard !clipped.isNull, clipped.width > 0, clipped.height > 0 else {
            return .zero
        }

        let x = (clipped.minX - container.minX) / container.width
        let y = (container.maxY - clipped.maxY) / container.height

        return NormalizedRect(
            x: Double(x),
            y: Double(y),
            width: Double(clipped.width / container.width),
            height: Double(clipped.height / container.height)
        ).clamped
    }

    public static func appKitRect(
        for normalized: NormalizedRect,
        relativeTo container: CGRect
    ) -> CGRect {
        let container = container.standardized
        guard container.width > 0, container.height > 0 else {
            return .zero
        }

        let normalized = normalized.clamped
        guard !normalized.isEmpty else {
            return .zero
        }

        let width = CGFloat(normalized.width) * container.width
        let height = CGFloat(normalized.height) * container.height
        let x = container.minX + CGFloat(normalized.x) * container.width
        let top = container.maxY - CGFloat(normalized.y) * container.height

        return CGRect(x: x, y: top - height, width: width, height: height)
    }

    /// Converts a Vision-style normalized bounding box (bottom-left origin) into
    /// SightHook's top-left normalized space.
    public static func normalizedTopLeftRect(fromBottomLeftUnitRect rect: CGRect) -> NormalizedRect {
        NormalizedRect(
            x: Double(rect.minX),
            y: Double(1 - rect.maxY),
            width: Double(rect.width),
            height: Double(rect.height)
        ).clamped
    }

    public static func pixelSize(forPointSize pointSize: CGSize, backingScaleFactor: CGFloat) -> CGSize {
        CGSize(
            width: (pointSize.width * backingScaleFactor).rounded(.toNearestOrAwayFromZero),
            height: (pointSize.height * backingScaleFactor).rounded(.toNearestOrAwayFromZero)
        )
    }

    /// Produces an integral, clamped crop rectangle in `CGImage` pixel space.
    public static func pixelCropRect(
        for normalized: NormalizedRect,
        pointSize: CGSize,
        backingScaleFactor: CGFloat
    ) -> CGRect {
        pixelCropRect(
            for: normalized,
            imagePixelSize: pixelSize(forPointSize: pointSize, backingScaleFactor: backingScaleFactor)
        )
    }

    public static func pixelCropRect(
        for normalized: NormalizedRect,
        imagePixelSize: CGSize
    ) -> CGRect {
        let normalized = normalized.clamped
        let pixelWidth = imagePixelSize.width
        let pixelHeight = imagePixelSize.height

        guard !normalized.isEmpty,
              pixelWidth.isFinite, pixelHeight.isFinite,
              pixelWidth > 0, pixelHeight > 0 else {
            return .zero
        }

        let rawMinX = CGFloat(normalized.x) * pixelWidth
        let rawMaxX = CGFloat(normalized.x + normalized.width) * pixelWidth
        let rawMinY = CGFloat(normalized.y) * pixelHeight
        let rawMaxY = CGFloat(normalized.y + normalized.height) * pixelHeight

        // Cap the origin one pixel inside the edge so a rect whose origin rounds
        // up to `pixelWidth`/`pixelHeight` still yields a valid one-pixel strip
        // instead of collapsing to `.zero`.
        let maximumMinX = max(0, pixelWidth - 1)
        let maximumMinY = max(0, pixelHeight - 1)

        let minX = min(max(floorWithTolerance(rawMinX), 0), maximumMinX)
        let maxX = min(max(ceilWithTolerance(rawMaxX), minX + 1), pixelWidth)
        let minY = min(max(floorWithTolerance(rawMinY), 0), maximumMinY)
        let maxY = min(max(ceilWithTolerance(rawMaxY), minY + 1), pixelHeight)

        guard maxX > minX, maxY > minY else {
            return .zero
        }

        return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }

    private static func floorWithTolerance(_ value: CGFloat) -> CGFloat {
        floor(value + 1e-7)
    }

    private static func ceilWithTolerance(_ value: CGFloat) -> CGFloat {
        ceil(value - 1e-7)
    }

    public static func croppedImage(_ image: CGImage, to normalized: NormalizedRect) -> CGImage? {
        let cropRect = pixelCropRect(
            for: normalized,
            imagePixelSize: CGSize(width: image.width, height: image.height)
        )

        guard cropRect.width >= 1, cropRect.height >= 1 else {
            return nil
        }

        return image.cropping(to: cropRect)
    }
}
