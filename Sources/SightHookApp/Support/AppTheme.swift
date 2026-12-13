import AppKit
import SightHookCore
import SwiftUI

enum AppTheme {
    static let accent = Color(red: 0.36, green: 0.91, blue: 0.95)
    static let indigo = Color(red: 0.49, green: 0.55, blue: 1.0)
    static let warning = Color(nsColor: .systemYellow)
    static let triggered = Color(nsColor: .systemOrange)
    static let active = Color(red: 0.36, green: 0.85, blue: 0.62)

    static let accentNSColor = NSColor(
        srgbRed: 0.36,
        green: 0.91,
        blue: 0.95,
        alpha: 1
    )
    static let indigoNSColor = NSColor(
        srgbRed: 0.49,
        green: 0.55,
        blue: 1.0,
        alpha: 1
    )

    static func statusColor(for status: WatcherStatus) -> Color {
        switch status {
        case .watching:
            return active
        case .triggered:
            return triggered
        case .warning:
            return warning
        case .paused, .idle:
            return Color.secondary.opacity(0.55)
        }
    }

    static func statusLabel(for status: WatcherStatus) -> String {
        switch status {
        case .idle:
            return "Idle"
        case .watching:
            return "Watching"
        case .triggered:
            return "Triggered"
        case .warning:
            return "Warning"
        case .paused:
            return "Paused"
        }
    }
}
