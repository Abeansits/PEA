import Foundation

/// How long a keep-awake session runs. Minutes are 1...1,440.
public enum WakeLength: Hashable, Sendable {
    case minutes(Int)
    case indefinite

    public static let minimumMinutes = 1
    public static let maximumMinutes = 1440
    /// What the shortcut starts until Settings picks another length.
    public static let standard: WakeLength = .minutes(120)
    /// The lengths Settings offers as the default. Each has its own menu item.
    public static let defaultChoices: [WakeLength] = WakePreset.all.map(\.length) + [.indefinite]

    public static func from(minutes value: Int) -> WakeLength? {
        guard (minimumMinutes...maximumMinutes).contains(value) else { return nil }
        return .minutes(value)
    }

    /// A whole number of minutes, after trimming whitespace. Anything else is nil.
    public static func parse(_ text: String) -> WakeLength? {
        guard let value = Int(text.trimmingCharacters(in: .whitespacesAndNewlines)) else { return nil }
        return from(minutes: value)
    }

    /// `120`, or `indefinite`. Saved in preferences, so don't change the format.
    public var token: String {
        switch self {
        case .minutes(let minutes): String(minutes)
        case .indefinite: "indefinite"
        }
    }

    public static func from(token: String) -> WakeLength? {
        token == WakeLength.indefinite.token ? .indefinite : parse(token)
    }

    /// The saved default. Missing, or not one of the choices, means `standard`.
    public static func savedDefault(token: String?) -> WakeLength {
        guard let length = token.flatMap(from(token:)), defaultChoices.contains(length) else { return standard }
        return length
    }

    public var duration: TimeInterval? {
        switch self {
        case .minutes(let minutes): TimeInterval(minutes * 60)
        case .indefinite: nil
        }
    }
}

public struct WakePreset: Equatable, Sendable {
    public var title: String
    public var minutes: Int

    public static let all: [WakePreset] = [
        WakePreset(title: "15 Minutes", minutes: 15),
        WakePreset(title: "30 Minutes", minutes: 30),
        WakePreset(title: "1 Hour", minutes: 60),
        WakePreset(title: "2 Hours", minutes: 120),
    ]

    public var length: WakeLength { .minutes(minutes) }
}

/// One keep-awake session. Time is passed in so tests don't sleep.
public struct WakeSession: Equatable, Sendable {
    public var startedAt: Date
    public var length: WakeLength
    public var keepsScreenOn: Bool

    public init(startedAt: Date, length: WakeLength, keepsScreenOn: Bool) {
        self.startedAt = startedAt
        self.length = length
        self.keepsScreenOn = keepsScreenOn
    }

    public func endsAt() -> Date? {
        guard let duration = length.duration else { return nil }
        return startedAt.addingTimeInterval(duration)
    }

    /// Nil when the session has no end. Negative once `now` is past the end.
    public func remaining(at now: Date) -> TimeInterval? {
        guard let end = endsAt() else { return nil }
        return end.timeIntervalSince(now)
    }

    public func isActive(at now: Date) -> Bool {
        guard let remaining = remaining(at: now) else { return true }
        return remaining > 0
    }

    /// Seconds for the kernel timeout. Nil when the session doesn't end.
    /// Zero when it has already ended.
    public func assertionTimeout(at now: Date) -> TimeInterval? {
        guard let remaining = remaining(at: now) else { return nil }
        return remaining > 0 ? remaining : 0
    }
}

public enum WakeLabel {
    /// `42m`, `1h`, `1h 5m`, `< 1m`, or `On` when there is no end.
    public static func short(remaining: TimeInterval?) -> String {
        guard let remaining else { return "On" }
        if remaining < 60 { return "< 1m" }
        let minutes = Int(remaining / 60)
        let hours = minutes / 60
        let mins = minutes % 60
        if hours == 0 { return "\(mins)m" }
        if mins == 0 { return "\(hours)h" }
        return "\(hours)h \(mins)m"
    }

    /// Clipboard's title already has its leading space, or is empty.
    /// The suffix is `42m` or `On`, or empty when nothing is running.
    public static func statusItemTitle(clipboardTitle: String, suffix: String) -> String {
        if suffix.isEmpty { return clipboardTitle }
        if clipboardTitle.isEmpty { return " " + suffix }
        return clipboardTitle + " · " + suffix
    }
}

public enum PowerSource: Equatable, Sendable {
    case ac
    /// `percent` is nil when the machine is on battery but the level couldn't be read.
    case battery(percent: Int?)
    case unknown
}

public enum PowerPercent {
    /// Round half up, clamped to 0...100. Nil when the reading is unusable.
    public static func percent(current: Int, max: Int) -> Int? {
        guard current >= 0, max > 0 else { return nil }
        let value = Int((Int64(current) * 100 + Int64(max) / 2) / Int64(max))
        return min(100, value)
    }
}

public enum SessionEndReason: Equatable, Sendable {
    case lowBattery
    case unplugged
}

public enum PowerGuard {
    public static let lowBatteryPercent = 20

    /// Whether an active session should end.
    /// Unplug counts only when `previous` was AC and `current` is battery.
    /// A nil `previous` (the sample taken as a session starts) never counts as an unplug,
    /// so a session can start on battery.
    public static func endReason(
        previous: PowerSource?,
        current: PowerSource,
        stopOnLowBattery: Bool,
        stopOnUnplug: Bool,
        lowBatteryPercent: Int = lowBatteryPercent
    ) -> SessionEndReason? {
        if stopOnUnplug, previous == .ac, case .battery = current {
            return .unplugged
        }
        if stopOnLowBattery, case .battery(let percent?) = current, percent <= lowBatteryPercent {
            return .lowBattery
        }
        return nil
    }
}
