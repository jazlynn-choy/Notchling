import NotchlingCore
import SwiftUI

/// Beside the notch: the timer's time left, else the stopwatch, while either is in use.
struct TimerWing: View {
    let now: Date
    @EnvironmentObject var timers: TimerStore

    var body: some View {
        if timers.isCountdownActive || timers.countdown == .finished {
            reading(symbol: timers.countdown == .finished ? "bell.fill" : "timer",
                    text: timers.countdown == .finished ? "Done" : TimerStore.format(timers.remaining(at: now)),
                    tint: timers.isCountdownRunning || timers.countdown == .finished ? .orange : .white.opacity(0.6),
                    label: timers.countdown == .finished ? "Timer finished"
                        : "Timer, \(TimerStore.spoken(timers.remaining(at: now))) left")
        } else if timers.isStopwatchActive {
            reading(symbol: "stopwatch",
                    text: TimerStore.format(timers.elapsed(at: now), roundingUp: false),
                    tint: timers.isStopwatchRunning ? .cyan : .white.opacity(0.6),
                    label: "Stopwatch, \(TimerStore.spoken(timers.elapsed(at: now)))")
        }
    }

    private func reading(symbol: String, text: String, tint: Color, label: String) -> some View {
        HStack(spacing: 3) {
            Image(systemName: symbol).font(.system(size: 9, weight: .bold)).foregroundStyle(tint)
            Text(text).font(.system(size: 11, weight: .semibold, design: .rounded)).monospacedDigit()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
    }
}

/// A timer of any length and a stopwatch with laps, switched with the tabs at the top.
struct TimerCard: View {
    /// Passed in from the model's 1-second clock, so the time redraws once a second.
    let now: Date
    @EnvironmentObject var timers: TimerStore

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            modePicker
            if timers.mode == .timer { countdown } else { stopwatch }
        }
        .cardStyle()
    }

    // MARK: Tabs

    private var modePicker: some View {
        HStack(spacing: 2) {
            ForEach(TimerStore.Mode.allCases, id: \.self) { mode in
                Button { timers.mode = mode } label: {
                    HStack(spacing: 3) {
                        Text(mode.title)
                        // A dot on the other tab while it runs, so it isn't forgotten.
                        if mode != timers.mode && isRunning(mode) {
                            Circle().fill(mode == .timer ? Color.orange : Color.cyan).frame(width: 4, height: 4)
                        }
                    }
                    .font(.system(size: 9, weight: .semibold))
                    .padding(.horizontal, 7).padding(.vertical, 2)
                    .background(Capsule().fill(timers.mode == mode ? Color.white.opacity(0.2) : Color.clear))
                    .foregroundStyle(timers.mode == mode ? Color.white : Color.white.opacity(0.55))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(mode.title + (mode != timers.mode && isRunning(mode) ? ", running" : ""))
                .accessibilityAddTraits(timers.mode == mode ? .isSelected : [])
            }
        }
        .padding(2)
        .background(Capsule().fill(Color.white.opacity(0.06)))
    }

    private func isRunning(_ mode: TimerStore.Mode) -> Bool {
        mode == .timer ? timers.isCountdownRunning : timers.isStopwatchRunning
    }

    // MARK: Timer

    private var countdown: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .center, spacing: 8) {
                Text(timers.countdown == .finished ? "Done" : TimerStore.format(timers.remaining(at: now)))
                    .font(.system(size: 24, weight: .light, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(timers.countdown == .finished ? Color.orange : Color.white)
                    .lineLimit(1).minimumScaleFactor(0.6)
                    .accessibilityLabel(timers.countdown == .finished ? "Timer finished"
                        : "\(TimerStore.spoken(timers.remaining(at: now))) left")
                Spacer(minLength: 0)
                ControlButton(symbol: timers.isCountdownRunning ? "pause.fill" : "play.fill",
                              label: timers.isCountdownRunning ? "Pause timer"
                                  : (timers.isCountdownActive ? "Resume timer" : "Start timer")) {
                    timers.toggleCountdown()
                }
                ControlButton(symbol: "arrow.counterclockwise", label: "Reset timer") { timers.resetCountdown() }
                    .disabled(timers.countdown == .idle)
                    .opacity(timers.countdown == .idle ? 0.3 : 1)
            }
            progressBar
            if !timers.isCountdownActive { lengthPicker }
        }
    }

    private var progressBar: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.1))
                Capsule().fill(Color.orange)
                    .frame(width: proxy.size.width * timers.progress(at: now))
                    .animation(.linear(duration: 1), value: timers.progress(at: now))
            }
        }
        .frame(height: 3)
        .accessibilityHidden(true)
    }

    private var lengthPicker: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 3) {
                ForEach(TimerStore.presetMinutes, id: \.self) { minutes in
                    let selected = timers.duration == TimeInterval(minutes * 60)
                    Button("\(minutes)m") { timers.setDuration(TimeInterval(minutes * 60)) }
                        .buttonStyle(.plain)
                        .font(.system(size: 9, weight: .semibold, design: .rounded))
                        .frame(minWidth: 24, minHeight: 15)
                        .background(Capsule().fill(selected ? Color.orange : Color.white.opacity(0.08)))
                        .foregroundStyle(selected ? Color.black : Color.white)
                        .accessibilityLabel(TimerStore.spoken(TimeInterval(minutes * 60)))
                        .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
            HStack(spacing: 4) {
                Image(systemName: timers.inputError ? "exclamationmark.circle.fill" : "keyboard")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(timers.inputError ? Color.orange : Color.white.opacity(0.5))
                    .accessibilityHidden(true)
                NotchTextField(placeholder: timers.inputError ? "Try 90s, 1:30 or 1h 5m" : "Any length, then Return",
                               text: $timers.input) { timers.startFromInput() }
                    .font(.system(size: 10))
                    .accessibilityLabel("Timer length")
                    .accessibilityHint("Type a length like 10, 1:30 or 1h 5m, then press Return to start")
            }
            .padding(.horizontal, 6).padding(.vertical, 3)
            .background(RoundedRectangle(cornerRadius: 6)
                .stroke(timers.inputError ? Color.orange : Color.white.opacity(0.12), lineWidth: 1))
        }
    }

    // MARK: Stopwatch

    private var stopwatch: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .center, spacing: 8) {
                Text(TimerStore.format(timers.elapsed(at: now), roundingUp: false))
                    .font(.system(size: 24, weight: .light, design: .rounded))
                    .monospacedDigit()
                    .lineLimit(1).minimumScaleFactor(0.6)
                    .accessibilityLabel("Stopwatch, \(TimerStore.spoken(timers.elapsed(at: now)))")
                Spacer(minLength: 0)
                ControlButton(symbol: timers.isStopwatchRunning ? "pause.fill" : "play.fill",
                              label: timers.isStopwatchRunning ? "Stop stopwatch"
                                  : (timers.isStopwatchActive ? "Resume stopwatch" : "Start stopwatch")) {
                    timers.toggleStopwatch()
                }
                // Lap while running; reset once stopped, like the stopwatch on a phone.
                if timers.isStopwatchRunning {
                    ControlButton(symbol: "flag.fill", label: "Lap") { timers.lap() }
                } else {
                    ControlButton(symbol: "arrow.counterclockwise", label: "Reset stopwatch") { timers.resetStopwatch() }
                        .disabled(!timers.isStopwatchActive)
                        .opacity(timers.isStopwatchActive ? 1 : 0.3)
                }
            }
            if timers.laps.isEmpty {
                Text(timers.isStopwatchRunning ? "Tap the flag to record a lap" : "")
                    .font(.system(size: 9)).foregroundStyle(.white.opacity(0.4))
            } else {
                VerticalScroll {
                    VStack(spacing: 2) {
                        ForEach(Array(timers.lapDurations.enumerated()), id: \.offset) { index, length in
                            HStack {
                                Text("Lap \(timers.laps.count - index)").foregroundStyle(.white.opacity(0.55))
                                Spacer()
                                Text(TimerStore.format(length, roundingUp: false)).monospacedDigit()
                            }
                            .font(.system(size: 10, weight: .medium, design: .rounded))
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel("Lap \(timers.laps.count - index), \(TimerStore.spoken(length))")
                        }
                    }
                }
            }
        }
    }
}
