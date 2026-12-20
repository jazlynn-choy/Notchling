import Foundation
import Testing
@testable import NotchlingCore

@MainActor
@Suite("Timer and stopwatch")
struct TimerStoreTests {
    /// A clock the test moves by hand.
    final class ManualClock {
        var now = Date(timeIntervalSince1970: 1_794_063_600)
        func advance(_ seconds: TimeInterval) { now.addTimeInterval(seconds) }
    }

    let clock = ManualClock()

    func makeStore(_ defaults: UserDefaults = makeIsolatedDefaults()) -> TimerStore {
        let clock = clock
        return TimerStore(defaults: defaults, clock: { clock.now })
    }

    // MARK: Parsing

    @Test(arguments: [
        ("10", 600.0), ("1.5", 90), ("1:30", 90), ("0:45", 45), ("1:02:03", 3723),
        ("1h 30m", 5400), ("2m30s", 150), ("45 sec", 45), ("1.5h", 5400), ("90 min", 5400),
        ("1 hour 5 minutes", 3900), ("  3M ", 180), ("24h", 86400),
    ])
    func readsLengthsAsTyped(text: String, seconds: Double) {
        #expect(TimerStore.parseDuration(text) == seconds)
    }

    @Test(arguments: ["", "abc", "0", "0:00", "1:75", "25h", "5m 5m", "-3", "3 parsecs", "1::2", "m5"])
    func rejectsWhatItCantRead(text: String) {
        #expect(TimerStore.parseDuration(text) == nil)
    }

    @Test func formatsWithHoursOnlyWhenNeeded() {
        #expect(TimerStore.format(299.2) == "5:00")
        #expect(TimerStore.format(299.2, roundingUp: false) == "4:59")
        #expect(TimerStore.format(3723) == "1:02:03")
        #expect(TimerStore.format(0) == "0:00")
    }

    // MARK: Countdown

    @Test func countsDownAndFinishesOnce() {
        let store = makeStore()
        var finished = 0
        store.onFinish = { finished += 1 }
        store.setDuration(90)
        store.toggleCountdown()
        clock.advance(30)
        #expect(store.remaining(at: clock.now) == 60)
        clock.advance(60)
        store.tick(now: clock.now)
        store.tick(now: clock.now)
        #expect(store.countdown == .finished)
        #expect(finished == 1)
    }

    @Test func pauseFreezesTheCountdown() {
        let store = makeStore()
        store.setDuration(100)
        store.toggleCountdown()
        clock.advance(40)
        store.toggleCountdown()
        clock.advance(500)
        #expect(store.remaining(at: clock.now) == 60)
        store.toggleCountdown()
        clock.advance(10)
        #expect(store.remaining(at: clock.now) == 50)
    }

    @Test func startsFromTypedTextAndClearsIt() {
        let store = makeStore()
        store.input = "2m"
        #expect(store.startFromInput())
        #expect(store.input.isEmpty)
        #expect(store.duration == 120)
        #expect(store.isCountdownRunning)
    }

    @Test func keepsUnreadableTextForFixing() {
        let store = makeStore()
        store.input = "soon"
        #expect(!store.startFromInput())
        #expect(store.input == "soon")
        #expect(store.inputError)
        #expect(store.countdown == .idle)
        store.input = "soon-ish"
        #expect(!store.inputError)
    }

    @Test func lengthCantChangeWhileRunning() {
        let store = makeStore()
        store.setDuration(60)
        store.toggleCountdown()
        #expect(!store.setDuration(600))
        #expect(store.duration == 60)
    }

    @Test func remembersLengthAndMode() {
        let defaults = makeIsolatedDefaults()
        let first = makeStore(defaults)
        first.setDuration(420)
        first.mode = .stopwatch
        let second = makeStore(defaults)
        #expect(second.duration == 420)
        #expect(second.mode == .stopwatch)
    }

    // MARK: Stopwatch

    @Test func stopwatchBanksTimeAcrossStops() {
        let store = makeStore()
        store.toggleStopwatch()
        clock.advance(10)
        store.toggleStopwatch()
        clock.advance(100)   // stopped: doesn't count
        #expect(store.elapsed(at: clock.now) == 10)
        store.toggleStopwatch()
        clock.advance(5)
        #expect(store.elapsed(at: clock.now) == 15)
    }

    @Test func lapsRecordSplitsAndLengths() {
        let store = makeStore()
        store.lap()   // not running: ignored
        #expect(store.laps.isEmpty)
        store.toggleStopwatch()
        clock.advance(30)
        store.lap()
        clock.advance(45)
        store.lap()
        #expect(store.laps == [75, 30])
        #expect(store.lapDurations == [45, 30])
    }

    @Test func resetClearsTheStopwatch() {
        let store = makeStore()
        store.toggleStopwatch()
        clock.advance(20)
        store.lap()
        store.resetStopwatch()
        #expect(!store.isStopwatchActive)
        #expect(store.laps.isEmpty)
        #expect(store.elapsed(at: clock.now) == 0)
    }

    @Test func timerAndStopwatchRunIndependently() {
        let store = makeStore()
        store.setDuration(60)
        store.toggleCountdown()
        store.toggleStopwatch()
        store.mode = .stopwatch
        clock.advance(20)
        #expect(store.isCountdownRunning)
        #expect(store.remaining(at: clock.now) == 40)
        #expect(store.elapsed(at: clock.now) == 20)
    }
}
