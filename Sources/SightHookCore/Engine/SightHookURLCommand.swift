import Foundation

/// A parsed `sighthook://` deep link. The app resolves the associated watcher
/// query against its store; the parser only validates and decodes the route.
public enum SightHookURLCommand: Equatable, Sendable {
    case newWatcher
    case openInspector(watcherQuery: String?)
    case pauseAll
    case resumeAll
    case pauseWatcher(query: String)
    case resumeWatcher(query: String)
    case snoozeWatcher(query: String, minutes: Int)
    case forceCheck(query: String)
    case testActions(query: String)

    public static let scheme = "sighthook"
    public static let defaultSnoozeMinutes = 15
    public static let minimumSnoozeMinutes = 1
    public static let maximumSnoozeMinutes = 1440

    public static func parse(_ url: URL) -> SightHookURLCommand? {
        guard url.scheme?.lowercased() == scheme else {
            return nil
        }

        let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        guard let host = (components?.host ?? url.host)?.lowercased(), !host.isEmpty else {
            return nil
        }

        switch host {
        case "new":
            return .newWatcher

        case "inspector":
            let query = components?.queryItems?
                .first(where: { $0.name == "watcher" })?
                .value
                .flatMap(nonEmpty)
            return .openInspector(watcherQuery: query)

        case "pause-all":
            return .pauseAll

        case "resume-all":
            return .resumeAll

        case "pause", "resume", "snooze", "check", "test-actions":
            guard let query = pathQuery(components: components, url: url) else {
                return nil
            }
            switch host {
            case "pause":
                return .pauseWatcher(query: query)
            case "resume":
                return .resumeWatcher(query: query)
            case "snooze":
                let minutes = snoozeMinutes(components: components)
                return .snoozeWatcher(query: query, minutes: minutes)
            case "check":
                return .forceCheck(query: query)
            default:
                return .testActions(query: query)
            }

        default:
            return nil
        }
    }

    private static func snoozeMinutes(components: URLComponents?) -> Int {
        let raw = components?.queryItems?.first(where: { $0.name == "minutes" })?.value
        let requested = raw.flatMap { Int($0) } ?? defaultSnoozeMinutes
        return min(max(requested, minimumSnoozeMinutes), maximumSnoozeMinutes)
    }

    private static func pathQuery(components: URLComponents?, url: URL) -> String? {
        let encodedPath = components?.percentEncodedPath ?? url.path
        guard let first = encodedPath
            .split(separator: "/")
            .first(where: { !$0.isEmpty }) else {
            return nil
        }
        let decoded = String(first).removingPercentEncoding ?? String(first)
        return nonEmpty(decoded)
    }

    private static func nonEmpty(_ value: String) -> String? {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
