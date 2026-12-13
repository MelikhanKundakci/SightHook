import AppKit
import Combine
import Foundation
import SightHookCore
import SwiftUI
import UniformTypeIdentifiers

struct WatcherDisplayState {
    var status: WatcherStatus = .idle
    var warning: WatcherWarning?
    var lastText = ""
    var previousText: String?
    var thumbnail: CGImage?
    var appIcon: NSImage?
    var lastOCRAt: Date?
    var lastTriggeredAt: Date?
    var isAutoPaused = false
    var isForceChecking = false
    var isTestingActions = false
    var testActionsMessage: String?
    var evaluation: RuleEvaluationOutcome?
    var history: [OCRHistoryEntry] = []
    var events: [TriggerLogEntry] = []
    var resolvedWindow: WindowDescriptor?
    /// Per-line OCR boxes from the latest capture, used by the preview overlay.
    var ocrLines: [OCRLine] = []
    /// Seconds since the recognized text last changed. Drives the live
    /// `.inactivity` rule preview.
    var unchangedDuration: TimeInterval = 0
}

/// A unified event-log entry so a manual "Test Actions" dry-run and a real
/// trigger can share the same list while keeping the test-run flag visible.
struct TriggerLogEntry: Identifiable, Hashable {
    var id: UUID
    var timestamp: Date
    var text: String
    var previousText: String?
    var match: String?
    var snippet: String?
    var actionOutcomes: [ActionOutcome]
    var isTestRun: Bool

    init(event: OCREvent) {
        self.id = event.id
        self.timestamp = event.timestamp
        self.text = event.text
        self.previousText = event.previousText
        self.match = event.match
        self.snippet = event.snippet
        self.actionOutcomes = event.actionOutcomes
        self.isTestRun = false
    }

    init(event: TriggerEvent) {
        self.id = event.id
        self.timestamp = event.timestamp
        self.text = event.text
        self.previousText = event.previousText
        self.match = event.matchedText
        self.snippet = nil
        self.actionOutcomes = event.actionOutcomes
        self.isTestRun = event.isTestRun
    }
}

@MainActor
final class AppState: ObservableObject {
    @Published var watchers: [Watcher] = []
    @Published var displayStates: [UUID: WatcherDisplayState] = [:]
    @Published var selectedWatcherID: UUID?
    @Published private(set) var menuBarStatus: WatcherStatus = .idle
    @Published private(set) var isGloballyPaused = false
    @Published private(set) var hasScreenRecordingPermission: Bool
    @Published private(set) var notificationPermissionStatus: NotificationPermissionStatus = .notDetermined
    @Published var loadErrorMessage: String?
    @Published var saveErrorMessage: String?

    var onRequestNewWatcher: (() -> Void)?
    var onReselectRegion: ((UUID) -> Void)?
    var onOpenInspector: ((UUID?) -> Void)?
    var onOpenSettings: (() -> Void)?
    var onQuit: (() -> Void)?

    let preferences: AppPreferences

    private let store: WatcherStore
    private let captureEngine: ScreenCaptureEngine
    private let ocrEngine: VisionOCREngine
    private let actionDispatcher: ActionDispatcher
    private let iconProvider = AppIconProvider()

    private var coordinators: [UUID: WatcherCoordinator] = [:]
    private var pollTasks: [UUID: Task<Void, Never>] = [:]
    private var snoozeTasks: [UUID: Task<Void, Never>] = [:]
    private var testActionsCleanupTasks: [UUID: Task<Void, Never>] = [:]
    private var saveTask: Task<Void, Never>?

    private var pendingCoordinatorUpdates: [UUID: Watcher] = [:]
    private var coordinatorUpdateTasks: [UUID: Task<Void, Never>] = [:]
    private var coordinatorUpdateTokens: [UUID: UUID] = [:]

    private var triggeredHoldUntil: Date?
    private var triggeredHoldTask: Task<Void, Never>?

    private var hasStarted = false
    private var isShuttingDown = false
    private var didLoadSuccessfully = false
    private var hasUserMutations = false

    init(
        preferences: AppPreferences,
        store: WatcherStore = WatcherStore(),
        captureEngine: ScreenCaptureEngine = ScreenCaptureEngine(),
        ocrEngine: VisionOCREngine = VisionOCREngine(),
        actionDispatcher: ActionDispatcher = ActionDispatcher()
    ) {
        self.preferences = preferences
        self.store = store
        self.captureEngine = captureEngine
        self.ocrEngine = ocrEngine
        self.actionDispatcher = actionDispatcher
        self.hasScreenRecordingPermission = PermissionManager.hasScreenRecordingPermission
    }

    func start() {
        guard !hasStarted else {
            return
        }
        hasStarted = true
        hasScreenRecordingPermission = PermissionManager.hasScreenRecordingPermission
        refreshNotificationPermission()
        loadWatchers()
        if selectedWatcherID == nil {
            selectedWatcherID = watchers.first?.id
        }
        restoreSnoozeState()
        startPollingForAllEnabled()
        recomputeMenuBarStatus()
    }

