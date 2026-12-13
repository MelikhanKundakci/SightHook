import AppKit
import SightHookCore
import SwiftUI

struct StatusDotView: View {
    let status: WatcherStatus
    var size: CGFloat = 8

    var body: some View {
        let color = AppTheme.statusColor(for: status)
        Circle()
            .fill(color)
            .frame(width: size, height: size)
            .overlay(
                Circle()
                    .stroke(color.opacity(0.35), lineWidth: size > 9 ? 4 : 3)
                    .blur(radius: 2)
            )
            .shadow(
                color: color.opacity(status == .paused || status == .idle ? 0 : 0.55),
                radius: 3
            )
            .accessibilityLabel(AppTheme.statusLabel(for: status))
    }
}

/// A live "Snoozed <remaining>" pill. `TimelineView` refreshes the countdown
/// once per second without publishing state from `AppState`.
struct SnoozeBadge: View {
    let until: Date
    var compact = false

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let remaining = max(0, until.timeIntervalSince(context.date))
            Label(remainingText(remaining), systemImage: "bell.slash.fill")
                .font(.system(size: compact ? 8.5 : 10, weight: .medium))
                .foregroundStyle(AppTheme.indigo)
                .padding(.horizontal, compact ? 5 : 7)
                .padding(.vertical, compact ? 1.5 : 3)
                .background(Capsule().fill(AppTheme.indigo.opacity(0.12)))
                .help("Snoozed until \(until.formatted(date: .omitted, time: .shortened))")
        }
    }

    private func remainingText(_ remaining: TimeInterval) -> String {
        guard remaining > 0 else {
            return "Resuming…"
        }
        if remaining < 60 {
            return "\(Int(remaining.rounded(.up)))s left"
        }
        let minutes = Int((remaining / 60).rounded(.up))
        if minutes < 60 {
            return "\(minutes)m left"
        }
        let hours = minutes / 60
        let leftoverMinutes = minutes % 60
        return leftoverMinutes == 0
            ? "\(hours)h left"
            : "\(hours)h \(leftoverMinutes)m left"
    }
}

struct AppIconView: View {
    let image: NSImage?
    var size: CGFloat = 22

    var body: some View {
        Group {
            if let image {
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
            } else {
                Image(systemName: "macwindow")
                    .font(.system(size: size * 0.65, weight: .medium))
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

struct CropThumbnailView: View {
    let image: CGImage?
    var width: CGFloat = 58
    var height: CGFloat = 34

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(Color(nsColor: .textBackgroundColor).opacity(0.7))

            if let image {
                Image(decorative: image, scale: 1, orientation: .up)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
            } else {
                Image(systemName: "viewfinder")
                    .font(.system(size: min(width, height) * 0.34, weight: .light))
                    .foregroundStyle(.tertiary)
            }
        }
        .frame(width: width, height: height)
        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.8)
        )
        .accessibilityHidden(true)
    }
}

struct MicroActionButton: View {
    let systemImage: String
    let help: String
    let action: () -> Void
    var isDisabled = false

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 11, weight: .semibold))
                .frame(width: 22, height: 20)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(isDisabled ? Color.secondary.opacity(0.45) : Color.secondary)
        .disabled(isDisabled)
        .help(help)
    }
}
