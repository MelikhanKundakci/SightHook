@preconcurrency import Carbon
import AppKit
import Combine
import Foundation

@MainActor
final class HotkeyManager: ObservableObject {
    struct Shortcut: Codable, Equatable, Sendable {
        var keyCode: UInt32
        var carbonModifiers: UInt32
        var displayString: String

        static let defaultShortcut = Shortcut(
            keyCode: UInt32(kVK_ANSI_O),
            carbonModifiers: UInt32(cmdKey | shiftKey),
            displayString: "⇧⌘O"
        )

        static func from(event: NSEvent) -> Shortcut? {
            let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            let modifiers = carbonModifiers(from: flags)
            guard modifiers != 0,
                  hasPrimaryModifier(flags),
                  event.keyCode != UInt16(kVK_Escape),
                  !isReservedSystemShortcut(keyCode: event.keyCode, flags: flags) else {
                return nil
            }

            let key = keyDisplayString(for: event)
            guard !key.isEmpty else {
                return nil
            }

            return Shortcut(
                keyCode: UInt32(event.keyCode),
                carbonModifiers: modifiers,
                displayString: displayModifiers(flags) + key
            )
        }

        /// A shortcut needs at least one of ⌘, ⌃, or ⌥. Shift-only shortcuts
        /// (e.g. `Shift+A`) would swallow ordinary typing, so reject them.
        private static func hasPrimaryModifier(_ flags: NSEvent.ModifierFlags) -> Bool {
            flags.contains(.command) || flags.contains(.control) || flags.contains(.option)
        }

        /// Rejects combinations macOS already owns (⌘Q, ⌘W, ⌘H, ⌘M, ⌘Tab).
        private static func isReservedSystemShortcut(
            keyCode: UInt16,
            flags: NSEvent.ModifierFlags
        ) -> Bool {
            guard flags.contains(.command),
                  !flags.contains(.control),
                  !flags.contains(.option) else {
                return false
            }

            switch Int(keyCode) {
            case kVK_ANSI_Q, kVK_ANSI_W, kVK_ANSI_H, kVK_ANSI_M, kVK_Tab:
                return true
            default:
                return false
            }
        }

        private static func carbonModifiers(from flags: NSEvent.ModifierFlags) -> UInt32 {
            var modifiers: UInt32 = 0
            if flags.contains(.control) {
                modifiers |= UInt32(controlKey)
            }
            if flags.contains(.option) {
                modifiers |= UInt32(optionKey)
            }
            if flags.contains(.shift) {
                modifiers |= UInt32(shiftKey)
            }
            if flags.contains(.command) {
                modifiers |= UInt32(cmdKey)
            }
            return modifiers
        }

        private static func displayModifiers(_ flags: NSEvent.ModifierFlags) -> String {
            var result = ""
            if flags.contains(.control) {
                result += "⌃"
            }
            if flags.contains(.option) {
                result += "⌥"
            }
            if flags.contains(.shift) {
                result += "⇧"
            }
            if flags.contains(.command) {
                result += "⌘"
            }
            return result
        }

        private static func keyDisplayString(for event: NSEvent) -> String {
            switch Int(event.keyCode) {
            case kVK_Return, kVK_ANSI_KeypadEnter:
                return "↩"
            case kVK_Tab:
                return "⇥"
            case kVK_Space:
                return "Space"
            case kVK_Delete:
                return "⌫"
            case kVK_ForwardDelete:
                return "⌦"
            case kVK_LeftArrow:
                return "←"
            case kVK_RightArrow:
                return "→"
            case kVK_UpArrow:
                return "↑"
            case kVK_DownArrow:
                return "↓"
            case kVK_Home:
                return "↖"
            case kVK_End:
                return "↘"
            case kVK_PageUp:
                return "⇞"
            case kVK_PageDown:
                return "⇟"
            case kVK_F1:
                return "F1"
            case kVK_F2:
                return "F2"
            case kVK_F3:
                return "F3"
            case kVK_F4:
                return "F4"
            case kVK_F5:
                return "F5"
            case kVK_F6:
                return "F6"
            case kVK_F7:
                return "F7"
            case kVK_F8:
                return "F8"
            case kVK_F9:
                return "F9"
            case kVK_F10:
                return "F10"
            case kVK_F11:
                return "F11"
            case kVK_F12:
                return "F12"
            default:
                let characters = event.charactersIgnoringModifiers ?? ""
                return characters
                    .trimmingCharacters(in: .newlines)
                    .uppercased()
            }
        }
    }

    @Published private(set) var shortcut: Shortcut
    @Published private(set) var registrationError: String?

    var onTrigger: (() -> Void)?

    private let defaults: UserDefaults
    private let storageKey = "globalHotkey"
    private nonisolated(unsafe) var hotKeyRef: EventHotKeyRef?
    private nonisolated(unsafe) var eventHandlerRef: EventHandlerRef?
    private var isShutDown = false
    private var isSuspended = false

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults

