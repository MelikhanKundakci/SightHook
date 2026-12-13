import Foundation

/// A thread-safe cache of compiled regular expressions shared by the rule
/// evaluator and the numeric extractor.
///
/// Compiling ICU patterns is comparatively expensive and watchers re-evaluate
/// the same rules on every poll, so instances are cached by pattern/options and
/// reused across polls and watchers.
final class RegexCache: @unchecked Sendable {
    static let shared = RegexCache()

    private let lock = NSLock()
    private var storage: [String: NSRegularExpression] = [:]

    func regularExpression(
        for pattern: String,
        options: NSRegularExpression.Options
    ) -> NSRegularExpression? {
        try? compiled(for: pattern, options: options)
    }

    func compiled(
        for pattern: String,
        options: NSRegularExpression.Options
    ) throws -> NSRegularExpression {
        let key = "\(options.rawValue)\u{1F}\(pattern)"

        lock.lock()
        if let cached = storage[key] {
            lock.unlock()
            return cached
        }
        lock.unlock()

        let regex = try NSRegularExpression(pattern: pattern, options: options)

        lock.lock()
        storage[key] = regex
        lock.unlock()
        return regex
    }
}
