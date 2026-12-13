import AppKit
import Combine
import SightHookCore
import SwiftUI
import UserNotifications

@main
@MainActor
enum SightHookApplication {
    static func main() {
        let application = NSApplication.shared
        let delegate = AppDelegate()
        application.delegate = delegate
        application.setActivationPolicy(.accessory)
        withExtendedLifetime(delegate) {
            application.run()
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem?
    private var popover: NSPopover?

    private var preferences: AppPreferences?
    private var appState: AppState?
    private var hotkeyManager: HotkeyManager?

    private var inspectorWindowController: InspectorWindowController?
    private var settingsWindowController: SettingsWindowController?
    private var regionSelectionController: RegionSelectionController?
    private var isPreparingSelection = false

    private var cancellables: Set<AnyCancellable> = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)

        let preferences = AppPreferences()
        let hotkeyManager = HotkeyManager()
        let appState = AppState(preferences: preferences)

        self.preferences = preferences
        self.hotkeyManager = hotkeyManager
        self.appState = appState

        configureAppStateCallbacks(appState)
        configureHotkey(hotkeyManager)
        configureNotifications()
        buildMainMenu()
        configureStatusItem(appState: appState)
        observeMenuBarStatus(appState)

        appState.start()
        updateStatusItem(for: appState.menuBarStatus)

        if let loadErrorMessage = appState.loadErrorMessage {
            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 350_000_000)
                self?.presentLoadErrorAlert(message: loadErrorMessage)
            }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        popover?.close()
        regionSelectionController?.cancel()
        appState?.shutdown()
        hotkeyManager?.shutdown()
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        appState?.refreshScreenRecordingPermission()
        appState?.refreshNotificationPermission()
    }

    func applicationDidResignActive(_ notification: Notification) {
        popover?.close()
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls {
            guard let command = SightHookURLCommand.parse(url) else {
                continue
            }
            performURLCommand(command)
        }
    }

    private func performURLCommand(_ command: SightHookURLCommand) {
        guard let appState else {
            return
        }

        switch command {
        case .newWatcher:
            beginRegionSelection(for: nil)

        case .openInspector(let watcherQuery):
            let watcherID = watcherQuery.flatMap {
                appState.watcherID(matching: $0)
            }
            showInspector(selecting: watcherID)

        case .pauseAll:
            if !appState.isGloballyPaused {
                appState.toggleGlobalPause()
            }

        case .resumeAll:
            if appState.isGloballyPaused {
                appState.toggleGlobalPause()
            }

        case .pauseWatcher(let query):
            if let watcherID = appState.watcherID(matching: query) {
                appState.pauseWatcher(id: watcherID)
            }

        case .resumeWatcher(let query):
            if let watcherID = appState.watcherID(matching: query) {
                appState.resumeWatcher(id: watcherID)
            }

        case .snoozeWatcher(let query, let minutes):
            if let watcherID = appState.watcherID(matching: query) {
                appState.snoozeWatcher(id: watcherID, minutes: minutes)
            }

        case .forceCheck(let query):
            if let watcherID = appState.watcherID(matching: query) {
                appState.forceCheck(watcherID)
            }

        case .testActions(let query):
            if let watcherID = appState.watcherID(matching: query) {
                appState.testActions(for: watcherID)
            }
        }
    }

    private func configureAppStateCallbacks(_ appState: AppState) {
        appState.onRequestNewWatcher = { [weak self] in
            self?.beginRegionSelection(for: nil)
        }
        appState.onReselectRegion = { [weak self] watcherID in
            self?.beginRegionSelection(for: watcherID)
        }
        appState.onOpenInspector = { [weak self] watcherID in
            self?.showInspector(selecting: watcherID)
        }
        appState.onOpenSettings = { [weak self] in
            self?.showSettings()
        }
        appState.onQuit = {
            NSApp.terminate(nil)
        }
    }

    private func configureHotkey(_ hotkeyManager: HotkeyManager) {
        hotkeyManager.onTrigger = { [weak self] in
            self?.beginRegionSelection(for: nil)
        }
    }

    private func configureNotifications() {
        guard UserNotificationDelivery.isAvailableInCurrentProcess else {
            return
        }

        let center = UNUserNotificationCenter.current()
        center.delegate = self

        let snoozeAction = UNNotificationAction(
            identifier: NotificationAction.snooze15MinutesActionIdentifier,
            title: "Snooze 15m",
            options: []
        )
        let category = UNNotificationCategory(
            identifier: NotificationAction.snoozeCategoryIdentifier,
            actions: [snoozeAction],
            intentIdentifiers: [],
            options: []
        )
        center.setNotificationCategories([category])

        Task {
            _ = try? await center.requestAuthorization(options: [.alert, .sound])
        }
    }

    private func configureStatusItem(appState: AppState) {
        let statusItem = NSStatusBar.system.statusItem(
            withLength: NSStatusItem.squareLength
        )
        self.statusItem = statusItem

        if let button = statusItem.button {
            button.target = self
            button.action = #selector(togglePopover)
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            button.toolTip = "SightHook"
            button.setAccessibilityLabel("SightHook")
        }

        let popover = NSPopover()
        popover.behavior = .transient
        popover.animates = true
        popover.contentSize = NSSize(width: 360, height: 520)
        popover.contentViewController = NSHostingController(
            rootView: MenuBarPopoverView(state: appState)
        )
        self.popover = popover

        updateStatusItem(for: appState.menuBarStatus)
    }

    private func observeMenuBarStatus(_ appState: AppState) {
        appState.$menuBarStatus
            .removeDuplicates()
            .sink { [weak self] status in
                self?.updateStatusItem(for: status)
            }
            .store(in: &cancellables)
    }

    private func updateStatusItem(for status: WatcherStatus) {
        guard let button = statusItem?.button else {
            return
        }

        let assetName: String
        switch status {
        case .watching:
            assetName = "MenuBarWatching"
        case .triggered:
            assetName = "MenuBarTriggered"
        case .warning:
            assetName = "MenuBarWarning"
        case .idle, .paused:
            assetName = "MenuBarIdle"
        }

        let image = NSImage(named: assetName)
            ?? NSImage(
                systemSymbolName: "viewfinder",
                accessibilityDescription: "SightHook"
            )
        image?.isTemplate = true
        button.image = image
    }

    @objc
    private func togglePopover() {
        guard let popover, let button = statusItem?.button else {
            return
        }

        if popover.isShown {
            popover.performClose(nil)
            return
        }

        appState?.refreshScreenRecordingPermission()
        appState?.clearTriggeredHold()
        AppActivation.activate()
        popover.show(
            relativeTo: button.bounds,
            of: button,
            preferredEdge: .minY
        )
    }

    private func closePopover() {
        popover?.performClose(nil)
    }

    private func showInspector(selecting watcherID: UUID?) {
        guard let appState else {
            return
        }

        if let watcherID, appState.watcher(id: watcherID) != nil {
            appState.selectedWatcherID = watcherID
        } else if appState.selectedWatcherID == nil
            || appState.watcher(id: appState.selectedWatcherID ?? UUID()) == nil {
            appState.selectedWatcherID = appState.watchers.first?.id
        }

        closePopover()

        if inspectorWindowController == nil {
            inspectorWindowController = InspectorWindowController(appState: appState)
        }
        appState.clearTriggeredHold()
        inspectorWindowController?.show()
    }

    private func showSettings() {
        guard let preferences, let hotkeyManager, let appState else {
            return
        }

        closePopover()
        appState.refreshNotificationPermission()

        if settingsWindowController == nil {
            settingsWindowController = SettingsWindowController(
                preferences: preferences,
                hotkeyManager: hotkeyManager,
                appState: appState
            )
        }
        settingsWindowController?.show()
    }

    private func beginRegionSelection(for watcherID: UUID?) {
        guard !isPreparingSelection, regionSelectionController == nil else {
            return
        }

        guard PermissionManager.hasScreenRecordingPermission else {
            closePopover()
            appState?.refreshScreenRecordingPermission()
            presentScreenRecordingPermissionAlert()
            return
        }

        appState?.refreshScreenRecordingPermission()
        isPreparingSelection = true
        AppActivation.activate()

        Task { [weak self] in
            guard let self else {
                return
            }

            let captureEngine = ScreenCaptureEngine()
            do {
                let windows = try await captureEngine.availableWindows()

                guard !Task.isCancelled else {
                    self.isPreparingSelection = false
                    return
                }

                let controller = RegionSelectionController(
                    windows: windows
                ) { [weak self] result in
                    self?.finishRegionSelection(result, watcherID: watcherID)
                }

                self.regionSelectionController = controller
                self.isPreparingSelection = false

                // Keep the popover open until the overlay is key. Closing it
                // earlier leaves this `.accessory` app with zero windows, so
                // macOS deactivates it and cooperative activation blocks the
                // overlay from regaining focus after `availableWindows()`.
                controller.show()
                self.closePopover()
            } catch {
                self.isPreparingSelection = false
                self.closePopover()
                self.appState?.refreshScreenRecordingPermission()
                self.presentCaptureErrorAlert(error)
            }
        }
    }

    private func finishRegionSelection(
        _ result: RegionSelectionResult?,
        watcherID: UUID?
    ) {
        regionSelectionController = nil

        guard let result, let appState else {
            return
        }

        if let watcherID, appState.watcher(id: watcherID) != nil {
            appState.applyReselectedTarget(result, for: watcherID)
            showInspector(selecting: watcherID)
        } else {
            let newWatcherID = appState.createWatcher(from: result)
            showInspector(selecting: newWatcherID)
        }
    }

    private func presentScreenRecordingPermissionAlert() {
        AppActivation.activate()

        let alert = NSAlert()
        alert.messageText = "Screen Recording Access Required"
        alert.informativeText = """
        SightHook needs Screen Recording permission to preview and watch window content. \
        Grant access in System Settings, then return and recheck.
        """
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Open System Settings")
        alert.addButton(withTitle: "Cancel")

        if alert.runModal() == .alertFirstButtonReturn {
            appState?.openScreenRecordingSettings()
        }
    }

    private func presentCaptureErrorAlert(_ error: Error) {
        AppActivation.activate()

        let alert = NSAlert()
        alert.messageText = "Unable to Start Region Selection"
        alert.informativeText = error.localizedDescription
        alert.alertStyle = .warning
        alert.addButton(withTitle: "OK")
        alert.runModal()

        if let captureError = error as? CaptureError,
           captureError == .screenRecordingPermissionDenied {
            appState?.openScreenRecordingSettings()
        }
    }

    private func presentLoadErrorAlert(message: String) {
        AppActivation.activate()

        let alert = NSAlert()
        alert.messageText = "Watchers Could Not Be Loaded"
        alert.informativeText = message
        alert.alertStyle = .warning
        alert.addButton(withTitle: "OK")
        alert.runModal()
    }

    private func buildMainMenu() {
        let mainMenu = NSMenu()
        let appName = "SightHook"

        let appMenuItem = NSMenuItem()
        mainMenu.addItem(appMenuItem)
        let appMenu = NSMenu()
        appMenuItem.submenu = appMenu

        let aboutItem = NSMenuItem(
            title: "About \(appName)",
            action: #selector(showAboutPanel),
            keyEquivalent: ""
        )
        aboutItem.target = self
        appMenu.addItem(aboutItem)
        appMenu.addItem(.separator())

        let settingsItem = NSMenuItem(
            title: "Settings…",
            action: #selector(showSettingsFromMenu),
            keyEquivalent: ","
        )
        settingsItem.target = self
        appMenu.addItem(settingsItem)
        appMenu.addItem(.separator())

        let quitItem = NSMenuItem(
            title: "Quit \(appName)",
            action: #selector(quitApplication),
            keyEquivalent: "q"
        )
        quitItem.target = self
        appMenu.addItem(quitItem)

        let editMenuItem = NSMenuItem()
        mainMenu.addItem(editMenuItem)
        let editMenu = NSMenu(title: "Edit")
        editMenuItem.submenu = editMenu

        editMenu.addItem(menuItem(
            title: "Undo",
            action: Selector(("undo:")),
            keyEquivalent: "z",
            modifiers: [.command]
        ))
        editMenu.addItem(menuItem(
            title: "Redo",
            action: Selector(("redo:")),
            keyEquivalent: "z",
            modifiers: [.command, .shift]
        ))
        editMenu.addItem(.separator())
        editMenu.addItem(menuItem(
            title: "Cut",
            action: #selector(NSText.cut(_:)),
            keyEquivalent: "x"
        ))
        editMenu.addItem(menuItem(
            title: "Copy",
            action: #selector(NSText.copy(_:)),
            keyEquivalent: "c"
        ))
        editMenu.addItem(menuItem(
            title: "Paste",
            action: #selector(NSText.paste(_:)),
            keyEquivalent: "v"
        ))
        editMenu.addItem(menuItem(
            title: "Select All",
            action: #selector(NSText.selectAll(_:)),
            keyEquivalent: "a"
        ))

        let windowMenuItem = NSMenuItem()
        mainMenu.addItem(windowMenuItem)
        let windowMenu = NSMenu(title: "Window")
        windowMenuItem.submenu = windowMenu

        let inspectorItem = NSMenuItem(
            title: "Open Inspector",
            action: #selector(showInspectorFromMenu),
            keyEquivalent: "i"
        )
        inspectorItem.keyEquivalentModifierMask = [.command, .shift]
        inspectorItem.target = self
        windowMenu.addItem(inspectorItem)
        windowMenu.addItem(.separator())
        windowMenu.addItem(menuItem(
            title: "Close Window",
            action: #selector(NSWindow.performClose(_:)),
            keyEquivalent: "w"
        ))

        NSApp.mainMenu = mainMenu
        NSApp.windowsMenu = windowMenu
    }

    private func menuItem(
        title: String,
        action: Selector,
        keyEquivalent: String,
        modifiers: NSEvent.ModifierFlags = [.command]
    ) -> NSMenuItem {
        let item = NSMenuItem(
            title: title,
            action: action,
            keyEquivalent: keyEquivalent
        )
        item.keyEquivalentModifierMask = modifiers
        return item
    }

    @objc
    private func showAboutPanel() {
        AppActivation.activate()
        NSApp.orderFrontStandardAboutPanel(nil)
    }

    @objc
    private func showSettingsFromMenu() {
        showSettings()
    }

    @objc
    private func showInspectorFromMenu() {
        showInspector(selecting: appState?.selectedWatcherID)
    }

    @objc
    private func quitApplication() {
        NSApp.terminate(nil)
    }
}

