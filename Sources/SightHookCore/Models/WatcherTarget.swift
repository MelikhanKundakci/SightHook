import Foundation

/// The window or fixed screen area a watcher reads from.
public struct WatcherTarget: Codable, Hashable, Sendable {
    public enum Mode: String, Codable, CaseIterable, Sendable {
        case window
        case fixedScreenRegion = "fixed_screen_region"
    }

    public var mode: Mode
    public var window: WindowTarget?
    public var fixedRegion: FixedScreenRegion?

    public init(window: WindowTarget) {
        self.mode = .window
        self.window = window
        self.fixedRegion = nil
    }

    public init(fixedRegion: FixedScreenRegion) {
        self.mode = .fixedScreenRegion
        self.window = nil
        self.fixedRegion = fixedRegion
    }
}

/// A stable reference to a specific window plus the normalized crop within it.
///
/// The window ID is used for the fast path. Bundle identifier and title are the
/// fallback identity used to re-attach after an app relaunches or a window is
/// recreated.
public struct WindowTarget: Codable, Hashable, Sendable {
    public var windowID: UInt32?
    public var bundleIdentifier: String?
    public var applicationName: String
    public var windowTitle: String
    public var normalizedCrop: NormalizedRect
    public var lastKnownFrame: ScreenRect?

    public init(
        windowID: UInt32?,
        bundleIdentifier: String?,
        applicationName: String,
        windowTitle: String,
        normalizedCrop: NormalizedRect,
        lastKnownFrame: ScreenRect? = nil
    ) {
        self.windowID = windowID
        self.bundleIdentifier = bundleIdentifier
        self.applicationName = applicationName
        self.windowTitle = windowTitle
        self.normalizedCrop = normalizedCrop
        self.lastKnownFrame = lastKnownFrame
    }
}

/// A fallback target for content that has no stable window identity, such as a
/// game overlay or a static strip of the desktop.
public struct FixedScreenRegion: Codable, Hashable, Sendable {
    public var displayID: UInt32
    public var displayName: String?
    public var normalizedCrop: NormalizedRect

    public init(displayID: UInt32, displayName: String? = nil, normalizedCrop: NormalizedRect) {
        self.displayID = displayID
        self.displayName = displayName
        self.normalizedCrop = normalizedCrop
    }
}
