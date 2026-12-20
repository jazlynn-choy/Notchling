import Foundation

/// A countdown timer of any length and a stopwatch, shown together in one widget.
///
/// Like `FocusTimer`, both keep dates rather than counting seconds, so they stay exact if the
/// Mac sleeps or a clock tick is late. The two run independently: switching the card between
/// them never stops either one.
@MainActor
public final class TimerStore: ObservableObject {
    public enum Mode: String, CaseIterable, Sendable {
        case timer, stopwatch

        public var title: String { self == .timer ? "Timer" : "Stopwatch" }
    }

    public enum CountdownState: Equatable, Sendable {
        case idle
        case running(endsAt: Date)
        case paused(remaining: TimeInterval)
        case finished
    }

    /// Quick picks under the countdown, in minutes.
    public static let presetMinutes = [1, 5, 10, 30]
    /// The longest countdown accepted: a day.
    public static let maxDuration: TimeInterval = 24 * 60 * 60
    /// Laps kept; older ones are dropped.
    public static let maxLaps = 50

    static let modeKey = "timerMode"
    static let durationKey = "timerDuration"

    /// Which half the card shows. Persisted.
    @Published public var mode: Mode {
        didSet { defaults.set(mode.rawValue, forKey: Self.modeKey) }
    }

    // MARK: Countdown

    @Published public private(set) var countdown: CountdownState = .idle
    /// Length of the countdown. Persisted, so the last one sticks.
    @Published public private(set) var duration: TimeInterval
    /// Text typed into the length field, such as "1h 30m". Editing it clears `inputError`.
    @Published public var input = "" {
        didSet { if input != oldValue { inputError = false } }
    }
    /// True after `startFromInput()` couldn't read the text, so the field can show it.
    @Published public private(set) var inputError = false

    /// Called once when a running countdown reaches zero.
    public var onFinish: (() -> Void)?

    // MARK: Stopwatch

    /// When the stopwatch was last started; nil while stopped.
    @Published public private(set) var stopwatchStartedAt: Date?
    /// Time banked from earlier runs, before the latest start.
    @Published public private(set) var stopwatchBanked: TimeInterval = 0
    /// Split times, newest first: the stopwatch reading at each lap.
    @Published public private(set) var laps: [TimeInterval] = []

    private let defaults: UserDefaults
    private let clock: () -> Date

    public init(defaults: UserDefaults = .standard, clock: @escaping () -> Date = Date.init) {
        self.defaults = defaults
        self.clock = clock
        mode = defaults.string(forKey: Self.modeKey).flatMap(Mode.init(rawValue:)) ?? .timer
        let stored = defaults.double(forKey: Self.durationKey)
        duration = (1...Self.maxDuration).contains(stored) ? stored : 5 * 60
    }

    // MARK: Countdown actions

    public var isCountdownRunning: Bool {
        if case .running = countdown { return true }
        return false
    }

    public var isCountdownActive: Bool {
        switch countdown {
        case .running, .paused: return true
        case .idle, .finished: return false
        }
    }

    public func remaining(at now: Date) -> TimeInterval {
        switch countdown {
        case .idle: return duration
        case .running(let end): return max(0, end.timeIntervalSince(now))
        case .paused(let remaining): return remaining
        case .finished: return 0
        }
    }

    /// 0 at the start, 1 when done.
    public func progress(at now: Date) -> Double {
        guard duration > 0 else { return 0 }
        return min(1, max(0, 1 - remaining(at: now) / duration))
    }

    /// Sets the length, if the countdown isn't in use. Returns false when it can't.
    @discardableResult
    public func setDuration(_ seconds: TimeInterval) -> Bool {
        guard (1...Self.maxDuration).contains(seconds), !isCountdownActive else { return false }
        duration = seconds.rounded()
        defaults.set(duration, forKey: Self.durationKey)
        if countdown == .finished { countdown = .idle }
        return true
    }

    /// Reads `input` as a length and starts the countdown. Leaves the text for fixing if it
    /// can't be read.
    @discardableResult
    public func startFromInput() -> Bool {
        guard !isCountdownActive else { return false }
        guard let seconds = Self.parseDuration(input), setDuration(seconds) else {
            inputError = true
            return false
        }
        input = ""
        toggleCountdown()
        return true
    }

    /// Start, pause or resume.
    public func toggleCountdown() {
        let now = clock()
        switch countdown {
        case .idle, .finished: countdown = .running(endsAt: now.addingTimeInterval(duration))
        case .running(let end): countdown = .paused(remaining: max(0, end.timeIntervalSince(now)))
        case .paused(let remaining): countdown = .running(endsAt: now.addingTimeInterval(remaining))
        }
    }

    public func resetCountdown() {
        countdown = .idle
    }

    // MARK: Stopwatch actions

    public var isStopwatchRunning: Bool { stopwatchStartedAt != nil }

