import Foundation

/// Answers whether a watcher's target window is currently the frontmost window,
/// so the coordinator can mute alerts the user is already looking at.
///
/// The default implementation lives in `WorkspaceFrontmostWindowProvider`;
/// tests inject a lightweight mock to stay headless.
public protocol FrontmostWindowProviding: Sendable {
    func isTargetFrontmost(
        _ target: WindowTarget,
        resolvedWindow: WindowDescriptor?
    ) async -> Bool
}
