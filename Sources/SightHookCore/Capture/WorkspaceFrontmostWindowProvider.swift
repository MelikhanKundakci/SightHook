import AppKit
import CoreGraphics
import Foundation

/// A window exposed by `CGWindowListCopyWindowInfo`, reduced to the fields the
/// frontmost-window check needs. The list is ordered front-to-back.
public struct FrontmostWindowInfo: Hashable, Sendable {
    public var windowID: UInt32
    public var layer: Int
    public var alpha: Double
    public var width: Double
    public var height: Double
    public var processIdentifier: pid_t

    public init(
        windowID: UInt32,
        layer: Int,
        alpha: Double,
        width: Double,
        height: Double,
        processIdentifier: pid_t
    ) {
        self.windowID = windowID
        self.layer = layer
        self.alpha = alpha
        self.width = width
        self.height = height
        self.processIdentifier = processIdentifier
    }
}

/// Reads the real frontmost application and window from AppKit and CoreGraphics.
///
/// The decision logic is a pure static function so the window-level matching can
/// be unit-tested without AppKit, screen recording permission, or any UI.
public struct WorkspaceFrontmostWindowProvider: FrontmostWindowProviding {
    /// The bundle identifier of SightHook itself. SightHook must never mute
    /// another app's watcher just because its own inspector is in front.
    public static let sightHookBundleIdentifier = "com.melikhankundakci.sighthook"

    /// Only normal application windows (layer `0`) that are actually visible and
    /// large enough to be a real window count as the frontmost window.
    private static let minimumWindowExtent: Double = 40
    private static let minimumWindowAlpha: Double = 0.05

    public init() {}

    public func isTargetFrontmost(
        _ target: WindowTarget,
        resolvedWindow: WindowDescriptor?
    ) async -> Bool {
        let frontmost = await MainActor.run { () -> FrontmostApplicationInfo in
            let application = NSWorkspace.shared.frontmostApplication
            return FrontmostApplicationInfo(
                processIdentifier: application?.processIdentifier,
                bundleIdentifier: application?.bundleIdentifier
            )
        }

        guard let frontmostProcessIdentifier = frontmost.processIdentifier else {
            return false
        }

        return Self.isWindowFrontmost(
            target: target,
            resolvedWindow: resolvedWindow,
            frontmostProcessIdentifier: frontmostProcessIdentifier,
            frontmostBundleIdentifier: frontmost.bundleIdentifier,
            windows: Self.onScreenWindowInfo()
        )
    }

    /// Pure decision logic: given the frontmost application and the front-to-back
    /// window list, decide whether the watched window itself is in front.
    ///
    /// - Returns `false` when SightHook is frontmost, or when the frontmost app is
    ///   not the app that owns the watched window.
    /// - Returns `true` when the first normal window of that app is the watched
    ///   window, and `false` when a sibling window of the same app sits on top.
    /// - Falls back to `true` when CoreGraphics reports no usable window for the
    ///   frontmost app (the app is frontmost, so the watched window is presumed
    ///   visible).
    public static func isWindowFrontmost(
        target: WindowTarget,
        resolvedWindow: WindowDescriptor?,
        frontmostProcessIdentifier: pid_t,
        frontmostBundleIdentifier: String?,
        windows: [FrontmostWindowInfo],
        sightHookProcessIdentifier: pid_t = ProcessInfo.processInfo.processIdentifier,
        sightHookBundleIdentifier: String = WorkspaceFrontmostWindowProvider.sightHookBundleIdentifier
    ) -> Bool {
        if frontmostProcessIdentifier == sightHookProcessIdentifier {
            return false
        }
        if let frontmostBundleIdentifier,
           frontmostBundleIdentifier == sightHookBundleIdentifier {
            return false
        }

        let ownsTargetApp: Bool
        if let owningProcessIdentifier = resolvedWindow?.processIdentifier {
            ownsTargetApp = owningProcessIdentifier == frontmostProcessIdentifier
        } else {
            let owningBundleIdentifier = resolvedWindow?.bundleIdentifier ?? target.bundleIdentifier
            if let owningBundleIdentifier, let frontmostBundleIdentifier {
                ownsTargetApp = owningBundleIdentifier == frontmostBundleIdentifier
            } else {
                ownsTargetApp = false
            }
        }
        guard ownsTargetApp else {
            return false
        }

        let frontWindow = windows.first { window in
            window.processIdentifier == frontmostProcessIdentifier
                && window.layer == 0
                && window.alpha > minimumWindowAlpha
                && window.width >= minimumWindowExtent
                && window.height >= minimumWindowExtent
        }

        guard let frontWindow else {
            return true
        }

        guard let targetWindowID = resolvedWindow?.id ?? target.windowID else {
            return true
        }

        return frontWindow.windowID == targetWindowID
    }

    /// Snapshot of the on-screen window stack in front-to-back z-order.
    public static func onScreenWindowInfo() -> [FrontmostWindowInfo] {
        guard let rawWindows = CGWindowListCopyWindowInfo(
            [.optionOnScreenOnly, .excludeDesktopElements],
            kCGNullWindowID
        ) as? [[String: Any]] else {
            return []
        }

        return rawWindows.compactMap { info in
            guard
                let windowID = (info[kCGWindowNumber as String] as? NSNumber)?.uint32Value,
                let processIdentifier = (info[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value
            else {
                return nil
            }

            let layer = (info[kCGWindowLayer as String] as? NSNumber)?.intValue ?? -1
            let alpha = (info[kCGWindowAlpha as String] as? NSNumber)?.doubleValue ?? 0
            let bounds = info[kCGWindowBounds as String] as? [String: Any]
            let width = (bounds?["Width"] as? NSNumber)?.doubleValue ?? 0
            let height = (bounds?["Height"] as? NSNumber)?.doubleValue ?? 0

            return FrontmostWindowInfo(
                windowID: windowID,
                layer: layer,
                alpha: alpha,
                width: width,
                height: height,
                processIdentifier: processIdentifier
            )
        }
    }
}

private struct FrontmostApplicationInfo: Sendable {
    var processIdentifier: pid_t?
    var bundleIdentifier: String?
}
