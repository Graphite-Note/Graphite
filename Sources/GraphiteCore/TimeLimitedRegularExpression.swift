import Foundation

/// Regular expression matching that gives up. A pattern with nested repetition, such as
/// `(a+)+$`, can backtrack for minutes on one line, and neither a search nor a base may
/// hang on one note. With `reportProgress`, Foundation calls back periodically during a
/// long match, not only once per match, so the time limit and the task's cancellation are
/// checked while the pattern runs.
public enum TimeLimitedRegularExpression {
    public static let maximumMatchDuration: Duration = .seconds(1)

    /// The time matching is limited by, unless a test sets it.
    @Sendable public static func currentTime() -> Duration { LiveApplicationClock().now }

    /// Why matching stopped before it finished.
    public enum Interruption: Error, Equatable, Sendable {
        case timeLimitExceeded
        case cancelled
    }

    /// The matches of `regularExpression` in `text`, or in its `range`, in order, at most `maximumMatchCount`.
    /// Throws `Interruption` when matching runs longer than `maximumDuration` or the
    /// calling task is cancelled.
    /// - Parameter now: The time, which a test sets.
    public static func matches(of regularExpression: NSRegularExpression, in text: String, options: NSRegularExpression.MatchingOptions = [],
                               range: NSRange? = nil, maximumMatchCount: Int = .max,
                               maximumDuration: Duration = maximumMatchDuration,
                               now: () -> Duration = currentTime) throws -> [NSTextCheckingResult] {
        let startTime = now()
        var matches: [NSTextCheckingResult] = []
        var interruption: Interruption?
        regularExpression.enumerateMatches(in: text, options: options.union(.reportProgress),
                                           range: range ?? NSRange(location: 0, length: (text as NSString).length)) { match, _, stop in
            if let match {
                matches.append(match)
                if matches.count >= maximumMatchCount { stop.pointee = true; return }
            }
            if Task.isCancelled {
                interruption = .cancelled
                stop.pointee = true
            } else if now() - startTime > maximumDuration {
                interruption = .timeLimitExceeded
                stop.pointee = true
            }
        }
        if let interruption { throw interruption }
        return matches
    }

    /// The first match of `regularExpression` in `text`, or nil. Throws as `matches` does.
    public static func firstMatch(of regularExpression: NSRegularExpression, in text: String,
                                  options: NSRegularExpression.MatchingOptions = [], range: NSRange? = nil,
                                  maximumDuration: Duration = maximumMatchDuration,
                                  now: () -> Duration = currentTime) throws -> NSTextCheckingResult? {
        try matches(of: regularExpression, in: text, options: options, range: range, maximumMatchCount: 1, maximumDuration: maximumDuration, now: now).first
    }
}
