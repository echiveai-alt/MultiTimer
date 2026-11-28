import Foundation

public struct StopwatchItem: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public var title: String
    /// Kept when switching modes, but unused for stopwatch timing.
    public var duration: TimeInterval
    public internal(set) var elapsed: TimeInterval = 0
    public internal(set) var isCompleted = false

    public init(configuration: TimerItem) {
        id = configuration.id
        title = configuration.title
        duration = configuration.duration
    }

    public var configuration: TimerItem {
        var item = TimerItem(id: id, title: title, duration: duration)
        item.isCompleted = isCompleted
        return item
    }
}

public struct StopwatchSession: Codable, Equatable, Sendable {
    public internal(set) var tasks: [StopwatchItem] = []
    public internal(set) var phase: SessionPhase = .ready
    public internal(set) var activeIndex: Int?
    public internal(set) var intervalStartedAt: Date?
    public internal(set) var undoCompletionIndex: Int?

    public init(configurations: [TimerItem] = []) {
        tasks = configurations.map(StopwatchItem.init)
    }

    public func elapsed(for index: Int, at now: Date) -> TimeInterval {
        guard tasks.indices.contains(index) else { return 0 }
        let interval = phase == .running && activeIndex == index
            ? max(0, now.timeIntervalSince(intervalStartedAt ?? now)) : 0
        return tasks[index].elapsed + interval
    }

    public func totalElapsed(at now: Date) -> TimeInterval {
        tasks.indices.reduce(0) { $0 + elapsed(for: $1, at: now) }
    }

    public func cumulativeElapsed(through index: Int, at now: Date) -> TimeInterval {
        tasks.indices.filter { $0 <= index }.reduce(0) { $0 + elapsed(for: $1, at: now) }
    }

    public func validate() throws {
        guard tasks.count <= TimerEngine.maximumTimers,
              Set(tasks.map(\.id)).count == tasks.count,
              tasks.allSatisfy({ $0.duration.isFinite && $0.duration >= 0 && $0.duration <= TimerEngine.maximumDuration
                  && $0.elapsed.isFinite && $0.elapsed >= 0 }),
              tasks.reduce(0, { $0 + $1.elapsed }).isFinite
        else { throw SessionError.invalidSavedSession }
        if let intervalStartedAt, !intervalStartedAt.timeIntervalSinceReferenceDate.isFinite {
            throw SessionError.invalidSavedSession
        }
        switch phase {
        case .ready:
            guard activeIndex == nil, intervalStartedAt == nil, undoCompletionIndex == nil,
                  tasks.allSatisfy({ !$0.isCompleted && $0.elapsed == 0 })
            else { throw SessionError.invalidSavedSession }
        case .running, .paused:
            guard let activeIndex, tasks.indices.contains(activeIndex),
                  !tasks[activeIndex].isCompleted,
                  tasks.prefix(activeIndex).allSatisfy(\.isCompleted),
                  tasks.dropFirst(activeIndex + 1).allSatisfy({ !$0.isCompleted && $0.elapsed == 0 }),
                  (phase == .running) == (intervalStartedAt != nil)
            else { throw SessionError.invalidSavedSession }
        case .ended:
            guard !tasks.isEmpty, activeIndex == nil, intervalStartedAt == nil,
                  tasks.allSatisfy(\.isCompleted)
            else { throw SessionError.invalidSavedSession }
        }
        if let undoCompletionIndex {
            guard tasks.indices.contains(undoCompletionIndex), tasks[undoCompletionIndex].isCompleted,
                  undoCompletionIndex == (phase == .ended ? tasks.count - 1 : (activeIndex ?? 0) - 1)
            else { throw SessionError.invalidSavedSession }
        }
    }
}

/// Deterministic stopwatch: each transition uses one caller-supplied timestamp.
public struct StopwatchEngine: Sendable {
    public private(set) var session: StopwatchSession

    public init() { session = StopwatchSession() }
    public init(restoring session: StopwatchSession) throws {
        try session.validate()
        self.session = session
    }

    public mutating func setConfigurations(_ configurations: [TimerItem]) throws {
        guard session.phase == .ready else { throw SessionError.setupLocked }
        let replacement = StopwatchSession(configurations: configurations)
        try replacement.validate()
        session = replacement
    }

    public mutating func start(at now: Date) throws -> [TimerAlert] {
        guard session.phase == .ready else { return [] }
        guard !session.tasks.isEmpty else { throw SessionError.noTimers }
        for index in session.tasks.indices where session.tasks[index].title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            session.tasks[index].title = "Task \(index + 1)"
        }
        session.phase = .running
        session.activeIndex = 0
        session.intervalStartedAt = now
        return []
    }

    public mutating func pause(at now: Date) -> [TimerAlert] {
        guard session.phase == .running else { return [] }
        settle(at: now)
        session.phase = .paused
        return []
    }

    public mutating func resume(at now: Date) -> [TimerAlert] {
        guard session.phase == .paused else { return [] }
        session.phase = .running
        session.intervalStartedAt = now
        return []
    }

    public mutating func complete(id: UUID, at now: Date) -> [TimerAlert] {
        guard session.phase == .running || session.phase == .paused,
              let index = session.activeIndex, session.tasks[index].id == id else { return [] }
        settle(at: now)
        session.tasks[index].isCompleted = true
        session.undoCompletionIndex = index
        if index == session.tasks.count - 1 {
            session.phase = .ended
            session.activeIndex = nil
            return [.final]
        }
        session.activeIndex = index + 1
        if session.phase == .running { session.intervalStartedAt = now }
        return [.transition]
    }

    public mutating func undoCompletion(at now: Date) {
        guard let previous = session.undoCompletionIndex else { return }
        if session.phase == .ended {
            session.phase = .paused
        } else if let current = session.activeIndex {
            settle(at: now)
            session.tasks[previous].elapsed += session.tasks[current].elapsed
            session.tasks[current].elapsed = 0
        }
        session.tasks[previous].isCompleted = false
        session.activeIndex = previous
        session.undoCompletionIndex = nil
        if session.phase == .running { session.intervalStartedAt = now }
    }

    public mutating func runAgain() {
        guard session.phase == .ended else { return }
        session = StopwatchSession(configurations: session.tasks.map(\.configuration))
    }

    private mutating func settle(at now: Date) {
        guard let index = session.activeIndex else { return }
        session.tasks[index].elapsed = session.elapsed(for: index, at: now)
        session.intervalStartedAt = nil
    }
}