extension AppDelegate: UNUserNotificationCenterDelegate {
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .sound])
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let userInfo = response.notification.request.content.userInfo
        let watcherIDString = userInfo[NotificationUserInfoKey.watcherID] as? String
        let targetBundleIdentifier = userInfo[
            NotificationUserInfoKey.targetBundleIdentifier
        ] as? String
        let processIdentifier = (userInfo[
            NotificationUserInfoKey.targetProcessIdentifier
        ] as? NSNumber)?.int32Value
        let actionIdentifier = response.actionIdentifier

        let completion = MainActorCompletion(completionHandler)

        Task { @MainActor [weak self] in
            if actionIdentifier == NotificationAction.snooze15MinutesActionIdentifier {
                if let watcherIDString,
                   let watcherID = UUID(uuidString: watcherIDString) {
                    self?.appState?.snoozeWatcher(id: watcherID, minutes: 15)
                }
                completion.run()
                return
            }

            self?.handleNotificationClick(
                watcherIDString: watcherIDString,
                targetBundleIdentifier: targetBundleIdentifier,
                processIdentifier: processIdentifier
            )
            completion.run()
        }
    }

    @MainActor
    private func handleNotificationClick(
        watcherIDString: String?,
        targetBundleIdentifier: String?,
        processIdentifier: pid_t?
    ) {
        if let processIdentifier,
           let targetApplication = NSRunningApplication(
               processIdentifier: processIdentifier
           ),
           targetApplication.activate(options: [.activateAllWindows]) {
            return
        }

        if let targetBundleIdentifier,
           let targetApplication = NSRunningApplication
               .runningApplications(withBundleIdentifier: targetBundleIdentifier)
               .first,
           targetApplication.activate(options: [.activateAllWindows]) {
            return
        }

        if let watcherIDString,
           let watcherID = UUID(uuidString: watcherIDString) {
            showInspector(selecting: watcherID)
            return
        }

        showInspector(selecting: nil)
    }
}

/// Bridges a non-Sendable notification completion handler across the hop to the
/// main actor. The handler is only ever invoked from `MainActor` code.
private final class MainActorCompletion: @unchecked Sendable {
    private let completion: () -> Void

    init(_ completion: @escaping () -> Void) {
        self.completion = completion
    }

    func run() {
        completion()
    }
}
