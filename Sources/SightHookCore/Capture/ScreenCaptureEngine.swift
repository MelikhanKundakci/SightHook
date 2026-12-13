@preconcurrency import ScreenCaptureKit
import AppKit
import CoreGraphics
import Foundation

/// ScreenCaptureKit-backed capture engine.
///
/// Window captures use `SCContentFilter(desktopIndependentWindow:)`, so
/// occluded windows remain readable while the user works elsewhere. The output
/// is sized in physical pixels with shadow framing disabled, keeping normalized
/// crop math aligned with the captured image.
public struct ScreenCaptureEngine: CaptureProviding {
    private let discovery: WindowDiscovery

    public init(discovery: WindowDiscovery = WindowDiscovery()) {
        self.discovery = discovery
    }

    public func availableWindows() async throws -> [WindowDescriptor] {
        try await discovery.availableWindows()
    }

    public func captureWindow(id: UInt32) async throws -> CapturedFrame {
        try ScreenCaptureSupport.requirePermission()
        let content = try await ScreenCaptureSupport.shareableContent()

        guard let window = content.windows.first(where: { $0.windowID == id }) else {
            throw CaptureError.windowNotFound(id)
        }

        guard window.isOnScreen else {
            throw CaptureError.windowUnavailable(ScreenCaptureSupport.offscreenReason(for: window))
        }

        let filter = SCContentFilter(desktopIndependentWindow: window)
        let configuration = makeWindowConfiguration(filter: filter)

        do {
            let image = try await SCScreenshotManager.captureImage(
                contentFilter: filter,
                configuration: configuration
            )
            return CapturedFrame(image: image, capturedAt: Date())
        } catch {
            throw ScreenCaptureSupport.map(error)
        }
    }

    /// Captures a normalized region of a display.
    ///
    /// SightHook's own windows (inspector, popover, selection overlays) are
    /// excluded from the filter so a fixed screen region never OCRs the app's
    /// own UI. The output is cropped to the requested region via
    /// `configuration.sourceRect`, so watching a small region does not capture a
    /// full 5K display bitmap on every poll.
    public func captureDisplayRegion(
        displayID: UInt32,
        normalizedRect: NormalizedRect
    ) async throws -> CapturedFrame {
        guard !normalizedRect.clamped.isEmpty else {
            throw CaptureError.invalidRegion
        }

        try ScreenCaptureSupport.requirePermission()
        let content = try await ScreenCaptureSupport.shareableContent()

        guard let display = content.displays.first(where: { $0.displayID == displayID }) else {
            throw CaptureError.displayNotFound(displayID)
        }

        let ownWindows = Self.ownProcessWindows(in: content)
        let filter = SCContentFilter(display: display, excludingWindows: ownWindows)
        let configuration = makeDisplayConfiguration(filter: filter, normalizedRect: normalizedRect)

        do {
            let image = try await SCScreenshotManager.captureImage(
                contentFilter: filter,
                configuration: configuration
            )
            return CapturedFrame(image: image, capturedAt: Date())
        } catch {
            throw ScreenCaptureSupport.map(error)
        }
    }

    private func makeWindowConfiguration(filter: SCContentFilter) -> SCStreamConfiguration {
        let configuration = SCStreamConfiguration()
        configuration.showsCursor = false
        configuration.scalesToFit = false
        configuration.captureResolution = .best

        // The macOS 14+ SDK splits window shadow suppression from display
        // shadow suppression. Both are disabled so framings never shift crops.
        configuration.ignoreShadowsSingleWindow = true
        configuration.ignoreShadowsDisplay = true

        let pixelSize = Self.pixelSize(for: filter)
        configuration.width = Int(pixelSize.width)
        configuration.height = Int(pixelSize.height)
        return configuration
    }

    private func makeDisplayConfiguration(
        filter: SCContentFilter,
        normalizedRect: NormalizedRect
    ) -> SCStreamConfiguration {
        let configuration = SCStreamConfiguration()
        configuration.showsCursor = false
        configuration.scalesToFit = false
        configuration.ignoreShadowsDisplay = true
        configuration.captureResolution = .best

        let rect = normalizedRect.clamped
        let contentRect = Self.validContentRect(for: filter)
        let scale = Self.effectiveScale(for: filter)

        // `sourceRect` is expressed in display-local points, so this captures
        // only the requested crop instead of the entire display.
        let sourceRect = CGRect(
            x: CGFloat(rect.x) * contentRect.width,
            y: CGFloat(rect.y) * contentRect.height,
            width: CGFloat(rect.width) * contentRect.width,
            height: CGFloat(rect.height) * contentRect.height
        )
        configuration.sourceRect = sourceRect

        let pixelWidth = max(1, (sourceRect.width * scale).rounded(.toNearestOrAwayFromZero))
        let pixelHeight = max(1, (sourceRect.height * scale).rounded(.toNearestOrAwayFromZero))
        configuration.width = Int(pixelWidth)
        configuration.height = Int(pixelHeight)
        return configuration
    }

    private static func ownProcessWindows(in content: SCShareableContent) -> [SCWindow] {
        let processIdentifier = ProcessInfo.processInfo.processIdentifier
        return content.windows.filter {
            $0.owningApplication?.processID == processIdentifier
        }
    }

    /// A valid content rect in points. Falls back to the main display bounds
    /// when ScreenCaptureKit reports an empty rect (e.g. a missing window).
    private static func validContentRect(for filter: SCContentFilter) -> CGRect {
        let contentRect = filter.contentRect
        if contentRect.width.isFinite,
           contentRect.height.isFinite,
           contentRect.width > 1,
           contentRect.height > 1 {
            return contentRect
        }
        return CGDisplayBounds(CGMainDisplayID())
    }

    private static func effectiveScale(for filter: SCContentFilter) -> CGFloat {
        let scale = CGFloat(filter.pointPixelScale)
        if scale.isFinite, scale > 0 {
            return scale
        }
        return NSScreen.main?.backingScaleFactor ?? 2
    }

    private static func pixelSize(for filter: SCContentFilter) -> CGSize {
        let contentRect = validContentRect(for: filter)
        let scale = effectiveScale(for: filter)

        let width = max(1, (contentRect.width * scale).rounded(.toNearestOrAwayFromZero))
        let height = max(1, (contentRect.height * scale).rounded(.toNearestOrAwayFromZero))
        return CGSize(width: width, height: height)
    }
}
