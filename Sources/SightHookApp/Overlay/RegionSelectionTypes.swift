import AppKit
import SightHookCore
import SwiftUI

enum RegionSelectionMode: String, CaseIterable {
    case window
    case fixedScreenRegion

    var title: String {
        switch self {
        case .window:
            return "Window-Locked"
        case .fixedScreenRegion:
            return "Fixed Screen Region"
        }
    }

    var accentColor: NSColor {
        switch self {
        case .window:
            return AppTheme.accentNSColor
        case .fixedScreenRegion:
            return AppTheme.indigoNSColor
        }
    }
}

struct RegionSelectionResult {
    var target: WatcherTarget
    var suggestedName: String
    var sourceDescription: String
}

/// A one-shot, cursor-independent screenshot of a single display.
///
/// The magnifier loupe crops this image around the live cursor. It is captured
/// once when the overlay appears so following the cursor never triggers a new
/// screen capture, and it is released as soon as the overlay finishes.
struct SelectionBackdropSnapshot {
    let image: CGImage
    let screenFrame: CGRect
}
