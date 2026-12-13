import AppKit
import Combine
import Foundation
import ServiceManagement
import SightHookCore

@MainActor
final class AppPreferences: ObservableObject {
    private enum Key {
        static let pollingInterval = "defaultPollingIntervalSeconds"
        static let ocrAccuracy = "defaultOCRAccuracy"
    }

    @Published var defaultPollingInterval: PollingInterval {
        didSet {
            defaults.set(defaultPollingInterval.rawValue, forKey: Key.pollingInterval)
        }
    }

    @Published var defaultOCRAccuracy: OCRAccuracy {
        didSet {
            defaults.set(defaultOCRAccuracy.rawValue, forKey: Key.ocrAccuracy)
        }
    }

    @Published private(set) var launchAtLoginEnabled: Bool
    @Published private(set) var launchAtLoginStatus: SMAppService.Status
    @Published private(set) var launchAtLoginBusy = false
    @Published var launchAtLoginError: String?

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults

        let storedInterval = defaults.double(forKey: Key.pollingInterval)
        self.defaultPollingInterval = PollingInterval(rawValue: storedInterval) ?? .twoSeconds

        let storedAccuracy = defaults.string(forKey: Key.ocrAccuracy)
        self.defaultOCRAccuracy = storedAccuracy.flatMap(OCRAccuracy.init(rawValue:)) ?? .accurate

        let status = SMAppService.mainApp.status
        self.launchAtLoginStatus = status
        self.launchAtLoginEnabled = status == .enabled
    }

    var appVersionDescription: String {
        let version = Bundle.main.object(
            forInfoDictionaryKey: "CFBundleShortVersionString"
        ) as? String ?? "0.1.0"
        let build = Bundle.main.object(
            forInfoDictionaryKey: "CFBundleVersion"
        ) as? String ?? "1"
        return "SightHook \(version) (\(build))"
    }

    var launchAtLoginRequiresApproval: Bool {
        launchAtLoginStatus == .requiresApproval
    }

    var launchAtLoginStatusHint: String? {
        switch launchAtLoginStatus {
        case .requiresApproval:
            return "SightHook is waiting for approval. Allow it in System Settings → General → Login Items to finish enabling launch at login."
        case .notFound:
            return "The login item could not be found. Move SightHook into /Applications and try again."
        case .enabled, .notRegistered:
            return nil
        @unknown default:
            return nil
        }
    }

    func refreshLaunchAtLoginStatus() {
        let status = SMAppService.mainApp.status
        launchAtLoginStatus = status
        launchAtLoginEnabled = status == .enabled
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        guard !launchAtLoginBusy else {
            return
        }

        launchAtLoginBusy = true
        launchAtLoginError = nil

        do {
            if enabled {
                if SMAppService.mainApp.status != .enabled {
                    try SMAppService.mainApp.register()
                }
            } else if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            launchAtLoginError = error.localizedDescription
        }

        refreshLaunchAtLoginStatus()
        launchAtLoginBusy = false
    }

    func openLoginItemsSettings() {
        let settingsURL = URL(
            string: "x-apple.systempreferences:com.apple.LoginItems-Settings.extension"
        )
        if let settingsURL {
            NSWorkspace.shared.open(settingsURL)
        }
    }
}
