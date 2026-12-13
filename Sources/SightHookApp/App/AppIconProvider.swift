import AppKit
import SightHookCore

@MainActor
final class AppIconProvider {
    private var cache: [String: NSImage] = [:]

    func icon(for window: WindowDescriptor?) -> NSImage? {
        guard let window else {
            return nil
        }

        if let bundleIdentifier = window.bundleIdentifier,
           let icon = icon(forBundleIdentifier: bundleIdentifier) {
            return icon
        }

        if let runningApplication = NSRunningApplication(
            processIdentifier: window.processIdentifier
        ), let icon = runningApplication.icon {
            return icon
        }

        return nil
    }

    func icon(forBundleIdentifier bundleIdentifier: String?) -> NSImage? {
        guard let bundleIdentifier, !bundleIdentifier.isEmpty else {
            return nil
        }

        if let cached = cache[bundleIdentifier] {
            return cached
        }

        if let runningApplication = NSRunningApplication
            .runningApplications(withBundleIdentifier: bundleIdentifier)
            .first,
           let icon = runningApplication.icon {
            cache[bundleIdentifier] = icon
            return icon
        }

        guard let applicationURL = NSWorkspace.shared.urlForApplication(
            withBundleIdentifier: bundleIdentifier
        ) else {
            return nil
        }

        let icon = NSWorkspace.shared.icon(forFile: applicationURL.path)
        cache[bundleIdentifier] = icon
        return icon
    }
}
