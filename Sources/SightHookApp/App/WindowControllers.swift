import AppKit
import SwiftUI

@MainActor
final class InspectorWindowController: NSWindowController {
    init(appState: AppState) {
        let hostingController = NSHostingController(
            rootView: InspectorRootView(state: appState)
        )

        let window = NSWindow(contentViewController: hostingController)
        window.title = "SightHook Inspector"
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
        window.setContentSize(NSSize(width: 1080, height: 720))
        window.minSize = NSSize(width: 900, height: 600)
        window.isReleasedWhenClosed = false
        window.tabbingMode = .disallowed
        window.center()

        super.init(window: window)
        shouldCascadeWindows = false
        window.setFrameAutosaveName("SightHookInspector")
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func show() {
        AppActivation.activate()
        if let window, window.isMiniaturized {
            window.deminiaturize(nil)
        }
        window?.makeKeyAndOrderFront(nil)
    }
}

@MainActor
final class SettingsWindowController: NSWindowController {
    init(
        preferences: AppPreferences,
        hotkeyManager: HotkeyManager,
        appState: AppState
    ) {
        let hostingController = NSHostingController(
            rootView: SettingsView(
                preferences: preferences,
                hotkeyManager: hotkeyManager,
                state: appState
            )
        )

        let window = NSWindow(contentViewController: hostingController)
        window.title = "SightHook Settings"
        window.styleMask = [.titled, .closable]
        window.setContentSize(NSSize(width: 540, height: 520))
        window.isReleasedWhenClosed = false
        window.tabbingMode = .disallowed
        window.center()

        super.init(window: window)
        shouldCascadeWindows = false
        window.setFrameAutosaveName("SightHookSettings")
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func show() {
        AppActivation.activate()
        if let window, window.isMiniaturized {
            window.deminiaturize(nil)
        }
        window?.makeKeyAndOrderFront(nil)
    }
}

@MainActor
enum AppActivation {
    static func activate() {
        // `activate(ignoringOtherApps:)` is the reliable path for an
        // `.accessory` (LSUIElement) app that is launched by a global hotkey
        // while another app is frontmost. It is warning-free on this SDK, and
        // `activateAllWindows` also brings any already-created windows forward.
        NSApp.activate(ignoringOtherApps: true)
        _ = NSRunningApplication.current.activate(options: [.activateAllWindows])
    }
}