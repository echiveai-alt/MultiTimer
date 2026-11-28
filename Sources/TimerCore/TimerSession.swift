import Foundation

public enum SessionPhase: String, Codable, Sendable {
    case ready, running, paused, ended
}

public struct TimerItem: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public var title: String
    public var duration: TimeInterval
    public internal(set) var carriedTime: TimeInterval = 0
    public internal(set) var isCompleted = false
    public internal(set) var isExpired = false

    public init(id: UUID = UUID(), title: String, duration: TimeInterval = 300) {
        self.id = id
        self.title = title
        self.duration = duration
    }

    public var allocatedTime: TimeInterval { duration + carriedTime }
}

public struct TimerSession: Codable, Equatable, Sendable {
    public internal(set) var timers: [TimerItem] = []
    public internal(set) var phase: SessionPhase = .ready
    public internal(set) var activeIndex: Int?
    public internal(set) var deadline: Date?
    public internal(set) var pausedRemaining: TimeInterval?

    public init() {}

    public var activeTimer: TimerItem? {
        guard let activeIndex, timers.indices.contains(activeIndex) else { return nil }
        return timers[activeIndex]
    }

    public var hasUnfinishedEarlierTasks: Bool {
        guard let activeIndex else { return false }
        return timers.prefix(activeIndex).contains { !$0.isCompleted }
    }

    public var unconfirmedCount: Int {
        timers.filter { $0.isExpired && !$0.isCompleted }.count
    }

    public func remaining(at now: Date) -> TimeInterval {
        switch phase {
        case .running: return max(0, deadline?.timeIntervalSince(now) ?? 0)
        case .paused: return max(0, pausedRemaining ?? 0)
        case .ready, .ended: return 0
        }
    }

    public func totalRemaining(at now: Date) -> TimeInterval {
        if phase == .ready { return timers.reduce(0) { $0 + $1.duration } }
        guard let activeIndex else { return 0 }
        return remaining(at: now) + timers.dropFirst(activeIndex + 1).reduce(0) { $0 + $1.allocatedTime }
    }

    /// Validate persisted state before it can reach the engine or UI.
    public func validate() throws {
        guard timers.count <= TimerEngine.maximumTimers,
              Set(timers.map(\.id)).count == timers.count,
              timers.allSatisfy({
                  $0.duration.isFinite && $0.duration >= 0 && $0.duration <= TimerEngine.maximumDuration
                  && $0.carriedTime.isFinite && $0.carriedTime >= 0
                  && $0.carriedTime <= TimerEngine.maximumDuration * Double(TimerEngine.maximumTimers)
              }) else { throw SessionError.invalidSavedSession }

        if phase == .ready {
            guard activeIndex == nil, deadline == nil, pausedRemaining == nil,
                  timers.allSatisfy({ !$0.isCompleted && !$0.isExpired && $0.carriedTime == 0 })
            else { throw SessionError.invalidSavedSession }
            return
        }
        guard !timers.isEmpty, timers.allSatisfy({ $0.duration > 0 })
        else { throw SessionError.invalidSavedSession }

        if phase == .ended {
            guard activeIndex == nil, deadline == nil, pausedRemaining == nil,
                  timers.allSatisfy({ $0.isCompleted || $0.isExpired })
            else { throw SessionError.invalidSavedSession }
            return
        }
        guard let activeIndex, timers.indices.contains(activeIndex),
              !timers[activeIndex].isCompleted, !timers[activeIndex].isExpired,
              timers.prefix(activeIndex).allSatisfy({ $0.isCompleted || $0.isExpired }),
              timers.dropFirst(activeIndex + 1).allSatisfy({
                  !$0.isCompleted && !$0.isExpired && $0.carriedTime == 0
              }) else { throw SessionError.invalidSavedSession }
        switch phase {
        case .running:
            guard let deadline, deadline.timeIntervalSinceReferenceDate.isFinite, pausedRemaining == nil
            else { throw SessionError.invalidSavedSession }
        case .paused:
            guard deadline == nil, let pausedRemaining, pausedRemaining.isFinite,
                  pausedRemaining > 0, pausedRemaining <= timers[activeIndex].allocatedTime
            else { throw SessionError.invalidSavedSession }
        case .ready, .ended: break
        }
    }
}

public enum SessionError: LocalizedError, Equatable {
    case invalidDuration, timerLimit, setupLocked, noTimers, invalidSavedSession, unsupportedVersion
    case recoveryRequired

    public var errorDescription: String? {
        switch self {
        case .invalidDuration: "Each timer needs a duration from 1 second to 9,999 minutes, 59 seconds."
        case .timerLimit: "You can add up to eight timers."
        case .setupLocked: "Timer setup is locked until you reset the session."
        case .noTimers: "Add a timer before starting."
        case .invalidSavedSession: "The saved session could not be read safely. Its original file has been preserved."
        case .unsupportedVersion: "This session was saved by a different version of MultiTimer. Its file has been preserved."
        case .recoveryRequired: "Reset to archive the unreadable saved session and start fresh."
        }
    }
}
