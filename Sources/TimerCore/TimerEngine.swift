import Foundation

public enum TimerAlert: Equatable, Sendable {
    case transition, final

    /// A delayed callback, wake, or relaunch should never produce a burst of stale sounds.
    public static func coalesced(_ alerts: [Self]) -> Self? {
        if alerts.contains(.final) { return .final }
        return alerts.isEmpty ? nil : .transition
    }
}

/// Pure state machine: the caller supplies time; no UI, clocks, audio, or disk I/O.
public struct TimerEngine: Sendable {
    public static let maximumTimers = 8
    public static let maximumDuration: TimeInterval = 599_999
    public private(set) var session: TimerSession

    public init() { session = TimerSession() }

    public init(restoring session: TimerSession) throws {
        try session.validate()
        self.session = session
    }

    public mutating func addTimer() throws {
        try requireReady()
        guard session.timers.count < Self.maximumTimers else { throw SessionError.timerLimit }
        session.timers.append(TimerItem(title: "Task \(session.timers.count + 1)"))
    }

    public mutating func updateTimer(id: UUID, title: String, duration: TimeInterval) throws {
        try requireReady()
        // Zero is allowed while editing, but never when starting.
        guard duration.isFinite, duration >= 0, duration <= Self.maximumDuration else {
            throw SessionError.invalidDuration
        }
        guard let index = session.timers.firstIndex(where: { $0.id == id }) else { return }
        session.timers[index].title = title
        session.timers[index].duration = duration
    }

    public mutating func removeTimer(id: UUID) throws {
        try requireReady()
        session.timers.removeAll { $0.id == id }
    }

    public mutating func moveTimer(id: UUID, offset: Int) throws {
        try requireReady()
        guard let source = session.timers.firstIndex(where: { $0.id == id }),
              session.timers.indices.contains(source + offset) else { return }
        let timer = session.timers.remove(at: source)
        session.timers.insert(timer, at: source + offset)
    }

    public mutating func start(at now: Date) throws -> [TimerAlert] {
        guard session.phase == .ready else { return [] }
        guard !session.timers.isEmpty else { throw SessionError.noTimers }
        guard session.timers.allSatisfy({ $0.duration > 0 }) else { throw SessionError.invalidDuration }
        for index in session.timers.indices where session.timers[index].title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            session.timers[index].title = "Task \(index + 1)"
        }
        session.phase = .running
        session.activeIndex = 0
        session.deadline = now.addingTimeInterval(session.timers[0].allocatedTime)
        return []
    }

    /// Advance from each original deadline, not the callback time, to avoid accumulating drift.
    public mutating func reconcile(at now: Date) -> [TimerAlert] {
        var alerts: [TimerAlert] = []
        while session.phase == .running,
              let deadline = session.deadline, deadline <= now,
              let index = session.activeIndex {
            session.timers[index].isExpired = true
            if index == session.timers.count - 1 {
                endSession()
                alerts.append(.final)
            } else {
                session.activeIndex = index + 1
                session.deadline = deadline.addingTimeInterval(session.timers[index + 1].allocatedTime)
                alerts.append(.transition)
            }
        }
        return alerts
    }

    public mutating func pause(at now: Date) -> [TimerAlert] {
        let alerts = reconcile(at: now)
        guard session.phase == .running else { return alerts }
        session.pausedRemaining = session.remaining(at: now)
        session.deadline = nil
        session.phase = .paused
        return alerts
    }

    public mutating func resume(at now: Date) -> [TimerAlert] {
        guard session.phase == .paused, let remaining = session.pausedRemaining else { return [] }
        session.deadline = now.addingTimeInterval(remaining)
        session.pausedRemaining = nil
        session.phase = .running
        return []
    }

    public mutating func complete(id: UUID, at now: Date) -> [TimerAlert] {
        // Expiration wins at an exact boundary: an acknowledgment must not skip the next task.
        var alerts = reconcile(at: now)
        guard session.phase != .ready,
              let index = session.timers.firstIndex(where: { $0.id == id }),
              !session.timers[index].isCompleted else { return alerts }
        if session.timers[index].isExpired {
            session.timers[index].isCompleted = true
            return alerts
        }
        guard session.activeIndex == index else { return alerts }
        let unused = session.remaining(at: now)
        session.timers[index].isCompleted = true
        if index == session.timers.count - 1 {
            endSession()
            alerts.append(.final)
        } else {
            let next = index + 1
            session.timers[next].carriedTime += unused
            session.activeIndex = next
            let remaining = session.timers[next].allocatedTime
            if session.phase == .paused {
                session.pausedRemaining = remaining
            } else {
                session.deadline = now.addingTimeInterval(remaining)
            }
        }
        return alerts
    }

    public mutating func reset() { session = TimerSession() }

    private func requireReady() throws {
        guard session.phase == .ready else { throw SessionError.setupLocked }
    }

    private mutating func endSession() {
        session.phase = .ended
        session.activeIndex = nil
        session.deadline = nil
        session.pausedRemaining = nil
    }
}
