import CoreGraphics
import Foundation

public struct CapturedFrame: @unchecked Sendable {
    public let image: CGImage
    public let capturedAt: Date

    public init(image: CGImage, capturedAt: Date = Date()) {
        self.image = image
        self.capturedAt = capturedAt
    }

    public var pixelSize: CGSize {
        CGSize(width: image.width, height: image.height)
    }
}

public struct WindowDescriptor: Identifiable, Hashable, Sendable {
    public var id: UInt32
    public var bundleIdentifier: String?
    public var applicationName: String?
    public var title: String
    /// The window frame in CoreGraphics global screen coordinates (top-left origin, points).
    public var frame: ScreenRect
    public var processIdentifier: pid_t
    public var isOnScreen: Bool
    public var isMinimized: Bool
    /// ScreenCaptureKit reports Stage Manager windows as off-screen but active.
    public var isActive: Bool
    /// Whether the owning application is hidden with Cmd+H.
    public var isApplicationHidden: Bool
    /// ScreenCaptureKit's window layer. Layer `0` is a normal application
    /// window; system surfaces (Dock, wallpaper, overlays) use other layers.
    public var windowLayer: Int

    public init(
        id: UInt32,
        bundleIdentifier: String?,
        applicationName: String?,
        title: String,
        frame: ScreenRect,
        processIdentifier: pid_t,
        isOnScreen: Bool,
        isMinimized: Bool = false,
        isActive: Bool = false,
        isApplicationHidden: Bool = false,
        windowLayer: Int = 0
    ) {
        self.id = id
        self.bundleIdentifier = bundleIdentifier
        self.applicationName = applicationName
        self.title = title
        self.frame = frame
        self.processIdentifier = processIdentifier
        self.isOnScreen = isOnScreen
        self.isMinimized = isMinimized
        self.isActive = isActive
        self.isApplicationHidden = isApplicationHidden
        self.windowLayer = windowLayer
    }

    public var isOffscreen: Bool {
        !isOnScreen
    }
}

public enum CaptureError: Error, LocalizedError, Equatable, Sendable {
    case screenRecordingPermissionDenied
    case windowNotFound(UInt32)
    case noMatchingWindow
    case windowUnavailable(String)
    case displayNotFound(UInt32)
    case invalidRegion
    case captureFailed(String)

    public var errorDescription: String? {
        switch self {
        case .screenRecordingPermissionDenied:
            return "Screen Recording permission is required to read window content."
        case .windowNotFound(let id):
            return "The target window (\(id)) could not be found."
        case .noMatchingWindow:
            return "No window matching the saved application and title was found."
        case .windowUnavailable(let reason):
            return "The target window is unavailable: \(reason)"
        case .displayNotFound(let id):
            return "The display (\(id)) could not be found."
        case .invalidRegion:
            return "The selected capture region is invalid."
        case .captureFailed(let reason):
            return "Screen capture failed: \(reason)"
        }
    }
}

/// Abstraction over ScreenCaptureKit so the core engine can be tested headlessly.
public protocol CaptureProviding: Sendable {
    func availableWindows() async throws -> [WindowDescriptor]
    func captureWindow(id: UInt32) async throws -> CapturedFrame
    func captureDisplayRegion(displayID: UInt32, normalizedRect: NormalizedRect) async throws -> CapturedFrame
}
