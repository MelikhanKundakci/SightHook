import CoreGraphics
import Foundation

/// Orchestrates one watcher's capture → pixel pre-filter → OCR → rule → trigger
/// pipeline. Each watcher gets its own coordinator so its debounce, cooldown,
/// rolling history, and window attachment state are isolated.
public actor WatcherCoordinator {
    public static let maximumHistoryCount = 20

    private var watcher: Watcher
    private let capture: any CaptureProviding
    private let ocr: any OCRProviding
    private let pixelDiff: PixelDiffFilter
    private let ruleEvaluator: RuleEvaluator
    private let windowMatcher: WindowMatcher
    private let actionDispatcher: any ActionDispatching
    private let frontmostProvider: any FrontmostWindowProviding
    private let now: @Sendable () -> Date

    private var status: WatcherStatus
    private var warning: WatcherWarning?
    private var isAutoPaused = false
    private var isPolling = false

    private var resolvedWindow: WindowDescriptor?
    private var previousFrame: CGImage?
    private var lastOCRText: String?
    private var lastOCRAt: Date?
    private var lastOCRConfidence: Float = 0
    private var lastTriggeredAt: Date?
    private var consecutiveMatches = 0
    /// The text used as the "previous" sample for `textChange` rules. It only
    /// advances when a rule actually fires, so a debounced change stays visible
    /// across consecutive polls instead of being overwritten after the first.
    private var changeBaselineText: String?
    /// The last time the recognized text changed. `.inactivity` rules compare
    /// against this so they still fire while the pixel pre-filter skips OCR.
    private var lastTextChangeAt: Date?
    /// Bounding boxes from the latest OCR run. Preserved across pixel-unchanged
    /// polls so the inspector can keep drawing the last known boxes.
    private var lastOCRLines: [OCRLine] = []
    private var historyStorage: [OCRHistoryEntry] = []

    /// Bumped on every `updateWatcher`. Any `poll()` suspended across an `await`
    /// compares this to bail out instead of mutating stale state or firing stale
    /// actions.
    private var revision: UInt64 = 0

    public init(
        watcher: Watcher,
        capture: any CaptureProviding,
        ocr: any OCRProviding,
        pixelDiff: PixelDiffFilter = PixelDiffFilter(),
        ruleEvaluator: RuleEvaluator = RuleEvaluator(),
        windowMatcher: WindowMatcher = WindowMatcher(),
        actionDispatcher: any ActionDispatching = ActionDispatcher(),
        frontmostProvider: any FrontmostWindowProviding = WorkspaceFrontmostWindowProvider(),
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.watcher = watcher
        self.capture = capture
        self.ocr = ocr
        self.pixelDiff = pixelDiff
        self.ruleEvaluator = ruleEvaluator
        self.windowMatcher = windowMatcher
        self.actionDispatcher = actionDispatcher
        self.frontmostProvider = frontmostProvider
        self.now = now
        self.lastTriggeredAt = watcher.lastTriggeredAt
        self.isAutoPaused = watcher.isAutoPaused
        self.status = (watcher.isEnabled && !watcher.isAutoPaused) ? .idle : .paused
    }

    public var currentWatcher: Watcher {
        watcher
    }

    public var history: [OCRHistoryEntry] {
        historyStorage
    }

    public func snapshot() -> WatcherRuntimeSnapshot {
        WatcherRuntimeSnapshot(
            watcherID: watcher.id,
            status: status,
            warning: warning,
            isAutoPaused: isAutoPaused,
            isPolling: isPolling,
            lastText: lastOCRText,
            lastOCRAt: lastOCRAt,
            lastTriggeredAt: lastTriggeredAt,
            consecutiveMatches: consecutiveMatches,
            resolvedWindow: resolvedWindow,
            historyCount: historyStorage.count
        )
    }

    public func updateWatcher(_ updatedWatcher: Watcher) {
        let previousWatcher = watcher
        let targetChanged = updatedWatcher.target != previousWatcher.target
        let ocrOptionsChanged = updatedWatcher.ocrOptions != previousWatcher.ocrOptions
        let previousWindowID = previousWatcher.target.window?.windowID
        let newWindowID = updatedWatcher.target.window?.windowID
        let windowIDChanged = newWindowID != nil && newWindowID != previousWindowID

        revision &+= 1
        watcher = updatedWatcher
        consecutiveMatches = 0

        if targetChanged || ocrOptionsChanged || windowIDChanged {
            previousFrame = nil
        }

        if targetChanged || windowIDChanged {
            resolvedWindow = nil
            lastOCRText = nil
            lastOCRAt = nil
            lastOCRConfidence = 0
            changeBaselineText = nil
            lastTextChangeAt = nil
            lastOCRLines = []
            warning = nil
        }

        // The persisted flag is authoritative for one-shot watchers. Editing a
        // watcher that is not one-shot, or re-pointing it at a new target,
        // always clears a stale auto-pause so resume/edit can never leave the
        // coordinator stuck paused.
        if targetChanged || !updatedWatcher.cooldown.isOneShot {
            isAutoPaused = false
        } else {
            isAutoPaused = updatedWatcher.isAutoPaused
        }
        watcher.isAutoPaused = isAutoPaused

        if !watcher.isEnabled || isAutoPaused {
            status = .paused
        } else if targetChanged || status == .paused {
            status = .idle
        }
    }

    public func resumeAfterOneShot() {
        isAutoPaused = false
        watcher.isAutoPaused = false
        consecutiveMatches = 0
        status = watcher.isEnabled ? .idle : .paused
    }

    public func poll(force: Bool = false) async -> WatcherPollResult {
        let timestamp = now()

        if isPolling {
            return quiescentResult(timestamp: timestamp, status: status)
        }

        guard watcher.isEnabled else {
            status = .paused
            return quiescentResult(timestamp: timestamp, status: .paused)
        }

        guard !isAutoPaused else {
            status = .paused
            return quiescentResult(timestamp: timestamp, status: .paused)
        }

        guard !watcher.isSnoozed(at: timestamp) else {
            status = .paused
            return quiescentResult(timestamp: timestamp, status: .paused, isSnoozed: true)
        }

        isPolling = true
        defer { isPolling = false }

        let startRevision = revision
        status = .watching

        var result = WatcherPollResult(
            watcherID: watcher.id,
            timestamp: timestamp,
            status: .watching,
            isAutoPaused: isAutoPaused,
            consecutiveMatches: consecutiveMatches,
            lastTriggeredAt: lastTriggeredAt,
            resolvedWindow: resolvedWindow
        )
        var unchangedDuration: TimeInterval = 0

        let capturedFrame: CapturedFrame
        do {
            capturedFrame = try await captureCurrentTarget()
        } catch {
            let mappedWarning = warning(for: error)
            applyWarning(mappedWarning)
            result.status = .warning
            result.warning = mappedWarning
            result.consecutiveMatches = consecutiveMatches
            result.lastTriggeredAt = lastTriggeredAt
            return result
        }

        if revision != startRevision {
            return staleResult(timestamp: now())
        }

        result.didCapture = true
        result.resolvedWindow = resolvedWindow

        let croppedImage: CGImage
        switch watcher.target.mode {
        case .window:
            guard let windowTarget = watcher.target.window else {
                let mappedWarning = WatcherWarning.invalidRegion
                applyWarning(mappedWarning)
                result.status = .warning
                result.warning = mappedWarning
                result.consecutiveMatches = consecutiveMatches
                result.lastTriggeredAt = lastTriggeredAt
                return result
            }

            if windowTarget.normalizedCrop.clamped == .full {
                croppedImage = capturedFrame.image
            } else if let cropped = CoordinateMath.croppedImage(
                capturedFrame.image,
                to: windowTarget.normalizedCrop
            ) {
                croppedImage = cropped
            } else {
                let mappedWarning = WatcherWarning.invalidRegion
                applyWarning(mappedWarning)
                result.status = .warning
                result.warning = mappedWarning
                result.consecutiveMatches = consecutiveMatches
                result.lastTriggeredAt = lastTriggeredAt
                return result
            }

        case .fixedScreenRegion:
            croppedImage = capturedFrame.image
        }

        result.latestFrame = CapturedFrame(image: croppedImage, capturedAt: capturedFrame.capturedAt)

        var shouldRunOCR = force || previousFrame == nil
        if !shouldRunOCR, let previousFrame {
            let difference = pixelDiff.compare(croppedImage, with: previousFrame)
            shouldRunOCR = difference.isSignificantChange
            if !shouldRunOCR {
                result.skippedOCRDueToUnchangedPixels = true
            }
        }

        let currentText: String
        let previousText: String?
        let evaluation: RuleEvaluationOutcome
        var historyEntry: OCRHistoryEntry?
        var didTextChange = false

        if shouldRunOCR || lastOCRText == nil {
            do {
                let ocrResult = try await ocr.recognizeText(
                    in: croppedImage,
                    options: watcher.ocrOptions
                )

                if revision != startRevision {
                    return staleResult(timestamp: now())
                }

                let oldText = lastOCRText
                currentText = ocrResult.text
                previousText = oldText
                didTextChange = hasTextChanged(from: oldText, to: currentText)

                if oldText == nil || didTextChange {
                    lastTextChangeAt = timestamp
                }
                unchangedDuration = lastTextChangeAt.map {
                    max(0, timestamp.timeIntervalSince($0))
                } ?? 0

                // `textChange` rules compare against the debounce baseline, not
                // the immediately previous OCR sample, so a stable change is
                // still visible on the confirmation poll.
                evaluation = ruleEvaluator.evaluate(
                    rules: watcher.rules,
                    matchMode: watcher.matchMode,
                    currentText: currentText,
                    previousText: changeBaselineText,
                    unchangedDuration: unchangedDuration,
                    hasBaselineText: lastTextChangeAt != nil
                )

                lastOCRText = currentText
                lastOCRAt = timestamp
                lastOCRConfidence = ocrResult.averageConfidence
                lastOCRLines = ocrResult.lines
                previousFrame = croppedImage
                if changeBaselineText == nil {
                    changeBaselineText = currentText
                }
                result.didRunOCR = true
                result.didTextChange = didTextChange

                if didTextChange {
                    let entry = OCRHistoryEntry(
                        watcherID: watcher.id,
                        timestamp: timestamp,
                        text: currentText,
                        previousText: oldText,
                        diff: TextDiffer.summary(previous: oldText, current: currentText),
                        confidence: ocrResult.averageConfidence,
                        isTriggered: false,
                        matchedRuleIDs: evaluation.matchedRuleIDs,
                        match: evaluation.matchedText,
                        snippet: evaluation.snippet
                    )
                    appendHistory(entry)
                    historyEntry = entry
                }
            } catch {
                previousFrame = nil
                let reason = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                let mappedWarning = WatcherWarning.ocrFailed(reason)
                applyWarning(mappedWarning)
                result.status = .warning
                result.warning = mappedWarning
                result.consecutiveMatches = consecutiveMatches
                result.lastTriggeredAt = lastTriggeredAt
                return result
            }
        } else if let cachedText = lastOCRText {
            currentText = cachedText
            previousText = cachedText
            // The pixel pre-filter skipped OCR, but inactivity rules must still
            // see how long the text has been unchanged.
            unchangedDuration = lastTextChangeAt.map {
                max(0, timestamp.timeIntervalSince($0))
            } ?? 0
            evaluation = ruleEvaluator.evaluate(
                rules: watcher.rules,
                matchMode: watcher.matchMode,
                currentText: cachedText,
                previousText: changeBaselineText,
                unchangedDuration: unchangedDuration,
                hasBaselineText: lastTextChangeAt != nil
            )
        } else {
            currentText = ""
            previousText = nil
            unchangedDuration = 0
            evaluation = RuleEvaluationOutcome(isMatch: false, evaluations: [])
        }

        warning = nil

        result.text = currentText
        result.previousText = previousText
        result.evaluation = evaluation
        result.warning = nil
        result.didTextChange = didTextChange

        let threshold = max(1, watcher.requiredConsecutiveMatches)
        if evaluation.isMatch {
            consecutiveMatches = min(consecutiveMatches + 1, threshold)
        } else {
            consecutiveMatches = 0
        }

        var triggered = false
        var suppressedBecauseFrontmost = false
        if evaluation.isMatch, consecutiveMatches >= threshold {
            let cooldownSeconds = max(0, watcher.cooldown.seconds)
            let cooldownElapsed: Bool
            if let lastTriggeredAt, cooldownSeconds > 0 {
                cooldownElapsed = timestamp.timeIntervalSince(lastTriggeredAt) >= cooldownSeconds
            } else {
                cooldownElapsed = true
            }

            if cooldownElapsed {
                var shouldSuppress = false
                if watcher.suppressWhenFrontmost,
                   watcher.target.mode == .window,
                   let windowTarget = watcher.target.window {
                    shouldSuppress = await frontmostProvider.isTargetFrontmost(
                        windowTarget,
                        resolvedWindow: resolvedWindow
                    )
                    if revision != startRevision {
                        return staleResult(timestamp: now())
                    }
                }

                if shouldSuppress {
                    suppressedBecauseFrontmost = true
                    // The user is already looking at this change. Keep the
                    // baseline "seen" so it never fires later when they switch
                    // away, and reset debounce so nothing carries over.
                    if didTextChange {
                        changeBaselineText = currentText
                    }
                    consecutiveMatches = 0
                } else {
                    triggered = true
                    lastTriggeredAt = timestamp
                    watcher.lastTriggeredAt = timestamp
                    consecutiveMatches = 0
                    // Only advance the text-change baseline once the rule fires.
                    changeBaselineText = currentText

                    if watcher.cooldown.isOneShot {
                        isAutoPaused = true
                        watcher.isAutoPaused = true
                    }

                    historyEntry = recordTriggeredHistory(
                        existingEntry: historyEntry,
                        currentText: currentText,
                        previousText: previousText,
                        evaluation: evaluation,
                        timestamp: timestamp
                    )
                }
            }
        }

        status = triggered ? .triggered : .watching
        result.historyEntry = historyEntry
        result.suppressedBecauseFrontmost = suppressedBecauseFrontmost

        var actionOutcomes: [ActionOutcome] = []
        var event: OCREvent?

        if triggered {
            let enabledActions = watcher.actions.filter(\.isEnabled)
            let context = makeActionContext(
                currentText: currentText,
                previousText: previousText,
                matchedText: evaluation.matchedText ?? evaluation.snippet,
                capturedGroups: evaluation.capturedGroups,
                timestamp: timestamp
            )

            if !enabledActions.isEmpty {
                actionOutcomes = await actionDispatcher.dispatch(
                    actions: enabledActions,
                    context: context
                )
            }

            event = OCREvent(
                watcherID: watcher.id,
                timestamp: timestamp,
                text: currentText,
                previousText: previousText,
                isTriggered: true,
                matchedRuleIDs: evaluation.matchedRuleIDs,
                match: evaluation.matchedText ?? evaluation.snippet,
                snippet: evaluation.snippet,
                actionOutcomes: actionOutcomes
            )
        }

        result.status = status
        result.triggered = triggered
        result.isAutoPaused = isAutoPaused
        result.consecutiveMatches = consecutiveMatches
        result.lastTriggeredAt = lastTriggeredAt
        result.resolvedWindow = resolvedWindow
        result.actionOutcomes = actionOutcomes
        result.event = event
        result.unchangedDuration = unchangedDuration
        result.ocrLines = lastOCRLines
        return result
    }

    /// Dispatches every enabled action with the latest known OCR context without
    /// touching cooldown, one-shot, consecutive-match, or history state. Used by
    /// the inspector's "Test Actions" button.
    public func testActions() async -> TriggerEvent {
        let timestamp = now()
        let text = lastOCRText ?? "Sample OCR test text"
        let previousText = changeBaselineText
        let enabledActions = watcher.actions.filter(\.isEnabled)
        let matchedText = "Manual test run"

        let context = makeActionContext(
            currentText: text,
            previousText: previousText,
            matchedText: matchedText,
            capturedGroups: [],
            timestamp: timestamp
        )

        var actionOutcomes: [ActionOutcome] = []
        if !enabledActions.isEmpty {
            actionOutcomes = await actionDispatcher.dispatch(
                actions: enabledActions,
                context: context
            )
        }

        return TriggerEvent(
            watcherID: watcher.id,
            timestamp: timestamp,
            text: text,
            previousText: previousText,
            matchedText: matchedText,
            capturedGroups: [],
            isTestRun: true,
            actionOutcomes: actionOutcomes
        )
    }

    private func makeActionContext(
        currentText: String,
        previousText: String?,
        matchedText: String?,
        capturedGroups: [String],
        timestamp: Date
    ) -> ActionContext {
        let targetWindow = watcher.target.window
        let fixedRegion = watcher.target.fixedRegion

        let applicationName: String
        if let resolvedWindow = resolvedWindow,
           let name = resolvedWindow.applicationName,
           !name.isEmpty {
            applicationName = name
        } else if let targetWindow {
            applicationName = targetWindow.applicationName
        } else if let fixedRegion {
            applicationName = fixedRegion.displayName ?? "Fixed Screen Region"
        } else {
            applicationName = "Unknown Application"
        }

        let windowTitle: String
        if let resolvedWindow = resolvedWindow, !resolvedWindow.title.isEmpty {
            windowTitle = resolvedWindow.title
        } else if let targetWindow, !targetWindow.windowTitle.isEmpty {
            windowTitle = targetWindow.windowTitle
        } else if let fixedRegion {
            windowTitle = fixedRegion.displayName ?? "Fixed Screen Region"
        } else {
            windowTitle = ""
        }

        return ActionContext(
            watcherID: watcher.id,
            watcherName: watcher.name,
            applicationName: applicationName,
            windowTitle: windowTitle,
            text: currentText,
            previousText: previousText,
            matchedText: matchedText,
            capturedGroups: capturedGroups,
            timestamp: timestamp,
            targetBundleIdentifier: resolvedWindow?.bundleIdentifier
                ?? targetWindow?.bundleIdentifier,
            targetProcessIdentifier: resolvedWindow?.processIdentifier
        )
    }

    private func captureCurrentTarget() async throws -> CapturedFrame {
        switch watcher.target.mode {
        case .window:
            guard let windowTarget = watcher.target.window else {
                throw CaptureError.noMatchingWindow
            }

            if resolvedWindow == nil {
                resolvedWindow = try await resolveWindow(for: windowTarget)
            }

            guard let windowID = resolvedWindow?.id else {
                throw CaptureError.noMatchingWindow
            }

            do {
                return try await capture.captureWindow(id: windowID)
            } catch {
                let originalError = (error as? CaptureError)
                    ?? CaptureError.captureFailed(error.localizedDescription)

                if case .screenRecordingPermissionDenied = originalError {
                    resolvedWindow = nil
                    throw originalError
                }

                do {
                    let refreshedWindow = try await resolveWindow(
                        for: windowTarget,
                        preserving: originalError
                    )
                    resolvedWindow = refreshedWindow
                    return try await capture.captureWindow(id: refreshedWindow.id)
                } catch {
                    resolvedWindow = nil
                    throw error
                }
            }

        case .fixedScreenRegion:
            guard let fixedRegion = watcher.target.fixedRegion else {
                throw CaptureError.invalidRegion
            }
            return try await capture.captureDisplayRegion(
                displayID: fixedRegion.displayID,
                normalizedRect: fixedRegion.normalizedCrop
            )
        }
    }

    private func resolveWindow(
        for target: WindowTarget,
        preserving originalError: CaptureError? = nil
    ) async throws -> WindowDescriptor {
        let windows: [WindowDescriptor]
        do {
            windows = try await capture.availableWindows()
        } catch {
            throw (error as? CaptureError) ?? CaptureError.captureFailed(error.localizedDescription)
        }

        if let match = windowMatcher.match(target: target, in: windows) {
            return match
        }

        if let offscreen = windows.first(where: {
            !$0.isOnScreen && windowMatcher.identityMatches(target: target, window: $0)
        }) {
            throw CaptureError.windowUnavailable(offscreenReason(for: offscreen))
        }

        if let originalError {
            throw originalError
        }

        throw CaptureError.noMatchingWindow
    }

    private func offscreenReason(for window: WindowDescriptor) -> String {
        if window.isActive {
            return "The target window is parked in Stage Manager."
        }
        if window.isApplicationHidden {
            return "The target application is hidden (⌘H)."
        }
        if window.isMinimized {
            return "The target window is minimized or off-screen."
        }
        return "The target window is off-screen."
    }

    private func warning(for error: Error) -> WatcherWarning {
        guard let captureError = error as? CaptureError else {
            return .captureFailed(error.localizedDescription)
        }

        switch captureError {
        case .screenRecordingPermissionDenied:
            return .screenRecordingPermissionDenied
        case .windowNotFound, .noMatchingWindow:
            return .windowMissing
        case .windowUnavailable(let reason):
            return .windowUnavailable(reason)
        case .displayNotFound(let displayID):
            return .displayMissing(displayID)
        case .invalidRegion:
            return .invalidRegion
        case .captureFailed(let reason):
            return .captureFailed(reason)
        }
    }

    private func applyWarning(_ newWarning: WatcherWarning) {
        warning = newWarning
        status = .warning
        consecutiveMatches = 0
    }

    private func hasTextChanged(from previous: String?, to current: String) -> Bool {
        // A rule that asks for strict whitespace comparison means whitespace-only
        // changes are real changes too.
        let hasStrictRule = watcher.rules.contains { rule in
            guard rule.isEnabled else {
                return false
            }
            switch rule.condition {
            case .textChange(let condition):
                return condition.ignoresWhitespace == false
            case .inactivity(_, let ignoresWhitespace):
                return ignoresWhitespace == false
            case .contains, .notContains, .regex, .numeric:
                return false
            }
        }
        let ignoringWhitespace = !hasStrictRule

        let normalizedCurrent = TextNormalizer.normalized(
            current,
            ignoringWhitespace: ignoringWhitespace
        )
        guard let previous else {
            return !normalizedCurrent.isEmpty
        }

        return TextNormalizer.normalized(
            previous,
            ignoringWhitespace: ignoringWhitespace
        ) != normalizedCurrent
    }

    private func appendHistory(_ entry: OCRHistoryEntry) {
        historyStorage.append(entry)
        if historyStorage.count > Self.maximumHistoryCount {
            historyStorage.removeFirst(historyStorage.count - Self.maximumHistoryCount)
        }
    }

    /// Marks the entry produced by this poll as triggered, or — when the poll
    /// fired without a text change (debounce confirmation or cooldown expiry) —
    /// appends a fresh triggered entry with the current timestamp instead of
    /// mutating an unrelated older history row in place.
    private func recordTriggeredHistory(
        existingEntry: OCRHistoryEntry?,
        currentText: String,
        previousText: String?,
        evaluation: RuleEvaluationOutcome,
        timestamp: Date
    ) -> OCRHistoryEntry {
        if var updated = existingEntry {
            updated.isTriggered = true
            updated.matchedRuleIDs = evaluation.matchedRuleIDs
            updated.match = evaluation.matchedText
            updated.snippet = evaluation.snippet

            if let index = historyStorage.firstIndex(where: { $0.id == updated.id }) {
                historyStorage[index] = updated
            } else {
                appendHistory(updated)
            }
            return updated
        }

        let entry = OCRHistoryEntry(
            watcherID: watcher.id,
            timestamp: timestamp,
            text: currentText,
            previousText: previousText,
            diff: TextDiffSummary(),
            confidence: lastOCRConfidence,
            isTriggered: true,
            matchedRuleIDs: evaluation.matchedRuleIDs,
            match: evaluation.matchedText,
            snippet: evaluation.snippet
        )
        appendHistory(entry)
        return entry
    }

    private func staleResult(timestamp: Date) -> WatcherPollResult {
        quiescentResult(timestamp: timestamp, status: status)
    }

    private func quiescentResult(
        timestamp: Date,
        status: WatcherStatus,
        isSnoozed: Bool = false
    ) -> WatcherPollResult {
        let unchangedDuration = lastTextChangeAt.map {
            max(0, timestamp.timeIntervalSince($0))
        } ?? 0

        return WatcherPollResult(
            watcherID: watcher.id,
            timestamp: timestamp,
            status: status,
            warning: warning,
            isAutoPaused: isAutoPaused,
            didCapture: false,
            didRunOCR: false,
            skippedOCRDueToUnchangedPixels: false,
            didTextChange: false,
            text: lastOCRText,
            previousText: nil,
            evaluation: nil,
            triggered: false,
            consecutiveMatches: consecutiveMatches,
            lastTriggeredAt: lastTriggeredAt,
            resolvedWindow: resolvedWindow,
            latestFrame: nil,
            historyEntry: nil,
            unchangedDuration: unchangedDuration,
            isSnoozed: isSnoozed,
            ocrLines: lastOCRLines
        )
    }
}
