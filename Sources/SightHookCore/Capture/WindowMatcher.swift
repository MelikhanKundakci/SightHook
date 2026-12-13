import Foundation

/// Deterministically re-identifies a saved window after it is recreated or moved.
public struct WindowMatcher: Sendable {
    public init() {}

    public func match(
        target: WindowTarget,
        in windows: [WindowDescriptor]
    ) -> WindowDescriptor? {
        let onScreenWindows = windows.filter(\.isOnScreen)

        if let windowID = target.windowID,
           let exactWindow = onScreenWindows.first(where: { $0.id == windowID }),
           applicationMatches(target: target, window: exactWindow) {
            return exactWindow
        }

        let applicationCandidates = onScreenWindows.filter {
            applicationMatches(target: target, window: $0)
        }
        guard !applicationCandidates.isEmpty else {
            return nil
        }

        let targetTitle = normalizedTitle(target.windowTitle)
        if !targetTitle.isEmpty {
            let exactTitleMatches = applicationCandidates.filter {
                normalizedTitle($0.title) == targetTitle
            }
            if !exactTitleMatches.isEmpty {
                return closest(exactTitleMatches, to: target.lastKnownFrame)
            }

            let fuzzyTitleMatches = applicationCandidates.filter { window in
                let candidateTitle = normalizedTitle(window.title)
                guard !candidateTitle.isEmpty else {
                    return false
                }
                return candidateTitle.contains(targetTitle) || targetTitle.contains(candidateTitle)
            }
            if !fuzzyTitleMatches.isEmpty {
                return closest(fuzzyTitleMatches, to: target.lastKnownFrame)
            }
        }

        // The application may have relabeled its only remaining window.
        if applicationCandidates.count == 1 {
            return applicationCandidates[0]
        }

        return nil
    }

    public func identityMatches(
        target: WindowTarget,
        window: WindowDescriptor
    ) -> Bool {
        if let windowID = target.windowID, window.id == windowID {
            return true
        }

        guard applicationMatches(target: target, window: window) else {
            return false
        }

        // A different window ID of the same app is only the watched window when
        // its title identifies it. Without this guard, an unrelated off-screen
        // helper/panel window (same bundle, different title) would be reported
        // as the watched window merely being unavailable.
        let targetTitle = normalizedTitle(target.windowTitle)
        guard !targetTitle.isEmpty else {
            return true
        }

        let candidateTitle = normalizedTitle(window.title)
        guard !candidateTitle.isEmpty else {
            return false
        }

        return candidateTitle == targetTitle
    }

    private func applicationMatches(
        target: WindowTarget,
        window: WindowDescriptor
    ) -> Bool {
        if let bundleIdentifier = target.bundleIdentifier,
           !bundleIdentifier.isEmpty,
           let windowBundleIdentifier = window.bundleIdentifier,
           !windowBundleIdentifier.isEmpty {
            return windowBundleIdentifier == bundleIdentifier
        }

        guard !target.applicationName.isEmpty else {
            // Neither a bundle identifier nor an application name to compare
            // against: this cannot positively identify any window.
            return false
        }

        return window.applicationName?.caseInsensitiveCompare(target.applicationName) == .orderedSame
    }

    private func normalizedTitle(_ title: String) -> String {
        TextNormalizer.collapsingWhitespace(title)
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
    }

    private func closest(
        _ windows: [WindowDescriptor],
        to lastKnownFrame: ScreenRect?
    ) -> WindowDescriptor? {
        guard let reference = lastKnownFrame, !reference.isEmpty else {
            return windows.min(by: { $0.id < $1.id })
        }

        let referenceX = reference.x + reference.width / 2
        let referenceY = reference.y + reference.height / 2

        return windows.min { lhs, rhs in
            let lhsDistance = squaredDistance(
                x: lhs.frame.x + lhs.frame.width / 2,
                y: lhs.frame.y + lhs.frame.height / 2,
                referenceX: referenceX,
                referenceY: referenceY
            )
            let rhsDistance = squaredDistance(
                x: rhs.frame.x + rhs.frame.width / 2,
                y: rhs.frame.y + rhs.frame.height / 2,
                referenceX: referenceX,
                referenceY: referenceY
            )

            if abs(lhsDistance - rhsDistance) < 0.5 {
                return lhs.id < rhs.id
            }
            return lhsDistance < rhsDistance
        }
    }

    private func squaredDistance(
        x: Double,
        y: Double,
        referenceX: Double,
        referenceY: Double
    ) -> Double {
        let deltaX = x - referenceX
        let deltaY = y - referenceY
        return deltaX * deltaX + deltaY * deltaY
    }
}