        if let data = defaults.data(forKey: storageKey),
           let storedShortcut = try? JSONDecoder().decode(Shortcut.self, from: data) {
            self.shortcut = storedShortcut
        } else {
            self.shortcut = .defaultShortcut
        }

        installEventHandler()

        if eventHandlerRef != nil {
            let status = register(shortcut)
            if status != noErr {
                registrationError = Self.conflictMessage
            }
        }
    }

    @discardableResult
    func setShortcut(_ newShortcut: Shortcut) -> Bool {
        guard newShortcut != shortcut else {
            registrationError = nil
            return true
        }

        let previousShortcut = shortcut
        unregister()

        if register(newShortcut) == noErr {
            shortcut = newShortcut
            registrationError = nil
            persist(newShortcut)
            return true
        }

        let restored = register(previousShortcut) == noErr
        if restored {
            shortcut = previousShortcut
            registrationError = Self.conflictMessage
        } else {
            registrationError = "The shortcut is unavailable, and the previous shortcut could not be restored."
        }
        return false
    }

    func resetToDefault() {
        _ = setShortcut(.defaultShortcut)
    }

    func fire() {
        guard !isSuspended else {
            return
        }
        onTrigger?()
    }

    func suspendRegistration() {
        isSuspended = true
        unregister()
    }

    func resumeRegistration() {
        isSuspended = false

        guard !isShutDown, hotKeyRef == nil else {
            return
        }

        // Preserve a failure message produced while recording (for example a
        // rejected or conflicting shortcut) instead of clearing it here.
        let failedPreviously = registrationError != nil
        if register(shortcut) == noErr {
            if !failedPreviously {
                registrationError = nil
            }
        } else {
            registrationError = Self.conflictMessage
        }
    }

    deinit {
        if let hotKeyRef {
            UnregisterEventHotKey(hotKeyRef)
        }
        if let eventHandlerRef {
            RemoveEventHandler(eventHandlerRef)
        }
    }

    func shutdown() {
        guard !isShutDown else {
            return
        }
        isShutDown = true
        unregister()

        if let eventHandlerRef {
            RemoveEventHandler(eventHandlerRef)
            self.eventHandlerRef = nil
        }
        onTrigger = nil
    }

    private func persist(_ shortcut: Shortcut) {
        guard let data = try? JSONEncoder().encode(shortcut) else {
            return
        }
        defaults.set(data, forKey: storageKey)
    }

    private func installEventHandler() {
        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )

        let status = InstallEventHandler(
            GetApplicationEventTarget(),
            sighthookHotKeyEventHandler,
            1,
            &eventType,
            Unmanaged.passUnretained(self).toOpaque(),
            &eventHandlerRef
        )

        if status != noErr {
            registrationError = "Could not install the global shortcut handler."
        }
    }

    private func register(_ shortcut: Shortcut) -> OSStatus {
        var reference: EventHotKeyRef?
        let hotKeyID = EventHotKeyID(
            signature: sighthookHotKeySignature,
            id: sighthookHotKeyID
        )

        let status = RegisterEventHotKey(
            shortcut.keyCode,
            shortcut.carbonModifiers,
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &reference
        )

        if status == noErr {
            hotKeyRef = reference
        }
        return status
    }

    private func unregister() {
        if let hotKeyRef {
            UnregisterEventHotKey(hotKeyRef)
            self.hotKeyRef = nil
        }
    }

    private static let conflictMessage =
        "That shortcut is already in use by another app. Choose a different combination."
}

private let sighthookHotKeySignature: OSType = 0x5348_4F4B
private let sighthookHotKeyID: UInt32 = 1

private func sighthookHotKeyEventHandler(
    _ nextHandler: EventHandlerCallRef?,
    _ event: EventRef?,
    _ userData: UnsafeMutableRawPointer?
) -> OSStatus {
    guard let event, let userData else {
        return OSStatus(eventNotHandledErr)
    }

    var hotKeyID = EventHotKeyID()
    let status = withUnsafeMutablePointer(to: &hotKeyID) { pointer in
        GetEventParameter(
            event,
            EventParamName(kEventParamDirectObject),
            EventParamType(typeEventHotKeyID),
            nil,
            MemoryLayout<EventHotKeyID>.size,
            nil,
            pointer
        )
    }

    guard status == noErr,
          hotKeyID.signature == sighthookHotKeySignature,
          hotKeyID.id == sighthookHotKeyID else {
        return OSStatus(eventNotHandledErr)
    }

    let manager = Unmanaged<HotkeyManager>.fromOpaque(userData).takeUnretainedValue()
    Task { @MainActor in
        manager.fire()
    }
    return noErr
}
