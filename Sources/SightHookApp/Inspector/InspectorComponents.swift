import AppKit
import SightHookCore
import SwiftUI

struct InspectorCard<Content: View>: View {
    let title: String
    let systemImage: String
    @ViewBuilder let content: Content

    init(
        title: String,
        systemImage: String,
        @ViewBuilder content: () -> Content
    ) {
        self.title = title
        self.systemImage = systemImage
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(title, systemImage: systemImage)
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(.secondary)

            content
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor).opacity(0.46))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.065), lineWidth: 1)
        )
    }
}

struct StatusPill: View {
    let status: WatcherStatus

    var body: some View {
        HStack(spacing: 5) {
            StatusDotView(status: status, size: 6)
            Text(AppTheme.statusLabel(for: status))
                .font(.system(size: 10.5, weight: .medium))
        }
        .foregroundStyle(AppTheme.statusColor(for: status))
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(
            Capsule()
                .fill(AppTheme.statusColor(for: status).opacity(0.11))
        )
    }
}

struct InspectorErrorBanner: View {
    let message: String
    var actionTitle: String?
    var action: (() -> Void)?

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(AppTheme.warning)
            Text(message)
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            }
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(AppTheme.warning.opacity(0.09))
        )
    }
}

extension ActionConfig.Kind {
    var symbolName: String {
        switch self {
        case .notification:
            return "bell.badge"
        case .sound:
            return "speaker.wave.2"
        case .shell:
            return "terminal"
        case .webhook:
            return "network"
        }
    }
}

extension TriggerRule.Kind {
    var symbolName: String {
        switch self {
        case .textChange:
            return "text.cursor"
        case .contains:
            return "text.magnifyingglass"
        case .notContains:
            return "text.magnifyingglass"
        case .regex:
            return "curlybraces"
        case .numeric:
            return "number"
        case .inactivity:
            return "hourglass"
        }
    }
}
