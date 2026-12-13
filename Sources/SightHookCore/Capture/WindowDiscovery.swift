@preconcurrency import ScreenCaptureKit
import AppKit
import CoreGraphics
import Foundation

enum ScreenCaptureSupport {
    static func requirePermission() throws {
        guard CGPreflightScreenCaptureAccess() else {
            throw CaptureError.screenRecordingPermissionDenied
        }
    }

    static func shareableContent() async throws -> SCShareableContent {
        do {
            return try await SCShareableContent.excludingDesktopWindows(
                false,
                onScreenWindowsOnly: false
            )
        } catch {
            throw map(error)
        }
    }

    static func map(_ error: Error) -> CaptureError {
        if let captureError = error as? CaptureError {
            return captureError
        }

        if !CGPreflightScreenCaptureAccess() {
            return .screenRecordingPermissionDenied
        }

        let nsError = error as NSError
        if nsError.domain == "SCStreamErrorDomain", nsError.code == -3801 {
            return .screenRecordingPermissionDenied
        }

        return .captureFailed(nsError.localizedDescription)
    }

    static func offscreenReason(for window: SCWindow) -> String {
        if window.isActive {
            return "The target window is parked in Stage Manager."
        }
        if let processIdentifier = window.owningApplication?.processID,
           NSRunningApplication(processIdentifier: processIdentifier)?.isHidden == true {
            return "The target application is hidden (⌘H)."
        }
        return "The target window is minimized or off-screen."
    }
}

/// Discovers shareable windows, including occluded and off-screen windows.
///
/// SightHook's own process, bundle, and overlay windows are removed from the
/// candidate list so the region picker can never lock onto SightHook itself.
public struct WindowDiscovery: Sendable {
    public var excludedBundleIdentifiers: Set<String>
    public var excludedApplicationNames: Set<String>
    public var excludedProcessIdentifiers: Set<pid_t>
    public var minimumWindowSize: CGSize

    public init(
        excludedBundleIdentifiers: Set<String> = ["com.melikhankundakci.sighthook"],
        excludedApplicationNames: Set<String> = ["SightHook"],
        excludedProcessIdentifiers: Set<pid_t> = [ProcessInfo.processInfo.processIdentifier],
        minimumWindowSize: CGSize = CGSize(width: 80, height: 60)
    ) {
        self.excludedBundleIdentifiers = excludedBundleIdentifiers
        self.excludedApplicationNames = excludedApplicationNames
        self.excludedProcessIdentifiers = excludedProcessIdentifiers
        self.minimumWindowSize = minimumWindowSize
    }

    public func availableWindows() async throws -> [WindowDescriptor] {
        try ScreenCaptureSupport.requirePermission()
        let content = try await ScreenCaptureSupport.shareableContent()
        var hiddenProcessCache: [pid_t: Bool] = [:]

        return content.windows
            .compactMap { window in
                descriptor(for: window, hiddenProcessCache: &hiddenProcessCache)
            }
            .filter(isCandidate)
            .sorted(by: Self.sortOrder)
    }

    private func descriptor(
        for window: SCWindow,
        hiddenProcessCache: inout [pid_t: Bool]
    ) -> WindowDescriptor? {
        // Only normal application windows are capture candidates. Desktop
        // wallpaper, the Dock, Control Center, and other overlays live on
        // non-zero layers.
        guard window.windowLayer == 0 else {
            return nil
        }

        guard let application = window.owningApplication else {
            return nil
        }

        let processIdentifier = application.processID
        let applicationHidden: Bool
        if let cached = hiddenProcessCache[processIdentifier] {
            applicationHidden = cached
        } else {
            applicationHidden = NSRunningApplication(
                processIdentifier: processIdentifier
            )?.isHidden ?? false
            hiddenProcessCache[processIdentifier] = applicationHidden
        }

        return WindowDescriptor(
            id: window.windowID,
            bundleIdentifier: application.bundleIdentifier,
            applicationName: application.applicationName,
            title: window.title ?? "",
            frame: ScreenRect(window.frame),
            processIdentifier: processIdentifier,
            isOnScreen: window.isOnScreen,
            isMinimized: !window.isOnScreen && !window.isActive && !applicationHidden,
            isActive: window.isActive,
            isApplicationHidden: applicationHidden,
            windowLayer: window.windowLayer
        )
    }

    func isCandidate(_ window: WindowDescriptor) -> Bool {
        guard window.windowLayer == 0 else {
            return false
        }
        if excludedProcessIdentifiers.contains(window.processIdentifier) {
            return false
        }
        if let bundleIdentifier = window.bundleIdentifier,
           excludedBundleIdentifiers.contains(bundleIdentifier) {
            return false
        }
        if let applicationName = window.applicationName,
           excludedApplicationNames.contains(applicationName) {
            return false
        }
        if window.frame.isEmpty {
            return false
        }
        if window.frame.width < Double(minimumWindowSize.width)
            || window.frame.height < Double(minimumWindowSize.height) {
            return false
        }
        return true
    }

    private static func sortOrder(_ lhs: WindowDescriptor, _ rhs: WindowDescriptor) -> Bool {
        let lhsApplication = lhs.applicationName?.lowercased() ?? ""
        let rhsApplication = rhs.applicationName?.lowercased() ?? ""
        if lhsApplication != rhsApplication {
            return lhsApplication < rhsApplication
        }

        let lhsTitle = lhs.title.lowercased()
        let rhsTitle = rhs.title.lowercased()
        if lhsTitle != rhsTitle {
            return lhsTitle < rhsTitle
        }

        return lhs.id < rhs.id
    }
}