    func shutdown() {
        guard !isShuttingDown else {
            return
        }
        isShuttingDown = true
        saveTask?.cancel()
        saveTask = nil
        triggeredHoldTask?.cancel()
        triggeredHoldTask = nil
        for task in snoozeTasks.values {
            task.cancel()
        }
        snoozeTasks.removeAll()
        for task in testActionsCleanupTasks.values {
            task.cancel()
        }
        testActionsCleanupTasks.removeAll()
        stopAllPolling()
        persist(watchers)
    }

    func watcher(id: UUID) -> Watcher? {
        watchers.first(where: { $0.id == id })
    }

    func displayState(for watcherID: UUID) -> WatcherDisplayState {
        displayStates[watcherID] ?? WatcherDisplayState()
    }

    func effectiveStatus(for watcher: Watcher) -> WatcherStatus {
        if !watcher.isEnabled || watcher.isAutoPaused || isGloballyPaused || watcher.isSnoozed() {
            return .paused
        }
        if !hasScreenRecordingPermission {
            return .warning
        }

        let display = displayState(for: watcher.id)
        if display.warning != nil {
            return .warning
        }
        if display.status == .warning {
            return .warning
        }
        if display.status == .idle, pollTasks[watcher.id] != nil {
            return .watching
        }
        return display.status
    }

    func canForceCheck(_ watcher: Watcher) -> Bool {
        let display = displayState(for: watcher.id)
        return watcher.isEnabled
            && !watcher.isAutoPaused
            && !watcher.isSnoozed()
            && !isGloballyPaused
            && !display.isAutoPaused
            && !display.isForceChecking
    }

    func binding(for watcherID: UUID) -> Binding<Watcher>? {
        guard let initial = watcher(id: watcherID) else {
            return nil
        }

        return Binding(
            get: { [weak self] in
                self?.watcher(id: watcherID) ?? initial
            },
            set: { [weak self] updated in
                self?.applyEditedWatcher(updated)
            }
        )
    }

    func applyEditedWatcher(_ updatedWatcher: Watcher) {
        guard let index = watchers.firstIndex(where: { $0.id == updatedWatcher.id }) else {
            return
        }

        let previous = watchers[index]
        guard previous != updatedWatcher else {
            return
        }

        var normalized = updatedWatcher
        normalized.createdAt = previous.createdAt
        normalized.updatedAt = Date()

        let targetChanged = previous.target != normalized.target
        let intervalChanged = previous.pollingInterval != normalized.pollingInterval
        let enabledChanged = previous.isEnabled != normalized.isEnabled

        // A target change, or a watcher that is no longer one-shot, always
        // clears a stale auto-pause so resume/edit can never leave the watcher
        // stuck paused.
        if targetChanged || !normalized.cooldown.isOneShot {
            normalized.isAutoPaused = false
        }

        watchers[index] = normalized
        hasUserMutations = true

        if targetChanged {
            resetDisplaySampling(for: normalized.id)
        }

        if enabledChanged || intervalChanged || targetChanged {
            stopPolling(for: normalized.id)
            if normalized.isEnabled {
                let shouldResume = !targetChanged
                    && (previous.isAutoPaused || displayState(for: normalized.id).isAutoPaused)
                if shouldResume {
                    normalized.isAutoPaused = false
                    if let refreshedIndex = watchers.firstIndex(where: { $0.id == normalized.id }) {
                        watchers[refreshedIndex].isAutoPaused = false
                    }
                    mutateDisplay(normalized.id) { display in
                        display.isAutoPaused = false
                    }
                    let resumeSnapshot = normalized
                    startPolling(for: resumeSnapshot) { coordinator in
                        await coordinator.resumeAfterOneShot()
                        await coordinator.updateWatcher(resumeSnapshot)
                    }
                } else {
                    startPolling(for: normalized)
                }
            } else {
                mutateDisplay(normalized.id) { display in
                    display.status = .paused
                }
            }
        } else if coordinators[normalized.id] != nil {
            enqueueCoordinatorUpdate(normalized)
        } else if normalized.isEnabled, !normalized.isAutoPaused {
            startPolling(for: normalized)
        }

        refreshAppIcon(for: normalized)
        scheduleSave()
        recomputeMenuBarStatus()
    }

    func toggleWatcherActive(_ watcherID: UUID) {
        guard var watcher = watcher(id: watcherID) else {
            return
        }

        let display = displayState(for: watcherID)
        let isPaused = !watcher.isEnabled
            || watcher.isAutoPaused
            || display.isAutoPaused
            || watcher.isSnoozed()

        if !isPaused {
            watcher.isEnabled = false
            applyEditedWatcher(watcher)
            return
        }

        // Stop any in-flight poll first so resume cannot race with the old loop.
        stopPolling(for: watcherID)
        cancelSnooze(for: watcherID)

        watcher.isEnabled = true
        watcher.isAutoPaused = false
        watcher.snoozedUntil = nil
        watcher.updatedAt = Date()
        if let index = watchers.firstIndex(where: { $0.id == watcherID }) {
            watchers[index] = watcher
        }
        hasUserMutations = true

        mutateDisplay(watcherID) { display in
            display.isAutoPaused = false
            if display.status == .paused || display.status == .idle {
                display.status = .watching
            }
        }
        scheduleSave()
        recomputeMenuBarStatus()

        guard !isGloballyPaused else {
            return
        }

        let resumeSnapshot = watcher
        startPolling(for: resumeSnapshot) { coordinator in
            await coordinator.resumeAfterOneShot()
            await coordinator.updateWatcher(resumeSnapshot)
        }
    }

