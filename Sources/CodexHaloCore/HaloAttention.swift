import Foundation

/// What happened in the job that sent the halo.
/// A request without `event` is a completion, as before events existed.
public enum HaloEventKind: String, Equatable, Sendable {
    case progress
    case completed
    case inputNeeded = "input_needed"
    case failed

    public init(query: String?) {
        self = query.flatMap(Self.init(rawValue:)) ?? .completed
    }

    /// Waiting on input or a failure costs time; a completion can wait.
    public var isUrgent: Bool { self == .inputNeeded || self == .failed }

    /// Status mark at the front of a card label.
    public var mark: String {
        switch self {
        case .failed: "🔴"
        case .inputNeeded: "🟠"
        case .completed: "🟢"
        case .progress: "🔵"
        }
    }
}

/// The user's state when a halo arrives.
public struct HaloActivity: Equatable, Sendable {
    public var screenLocked = false
    /// The target application is frontmost, so the user already looks at it.
    public var targetFrontmost = false
    public var secondsSinceKeyDown: TimeInterval = .infinity
    public var secondsSinceInput: TimeInterval = 0
    /// A call or meeting holds the microphone.
    public var microphoneInUse = false
    public var muted = false
    public var secondsSinceCompletionSound: TimeInterval = .infinity

    public init() {}
}

public enum HaloDecision: Equatable, Sendable {
    case drop
    case deferred
    case show(sound: Bool)
}

public enum HaloAttention {
    public static let typingPause: TimeInterval = 5
    public static let awayAfter: TimeInterval = 300
    public static let completionGroup: TimeInterval = 30
    public static let blockerReminder: TimeInterval = 300

    /// Decides whether a halo interrupts now, waits, or never shows.
    /// Suppression never drops urgent work; it only mutes or delays it.
    ///
    ///     var a = HaloActivity(); a.targetFrontmost = true
    ///     decide(.completed, a) == .drop
    ///     decide(.failed, a) == .show(sound: true)
    public static func decide(_ kind: HaloEventKind, _ activity: HaloActivity) -> HaloDecision {
        if kind == .progress { return .drop }
        if activity.screenLocked { return .deferred }
        if !kind.isUrgent {
            if activity.targetFrontmost { return .drop }
            if activity.secondsSinceKeyDown < typingPause { return .deferred }
        }
        let quiet = activity.muted
            || activity.microphoneInUse
            || activity.secondsSinceInput >= awayAfter
            || (!kind.isUrgent && activity.secondsSinceCompletionSound < completionGroup)
        return .show(sound: !quiet)
    }
}