    /// Running, or stopped with time on it.
    public var isStopwatchActive: Bool { isStopwatchRunning || stopwatchBanked > 0 }

    public func elapsed(at now: Date) -> TimeInterval {
        stopwatchBanked + (stopwatchStartedAt.map { max(0, now.timeIntervalSince($0)) } ?? 0)
    }

    public func toggleStopwatch() {
        let now = clock()
        if let start = stopwatchStartedAt {
            stopwatchBanked += max(0, now.timeIntervalSince(start))
            stopwatchStartedAt = nil
        } else {
            stopwatchStartedAt = now
        }
    }

    /// Records the current reading. Only while running.
    public func lap() {
        guard isStopwatchRunning else { return }
        laps.insert(elapsed(at: clock()), at: 0)
        if laps.count > Self.maxLaps { laps.removeLast(laps.count - Self.maxLaps) }
    }

    /// Length of each lap, newest first: the time since the lap before it.
    public var lapDurations: [TimeInterval] {
        laps.enumerated().map { index, split in
            split - (index + 1 < laps.count ? laps[index + 1] : 0)
        }
    }

    public func resetStopwatch() {
        stopwatchStartedAt = nil
        stopwatchBanked = 0
        laps = []
    }

    // MARK: Clock

    /// Checks whether the countdown has finished. Run on the app's 1-second clock.
    public func tick(now: Date) {
        guard case .running(let end) = countdown, now >= end else { return }
        countdown = .finished
        onFinish?()
    }

    // MARK: Parsing and formatting

    /// Reads a length the way people type it:
    /// - "10" is 10 minutes
    /// - "1:30" is 1 minute 30 seconds, "1:02:03" is 1 hour 2 minutes 3 seconds
    /// - "1h 30m", "2m30s", "45 sec", "1.5h", "90 min"
    /// Returns nil for anything else, for zero, and for more than `maxDuration`.
    public static func parseDuration(_ text: String) -> TimeInterval? {
        let trimmed = text.trimmingCharacters(in: .whitespaces).lowercased()
        guard !trimmed.isEmpty else { return nil }
        let seconds: TimeInterval?
        if let minutes = Double(trimmed) {
            seconds = minutes * 60
        } else if trimmed.contains(":") {
            seconds = parseClock(trimmed)
        } else {
            seconds = parseUnits(trimmed)
        }
        guard let seconds, seconds.isFinite, seconds >= 1, seconds <= maxDuration else { return nil }
        return seconds.rounded()
    }

    private static func parseClock(_ text: String) -> TimeInterval? {
        let parts = text.split(separator: ":", omittingEmptySubsequences: false).map { Int($0) }
        guard (2...3).contains(parts.count), parts.allSatisfy({ ($0 ?? -1) >= 0 }) else { return nil }
        let values = parts.compactMap { $0 }
        // Every part after the first is a count of 60 or less.
        guard values.dropFirst().allSatisfy({ $0 < 60 }) else { return nil }
        return TimeInterval(values.reduce(0) { $0 * 60 + $1 })
    }

    private static func parseUnits(_ text: String) -> TimeInterval? {
        let units: [(names: [String], seconds: Double)] = [
            (["hours", "hour", "hrs", "hr", "h"], 3600),
            (["minutes", "minute", "mins", "min", "m"], 60),
            (["seconds", "second", "secs", "sec", "s"], 1),
        ]
        let scanner = Scanner(string: text)
        scanner.charactersToBeSkipped = .whitespaces
        var total: Double = 0
        var used = Set<Double>()
        while !scanner.isAtEnd {
            guard let number = scanner.scanDouble(), number >= 0 else { return nil }
            guard let unit = units.first(where: { unit in unit.names.contains { scanner.scanString($0) != nil } }),
                  used.insert(unit.seconds).inserted
            else { return nil }
            total += number * unit.seconds
        }
        return total
    }

    /// "4:59", or "1:04:59" past an hour. Countdowns round up, so they never show 0:00 with
    /// time left; stopwatches round down, so they never run ahead.
    public static func format(_ seconds: TimeInterval, roundingUp: Bool = true) -> String {
        let total = Int(roundingUp ? seconds.rounded(.up) : seconds.rounded(.down))
        let hours = total / 3600, minutes = total / 60 % 60, secs = total % 60
        return hours > 0 ? String(format: "%d:%02d:%02d", hours, minutes, secs)
                         : String(format: "%d:%02d", minutes, secs)
    }

    /// "1 hour 30 minutes", for VoiceOver and preset labels.
    public static func spoken(_ seconds: TimeInterval) -> String {
        let formatter = DateComponentsFormatter()
        formatter.unitsStyle = .full
        formatter.allowedUnits = [.hour, .minute, .second]
        return formatter.string(from: seconds.rounded()) ?? format(seconds)
    }
}