    func forceCheck(_ watcherID: UUID) {
        guard let watcher = watcher(id: watcherID),
              watcher.isEnabled,
              !watcher.isAutoPaused,
              !isGloballyPaused,
              let coordinator = coordinators[watcherID],
              !displayState(for: watcherID).isForceChecking else {
            return
        }

        mutateDisplay(watcherID) { display in
            display.isForceChecking = true
        }

        Task { [weak self] in
            // A background poll may already be in flight; the coordinator then
            // returns a quiescent result instead of running OCR. Retry briefly
            // rather than silently dropping the forced check.
            var result = await coordinator.poll(force: true)
            var attempts = 0
            while attempts < 10, Self.isDeferredForceCheck(result) {
                attempts += 1
                do {
                    try await Task.sleep(nanoseconds: 150_000_000)
                } catch {
                    break
                }
                if Task.isCancelled {
                    break
                }
                result = await coordinator.poll(force: true)
            }

            let history = await coordinator.history
            let snapshot = await coordinator.snapshot()

            guard let self else {
                return
            }

            self.applyPollResult(result, history: history, snapshot: snapshot)
            self.mutateDisplay(watcherID) { display in
                display.isForceChecking = false
            }
        }
    }

    /// Fires every enabled action once with the latest OCR context without
    /// touching cooldown, one-shot, consecutive-match, or history state.
    func testActions(for watcherID: UUID) {
        guard let watcher = watcher(id: watcherID),
              !displayState(for: watcherID).isTestingActions else {
            return
        }

        testActionsCleanupTasks[watcherID]?.cancel()
        testActionsCleanupTasks[watcherID] = nil

        mutateDisplay(watcherID) { display in
            display.isTestingActions = true
            display.testActionsMessage = nil
        }

        let coordinator = coordinator(for: watcher)

        Task { [weak self] in
            let event = await coordinator.testActions()

            guard let self else {
                return
            }

            let entry = TriggerLogEntry(event: event)
            let failureCount = event.actionOutcomes.filter { !$0.succeeded }.count
            let message: String
            if event.actionOutcomes.isEmpty {
                message = "Test run · no enabled actions"
            } else if failureCount == 0 {
                message = event.actionOutcomes.count == 1
                    ? "Test run · 1 action sent"
                    : "Test run · \(event.actionOutcomes.count) actions sent"
            } else {
                message = failureCount == 1
                    ? "Test run · 1 action failed"
                    : "Test run · \(failureCount) actions failed"
            }

            self.mutateDisplay(watcherID) { display in
                display.events.insert(entry, at: 0)
                if display.events.count > 50 {
                    display.events.removeLast(display.events.count - 50)
                }
                display.isTestingActions = false
                display.testActionsMessage = message
            }
            self.scheduleTestActionsMessageClear(for: watcherID, message: message)
            self.refreshNotificationPermission()
        }
    }

    /// Copies a watcher with a fresh identity and a unique name, then starts
    /// polling the copy when it is enabled.
    @discardableResult
    func duplicateWatcher(id watcherID: UUID) -> UUID? {
        guard let original = watcher(id: watcherID) else {
            return nil
        }

        let copy = original.duplicated(existingNames: Set(watchers.map(\.name)))
        watchers.append(copy)
        displayStates[copy.id] = makeInitialDisplayState(for: copy)
        selectedWatcherID = copy.id
        hasUserMutations = true

        if copy.isEnabled && !copy.isAutoPaused && !copy.isSnoozed() {
            startPolling(for: copy)
        }

        scheduleSave()
        recomputeMenuBarStatus()
        return copy.id
    }

    func exportWatchers(_ watchers: [Watcher]) {
        guard !watchers.isEmpty else {
            return
        }

        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.canCreateDirectories = true
        panel.isExtensionHidden = false
        panel.nameFieldStringValue = exportFileName(for: watchers)
        AppActivation.activate()

        guard panel.runModal() == .OK, let url = panel.url else {
            return
        }

        do {
            let data = try store.exportData(for: watchers)
            try data.write(to: url, options: .atomic)
            saveErrorMessage = nil
        } catch {
            saveErrorMessage = "Export failed: \(error.localizedDescription)"
        }
    }

    func importWatchers() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        AppActivation.activate()

        guard panel.runModal() == .OK, let url = panel.url else {
            return
        }

        do {
            let data = try Data(contentsOf: url)
            let imported = try store.importData(data)
            mergeImportedWatchers(imported)
            saveErrorMessage = nil
        } catch {
            saveErrorMessage = "Import failed: \(error.localizedDescription)"
        }
    }

    /// Updates the watcher's crop rectangle, persists it, and immediately
    /// re-captures so the preview reflects the new region.
    func updateCrop(_ watcherID: UUID, to crop: NormalizedRect) {
        guard var watcher = watcher(id: watcherID) else {
            return
        }

        let clamped = crop.clamped
        guard !clamped.isEmpty else {
            return
        }

        switch watcher.target.mode {
        case .window:
            guard watcher.target.window != nil else { return }
            watcher.target.window?.normalizedCrop = clamped
        case .fixedScreenRegion:
            guard watcher.target.fixedRegion != nil else { return }
            watcher.target.fixedRegion?.normalizedCrop = clamped
        }

        applyEditedWatcher(watcher)
        forceCheck(watcherID)
    }

    func snoozeWatcher(id watcherID: UUID, minutes: Int) {
        guard var watcher = watcher(id: watcherID) else {
            return
        }

        let clampedMinutes = max(1, minutes)
        watcher.snoozedUntil = Date().addingTimeInterval(Double(clampedMinutes) * 60)
        watcher.updatedAt = Date()
        if let index = watchers.firstIndex(where: { $0.id == watcherID }) {
            watchers[index] = watcher
        }
        hasUserMutations = true

        stopPolling(for: watcherID)
        scheduleSnoozeExpiry(for: watcher)
        mutateDisplay(watcherID) { display in
            display.status = .paused
        }
        scheduleSave()
        recomputeMenuBarStatus()
    }

    func clearSnooze(id watcherID: UUID) {
        guard var watcher = watcher(id: watcherID) else {
            return
        }

        cancelSnooze(for: watcherID)
        guard watcher.snoozedUntil != nil else {
            return
        }

        watcher.snoozedUntil = nil
        watcher.updatedAt = Date()
        if let index = watchers.firstIndex(where: { $0.id == watcherID }) {
            watchers[index] = watcher
        }
        hasUserMutations = true
        scheduleSave()

        if watcher.isEnabled && !watcher.isAutoPaused && !isGloballyPaused {
            startPolling(for: watcher)
        }
        recomputeMenuBarStatus()
    }

    func pauseWatcher(id watcherID: UUID) {
        guard let watcher = watcher(id: watcherID), watcher.isEnabled else {
            return
        }
        var updated = watcher
        updated.isEnabled = false
        applyEditedWatcher(updated)
    }

    func resumeWatcher(id watcherID: UUID) {
        guard let watcher = watcher(id: watcherID) else {
            return
        }
        if watcher.isSnoozed() {
            clearSnooze(id: watcherID)
        }
        if !watcher.isEnabled || watcher.isAutoPaused {
            toggleWatcherActive(watcherID)
        }
    }

    /// Resolves a deep-link watcher query by exact UUID, exact case-insensitive
    /// name, or a unique case-insensitive substring match.
    func watcherID(matching query: String) -> UUID? {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return nil
        }

        if let uuid = UUID(uuidString: trimmed) {
            return watcher(id: uuid)?.id
        }

        let lowered = trimmed.lowercased()
        if let exact = watchers.first(where: { $0.name.lowercased() == lowered }) {
            return exact.id
        }

        let substringMatches = watchers.filter { $0.name.lowercased().contains(lowered) }
        return substringMatches.count == 1 ? substringMatches[0].id : nil
    }

    func toggleGlobalPause() {
        isGloballyPaused.toggle()

        if isGloballyPaused {
            triggeredHoldUntil = nil
            triggeredHoldTask?.cancel()
            triggeredHoldTask = nil
            stopAllPolling()
            for watcherID in watchers.map(\.id) {
                mutateDisplay(watcherID) { display in
                    display.status = .paused
                }
            }
        } else {
            startPollingForAllEnabled()
        }

        recomputeMenuBarStatus()
    }

    func deleteWatcher(_ watcherID: UUID) {
        stopPolling(for: watcherID)
        coordinators[watcherID] = nil
        watchers.removeAll(where: { $0.id == watcherID })
        displayStates[watcherID] = nil
        hasUserMutations = true

        if selectedWatcherID == watcherID {
            selectedWatcherID = watchers.first?.id
        }

        scheduleSave()
        recomputeMenuBarStatus()
    }

    func createWatcher(from selection: RegionSelectionResult) -> UUID {
        let timestamp = Date()
        let defaultRule = TriggerRule(
            condition: .textChange(.init(
                ignoresWhitespace: true,
                minimumChangeRatio: 0.0
            ))
        )
        let defaultAction = ActionConfig(configuration: .notification(.init()))

        let watcher = Watcher(
            name: uniqueName(selection.suggestedName),
            target: selection.target,
            pollingInterval: preferences.defaultPollingInterval,
            ocrOptions: OCRRequestOptions(accuracy: preferences.defaultOCRAccuracy),
            rules: [defaultRule],
            cooldown: CooldownPolicy(seconds: 30),
            actions: [defaultAction],
            createdAt: timestamp,
            updatedAt: timestamp
        )

        watchers.append(watcher)
        displayStates[watcher.id] = makeInitialDisplayState(for: watcher)
        selectedWatcherID = watcher.id
        hasUserMutations = true
        startPolling(for: watcher)
        scheduleSave()
        recomputeMenuBarStatus()
        return watcher.id
    }

    func applyReselectedTarget(_ selection: RegionSelectionResult, for watcherID: UUID) {
        guard var watcher = watcher(id: watcherID) else {
            return
        }
        watcher.target = selection.target
        applyEditedWatcher(watcher)
    }

    func refreshScreenRecordingPermission() {
        applyScreenRecordingPermission(PermissionManager.hasScreenRecordingPermission)
    }

    /// Rechecks permission with a live ScreenCaptureKit probe so macOS 14/15
    /// cannot keep returning a cached `false` from `CGPreflightScreenCaptureAccess`.
    func recheckScreenRecordingPermission() {
        Task { [weak self] in
            let granted = await PermissionManager.checkScreenRecordingPermissionLive()
            self?.applyScreenRecordingPermission(granted)
        }
    }

    func openScreenRecordingSettings() {
        // Open the pane cleanly instead of firing a request prompt and a Settings
        // half-deep-link at the same time, which collide on macOS 14/15.
        PermissionManager.openScreenRecordingSettings()
    }

    func refreshNotificationPermission() {
        Task { [weak self] in
            let status = await PermissionManager.notificationPermissionStatus()
            guard let self else {
                return
            }
            if self.notificationPermissionStatus != status {
                self.notificationPermissionStatus = status
            }
        }
    }

    func requestNotificationPermission() {
        Task { [weak self] in
            let status = await PermissionManager.requestNotificationPermission()
            self?.notificationPermissionStatus = status
        }
    }

    func openNotificationSettings() {
        PermissionManager.openNotificationSettings()
    }

    func requestNewWatcher() {
        onRequestNewWatcher?()
    }

    func reselectRegion(for watcherID: UUID) {
        onReselectRegion?(watcherID)
    }

    func openInspector(selecting watcherID: UUID? = nil) {
        onOpenInspector?(watcherID)
    }

    func openSettings() {
        onOpenSettings?()
    }

    func quit() {
        onQuit?()
    }

    func clearLoadError() {
        loadErrorMessage = nil
    }

    func clearSaveError() {
        saveErrorMessage = nil
    }

    func clearEvents(for watcherID: UUID) {
        mutateDisplay(watcherID) { display in
            display.events = []
        }
    }

    func clearTriggeredHold() {
        guard triggeredHoldUntil != nil || triggeredHoldTask != nil else {
            return
        }
        triggeredHoldUntil = nil
        triggeredHoldTask?.cancel()
        triggeredHoldTask = nil
        recomputeMenuBarStatus()
    }

    private func restoreSnoozeState() {
        let now = Date()
        var clearedExpiredSnooze = false

        for watcher in watchers {
            guard let until = watcher.snoozedUntil else {
                continue
            }

            if until > now {
                scheduleSnoozeExpiry(for: watcher)
                mutateDisplay(watcher.id) { display in
                    display.status = .paused
                }
            } else if let index = watchers.firstIndex(where: { $0.id == watcher.id }) {
                watchers[index].snoozedUntil = nil
                clearedExpiredSnooze = true
            }
        }

        if clearedExpiredSnooze {
            scheduleSave()
        }
    }

    private func scheduleSnoozeExpiry(for watcher: Watcher) {
        snoozeTasks[watcher.id]?.cancel()
        snoozeTasks[watcher.id] = nil

        guard let until = watcher.snoozedUntil else {
            return
        }

        let interval = until.timeIntervalSinceNow
        let watcherID = watcher.id
        let cappedInterval = min(max(interval, 0), 86_400)
        let nanoseconds = UInt64(cappedInterval * 1_000_000_000)

        snoozeTasks[watcherID] = Task { [weak self] in
            if nanoseconds > 0 {
                do {
                    try await Task.sleep(nanoseconds: nanoseconds)
                } catch {
                    return
                }
            }

            guard let self, !Task.isCancelled else {
                return
            }
            self.expireSnooze(for: watcherID)
        }
    }

    private func cancelSnooze(for watcherID: UUID) {
        snoozeTasks[watcherID]?.cancel()
        snoozeTasks[watcherID] = nil
    }

    private func expireSnooze(for watcherID: UUID) {
        guard var watcher = watcher(id: watcherID),
              let until = watcher.snoozedUntil else {
            snoozeTasks[watcherID] = nil
            return
        }

        if until > Date() {
            scheduleSnoozeExpiry(for: watcher)
            return
        }

        snoozeTasks[watcherID] = nil
        watcher.snoozedUntil = nil
        watcher.updatedAt = Date()
        if let index = watchers.firstIndex(where: { $0.id == watcherID }) {
            watchers[index] = watcher
        }
        hasUserMutations = true
        scheduleSave()

        if watcher.isEnabled && !watcher.isAutoPaused && !isGloballyPaused {
            startPolling(for: watcher)
        }
        recomputeMenuBarStatus()
    }

    private func scheduleTestActionsMessageClear(for watcherID: UUID, message: String) {
        testActionsCleanupTasks[watcherID]?.cancel()
        testActionsCleanupTasks[watcherID] = Task { [weak self] in
            do {
                try await Task.sleep(nanoseconds: 3_000_000_000)
            } catch {
                return
            }

            guard let self, !Task.isCancelled else {
                return
            }
            self.mutateDisplay(watcherID) { display in
                if display.testActionsMessage == message {
                    display.testActionsMessage = nil
                }
            }
            self.testActionsCleanupTasks[watcherID] = nil
        }
    }

    private func mergeImportedWatchers(_ imported: [Watcher]) {
        guard !imported.isEmpty else {
            return
        }

        var existingIDs = Set(watchers.map(\.id))
        var existingNames = Set(watchers.map(\.name))
        var added: [Watcher] = []
        let now = Date()

        for var watcher in imported {
            if existingIDs.contains(watcher.id) {
                watcher.id = UUID()
            }
            watcher.name = uniqueName(watcher.name, existingNames: existingNames)
            watcher.isAutoPaused = false
            watcher.snoozedUntil = nil
            watcher.createdAt = now
            watcher.updatedAt = now

            existingIDs.insert(watcher.id)
            existingNames.insert(watcher.name)
            added.append(watcher)
        }

        for watcher in added {
            watchers.append(watcher)
            displayStates[watcher.id] = makeInitialDisplayState(for: watcher)
        }

        hasUserMutations = true
        selectedWatcherID = added.first?.id

        for watcher in added where watcher.isEnabled && !watcher.isAutoPaused {
            startPolling(for: watcher)
        }

        scheduleSave()
        recomputeMenuBarStatus()
    }

    private func exportFileName(for watchers: [Watcher]) -> String {
        if watchers.count == 1, let name = watchers.first?.name {
            let sanitized = name
                .replacingOccurrences(of: "/", with: "-")
                .replacingOccurrences(of: ":", with: "-")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !sanitized.isEmpty {
                return "\(sanitized).json"
            }
        }
        return "SightHook Watchers.json"
    }

    private func loadWatchers() {
        do {
            watchers = try store.load()
            didLoadSuccessfully = true
            loadErrorMessage = nil
        } catch {
            watchers = []
            didLoadSuccessfully = false
            loadErrorMessage = error.localizedDescription
        }

        displayStates = [:]
        for watcher in watchers {
            displayStates[watcher.id] = makeInitialDisplayState(for: watcher)
        }
    }

    private func makeInitialDisplayState(for watcher: Watcher) -> WatcherDisplayState {
        var display = WatcherDisplayState()
        display.appIcon = iconProvider.icon(
            forBundleIdentifier: watcher.target.window?.bundleIdentifier
        )

        if !watcher.isEnabled || watcher.isAutoPaused || watcher.isSnoozed() {
            display.status = .paused
        } else if !hasScreenRecordingPermission {
            display.status = .warning
            display.warning = .screenRecordingPermissionDenied
        } else {
            display.status = .idle
        }

        return display
    }

    private func coordinator(for watcher: Watcher) -> WatcherCoordinator {
        if let existing = coordinators[watcher.id] {
            return existing
        }

        let coordinator = WatcherCoordinator(
            watcher: watcher,
            capture: captureEngine,
            ocr: ocrEngine,
            actionDispatcher: actionDispatcher
        )
        coordinators[watcher.id] = coordinator
        return coordinator
    }

    private func startPollingForAllEnabled() {
        for watcher in watchers where watcher.isEnabled && !watcher.isAutoPaused && !watcher.isSnoozed() {
            startPolling(for: watcher)
        }
    }

    private func restartPollingForAllEnabled() {
        for watcher in watchers where watcher.isEnabled && !watcher.isAutoPaused && !watcher.isSnoozed() {
            stopPolling(for: watcher.id)
            startPolling(for: watcher)
        }
    }

    private func startPolling(for watcher: Watcher) {
        startPolling(for: watcher, prepare: nil)
    }

    private func startPolling(
        for watcher: Watcher,
        prepare: (@Sendable (WatcherCoordinator) async -> Void)?
    ) {
        guard watcher.isEnabled,
              !watcher.isAutoPaused,
              !watcher.isSnoozed(),
              !isGloballyPaused,
              !isShuttingDown else {
            return
        }
        guard pollTasks[watcher.id] == nil else {
            return
        }

        let coordinator = coordinator(for: watcher)
        let intervalSeconds = max(1, watcher.pollingInterval.seconds)

        var display = displayStates[watcher.id] ?? makeInitialDisplayState(for: watcher)
        if display.status == .idle {
            display.status = hasScreenRecordingPermission ? .watching : .warning
        }
        if !hasScreenRecordingPermission {
            display.status = .warning
            display.warning = .screenRecordingPermissionDenied
        }
        display.isAutoPaused = false
        displayStates[watcher.id] = display

        let task = Task { [weak self] in
            if let prepare {
                await prepare(coordinator)
            } else {
                await coordinator.updateWatcher(watcher)
            }

            guard let self else {
                return
            }
            await self.runPollLoop(
                coordinator: coordinator,
                intervalSeconds: intervalSeconds
            )
        }

        pollTasks[watcher.id] = task
        recomputeMenuBarStatus()
    }

    private func runPollLoop(
        coordinator: WatcherCoordinator,
        intervalSeconds: Double
    ) async {
        while !Task.isCancelled {
            guard !isShuttingDown else {
                return
            }

            let result = await coordinator.poll()
            let history = await coordinator.history
            let snapshot = await coordinator.snapshot()

            if Task.isCancelled {
                return
            }

            applyPollResult(result, history: history, snapshot: snapshot)

            do {
                try await Task.sleep(
                    nanoseconds: UInt64(intervalSeconds * 1_000_000_000)
                )
            } catch {
                return
            }
        }
    }

    private func enqueueCoordinatorUpdate(_ watcher: Watcher) {
        guard coordinators[watcher.id] != nil else {
            return
        }

        pendingCoordinatorUpdates[watcher.id] = watcher
        guard coordinatorUpdateTasks[watcher.id] == nil else {
            return
        }

        let token = UUID()
        coordinatorUpdateTokens[watcher.id] = token
        coordinatorUpdateTasks[watcher.id] = Task { [weak self] in
            while true {
                guard let self else {
                    return
                }
                guard let next = self.pendingCoordinatorUpdates.removeValue(forKey: watcher.id),
                      let coordinator = self.coordinators[watcher.id] else {
                    break
                }
                await coordinator.updateWatcher(next)
            }

            guard let self, self.coordinatorUpdateTokens[watcher.id] == token else {
                return
            }
            self.coordinatorUpdateTokens[watcher.id] = nil
            self.coordinatorUpdateTasks[watcher.id] = nil
        }
    }

    private func stopPolling(for watcherID: UUID) {
        pollTasks[watcherID]?.cancel()
        pollTasks[watcherID] = nil

        pendingCoordinatorUpdates[watcherID] = nil
        coordinatorUpdateTasks[watcherID]?.cancel()
        coordinatorUpdateTasks[watcherID] = nil
        coordinatorUpdateTokens[watcherID] = nil
    }

    private func stopAllPolling() {
        for task in pollTasks.values {
            task.cancel()
        }
        pollTasks.removeAll()

        for task in coordinatorUpdateTasks.values {
            task.cancel()
        }
        coordinatorUpdateTasks.removeAll()
        coordinatorUpdateTokens.removeAll()
        pendingCoordinatorUpdates.removeAll()
    }

    private func applyPollResult(
        _ result: WatcherPollResult,
        history: [OCRHistoryEntry],
        snapshot: WatcherRuntimeSnapshot
    ) {
        guard let watcher = watcher(id: result.watcherID) else {
            return
        }

        var display = displayStates[result.watcherID]
            ?? makeInitialDisplayState(for: watcher)

        let currentText = result.text ?? snapshot.lastText ?? display.lastText
        let resolvedWarning = result.warning ?? snapshot.warning

        display.status = result.status
        display.warning = resolvedWarning
        display.lastText = currentText
        display.lastOCRAt = snapshot.lastOCRAt
        display.lastTriggeredAt = snapshot.lastTriggeredAt
        display.isAutoPaused = snapshot.isAutoPaused || watcher.isAutoPaused
        display.resolvedWindow = snapshot.resolvedWindow
        display.history = history
        display.ocrLines = result.ocrLines
        display.unchangedDuration = result.unchangedDuration

        // Never overwrite the previous distinct sample with the current one or
        // nil: the live rule tester needs a stable previous sample to evaluate
        // `Text Changed` rules on pixel-unchanged polls.
        if let previous = previousDistinctText(
            current: currentText,
            candidate: result.previousText,
            history: history
        ) {
            display.previousText = previous
        }

        if let evaluation = result.evaluation {
            display.evaluation = evaluation
        }
        if let image = result.latestFrame?.image {
            display.thumbnail = image
        }
        if let event = result.event {
            display.events.insert(TriggerLogEntry(event: event), at: 0)
            if display.events.count > 50 {
                display.events.removeLast(display.events.count - 50)
            }
        }

        display.appIcon = iconProvider.icon(for: snapshot.resolvedWindow)
            ?? iconProvider.icon(
                forBundleIdentifier: watcher.target.window?.bundleIdentifier
            )
            ?? display.appIcon

        displayStates[result.watcherID] = display

        if let resolvedWarning, resolvedWarning.isPermissionIssue, hasScreenRecordingPermission {
            hasScreenRecordingPermission = false
        }

        if let index = watchers.firstIndex(where: { $0.id == result.watcherID }) {
            var updated = watchers[index]
            var changed = false

            if updated.isAutoPaused != result.isAutoPaused {
                updated.isAutoPaused = result.isAutoPaused
                changed = true
            }
            if updated.lastTriggeredAt != result.lastTriggeredAt {
                updated.lastTriggeredAt = result.lastTriggeredAt
                changed = true
            }

            if changed {
                updated.updatedAt = Date()
                watchers[index] = updated
                scheduleSave()
            }
        }

        if result.triggered {
            beginTriggeredHold()
        }

        if result.isAutoPaused {
            stopPolling(for: result.watcherID)
            mutateDisplay(result.watcherID) { display in
                display.status = .paused
            }
        }

        recomputeMenuBarStatus()
    }

    private func previousDistinctText(
        current: String,
        candidate: String?,
        history: [OCRHistoryEntry]
    ) -> String? {
        let normalizedCurrent = normalizedForComparison(current)

        if let candidate, !candidate.isEmpty,
           normalizedForComparison(candidate) != normalizedCurrent {
            return candidate
        }

        if let latestEntry = history.last,
           let previous = latestEntry.previousText,
           !previous.isEmpty,
           normalizedForComparison(previous) != normalizedCurrent {
            return previous
        }

        if history.count >= 2 {
            let earlier = history[history.count - 2].text
            if !earlier.isEmpty,
               normalizedForComparison(earlier) != normalizedCurrent {
                return earlier
            }
        }

        return nil
    }

    private func normalizedForComparison(_ text: String) -> String {
        TextNormalizer.normalized(text, ignoringWhitespace: true)
    }

    private func applyScreenRecordingPermission(_ granted: Bool) {
        let previouslyGranted = hasScreenRecordingPermission
        hasScreenRecordingPermission = granted

        if !previouslyGranted, granted {
            for watcherID in watchers.map(\.id) {
                mutateDisplay(watcherID) { display in
                    if display.warning == .screenRecordingPermissionDenied {
                        display.warning = nil
                    }
                    if display.status == .warning {
                        display.status = .idle
                    }
                }
            }
            restartPollingForAllEnabled()
        }

        recomputeMenuBarStatus()
    }

    private func refreshAppIcon(for watcher: Watcher) {
        guard var display = displayStates[watcher.id] else {
            return
        }
        display.appIcon = iconProvider.icon(for: display.resolvedWindow)
            ?? iconProvider.icon(
                forBundleIdentifier: watcher.target.window?.bundleIdentifier
            )
            ?? display.appIcon
        displayStates[watcher.id] = display
    }

    private func mutateDisplay(
        _ watcherID: UUID,
        _ mutation: (inout WatcherDisplayState) -> Void
    ) {
        guard let watcher = watcher(id: watcherID) else {
            return
        }
        var display = displayStates[watcherID] ?? makeInitialDisplayState(for: watcher)
        mutation(&display)
        displayStates[watcherID] = display
    }

    private func resetDisplaySampling(for watcherID: UUID) {
        let watcher = watcher(id: watcherID)

        mutateDisplay(watcherID) { display in
            display.lastText = ""
            display.previousText = nil
            display.thumbnail = nil
            display.history = []
            display.evaluation = nil
            display.warning = nil
            display.isAutoPaused = false
            display.status = .idle
            display.resolvedWindow = nil
            display.ocrLines = []
            display.unchangedDuration = 0
            display.appIcon = iconProvider.icon(
                forBundleIdentifier: watcher?.target.window?.bundleIdentifier
            )
        }
    }

    private func beginTriggeredHold() {
        triggeredHoldUntil = Date().addingTimeInterval(8)
        triggeredHoldTask?.cancel()
        triggeredHoldTask = Task { [weak self] in
            do {
                try await Task.sleep(nanoseconds: 8_000_000_000)
            } catch {
                return
            }
            guard let self, !Task.isCancelled else {
                return
            }
            self.triggeredHoldUntil = nil
            self.triggeredHoldTask = nil
            self.recomputeMenuBarStatus()
        }
    }

    private var isTriggeredHoldActive: Bool {
        guard let triggeredHoldUntil else {
            return false
        }
        return triggeredHoldUntil > Date()
    }

    private func recomputeMenuBarStatus() {
        guard !isGloballyPaused else {
            menuBarStatus = .idle
            return
        }

        if !hasScreenRecordingPermission {
            menuBarStatus = .warning
            return
        }

        let enabledWatchers = watchers.filter {
            $0.isEnabled && !$0.isAutoPaused && !$0.isSnoozed()
        }
        guard !enabledWatchers.isEmpty else {
            menuBarStatus = isTriggeredHoldActive ? .triggered : .idle
            return
        }

        let statuses = enabledWatchers.map(effectiveStatus(for:))

        if statuses.contains(.warning) {
            menuBarStatus = .warning
        } else if isTriggeredHoldActive {
            menuBarStatus = .triggered
        } else if statuses.contains(.triggered) {
            menuBarStatus = .triggered
        } else if statuses.contains(.watching) {
            menuBarStatus = .watching
        } else {
            menuBarStatus = .idle
        }
    }

    private func scheduleSave() {
        guard didLoadSuccessfully || hasUserMutations else {
            return
        }
        saveTask?.cancel()
        let snapshot = watchers

        saveTask = Task { [weak self] in
            do {
                try await Task.sleep(nanoseconds: 400_000_000)
            } catch {
                return
            }

            guard let self, !Task.isCancelled else {
                return
            }
            self.persist(snapshot)
        }
    }

    private func persist(_ watchers: [Watcher]) {
        // A failed load must never wipe the on-disk file: only write once the
        // original load succeeded or the user has made new edits this session.
        guard didLoadSuccessfully || hasUserMutations else {
            return
        }

        do {
            try store.save(watchers)
            saveErrorMessage = nil
        } catch {
            saveErrorMessage = error.localizedDescription
        }
    }

    private static func isDeferredForceCheck(_ result: WatcherPollResult) -> Bool {
        !result.didCapture
            && !result.didRunOCR
            && !result.skippedOCRDueToUnchangedPixels
            && result.warning == nil
            && result.status == .watching
    }

    private func uniqueName(
        _ baseName: String,
        existingNames: Set<String>? = nil
    ) -> String {
        let trimmed = baseName.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedBase = trimmed.isEmpty ? "Untitled Watcher" : trimmed
        let takenNames = existingNames ?? Set(watchers.map(\.name))
        guard takenNames.contains(resolvedBase) else {
            return resolvedBase
        }

        var suffix = 2
        while takenNames.contains("\(resolvedBase) \(suffix)") {
            suffix += 1
        }
        return "\(resolvedBase) \(suffix)"
    }
}
