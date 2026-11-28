import Foundation

public enum TimingMode: String, Codable, CaseIterable, Sendable {
    case countdown, stopwatch

    public var title: String { self == .countdown ? "Countdown" : "Stopwatch" }
}

public enum TimingSession: Codable, Equatable, Sendable {
    case countdown(TimerSession)
    case stopwatch(StopwatchSession)

    public var mode: TimingMode {
        switch self { case .countdown: .countdown; case .stopwatch: .stopwatch }
    }
    public var phase: SessionPhase {
        switch self { case .countdown(let s): s.phase; case .stopwatch(let s): s.phase }
    }
    public var timers: [TimerItem] {
        switch self { case .countdown(let s): s.timers; case .stopwatch(let s): s.tasks.map(\.configuration) }
    }
    public var activeIndex: Int? {
        switch self { case .countdown(let s): s.activeIndex; case .stopwatch(let s): s.activeIndex }
    }
    public var activeTimer: TimerItem? {
        guard let activeIndex, timers.indices.contains(activeIndex) else { return nil }
        return timers[activeIndex]
    }
    public var stopwatch: StopwatchSession? {
        guard case .stopwatch(let session) = self else { return nil }
        return session
    }
    public var hasUnfinishedEarlierTasks: Bool {
        guard case .countdown(let session) = self else { return false }
        return session.hasUnfinishedEarlierTasks
    }
    public var unconfirmedCount: Int {
        guard case .countdown(let session) = self else { return 0 }
        return session.unconfirmedCount
    }
    public func remaining(at now: Date) -> TimeInterval {
        guard case .countdown(let session) = self else { return 0 }
        return session.remaining(at: now)
    }
    public func totalRemaining(at now: Date) -> TimeInterval {
        guard case .countdown(let session) = self else { return 0 }
        return session.totalRemaining(at: now)
    }
    public func validate() throws {
        switch self { case .countdown(let s): try s.validate(); case .stopwatch(let s): try s.validate() }
    }
}

/// Routes common app actions while keeping the two timing engines independent.
public struct TimingEngine: Sendable {
    private var countdown = TimerEngine()
    private var stopwatch = StopwatchEngine()
    public private(set) var mode: TimingMode = .countdown
    public var session: TimingSession {
        mode == .countdown ? .countdown(countdown.session) : .stopwatch(stopwatch.session)
    }
    public init() {}
    public init(restoring session: TimingSession) throws {
        mode = session.mode
        switch session {
        case .countdown(let state): countdown = try TimerEngine(restoring: state)
        case .stopwatch(let state): stopwatch = try StopwatchEngine(restoring: state)
        }
    }

    public mutating func selectMode(_ mode: TimingMode) throws {
        guard session.phase == .ready else { throw SessionError.setupLocked }
        guard mode != self.mode else { return }
        let configurations = session.timers
        if mode == .stopwatch {
            try stopwatch.setConfigurations(configurations)
        } else {
            var state = TimerSession()
            state.timers = configurations
            countdown = try TimerEngine(restoring: state)
        }
        self.mode = mode
    }

    /// Setup always uses the countdown engine's existing validation and ordering rules.
    private mutating func edit(_ action: (inout TimerEngine) throws -> Void) throws {
        guard session.phase == .ready else { throw SessionError.setupLocked }
        if mode == .countdown { try action(&countdown) }
        else {
            var state = TimerSession()
            state.timers = session.timers
            var setup = try TimerEngine(restoring: state)
            try action(&setup)
            try stopwatch.setConfigurations(setup.session.timers)
        }
    }
    public mutating func addTimer() throws { try edit { try $0.addTimer() } }
    public mutating func removeTimer(id: UUID) throws { try edit { try $0.removeTimer(id: id) } }
    public mutating func moveTimer(id: UUID, offset: Int) throws { try edit { try $0.moveTimer(id: id, offset: offset) } }
    public mutating func updateTimer(id: UUID, title: String, duration: TimeInterval) throws {
        try edit { try $0.updateTimer(id: id, title: title, duration: duration) }
    }
    public mutating func start(at now: Date) throws -> [TimerAlert] {
        if mode == .countdown { return try countdown.start(at: now) }
        return try stopwatch.start(at: now)
    }
    public mutating func pause(at now: Date) -> [TimerAlert] {
        if mode == .countdown { return countdown.pause(at: now) }
        return stopwatch.pause(at: now)
    }
    public mutating func resume(at now: Date) -> [TimerAlert] {
        if mode == .countdown { return countdown.resume(at: now) }
        return stopwatch.resume(at: now)
    }
    public mutating func complete(id: UUID, at now: Date) -> [TimerAlert] {
        if mode == .countdown { return countdown.complete(id: id, at: now) }
        return stopwatch.complete(id: id, at: now)
    }
    public mutating func reconcile(at now: Date) -> [TimerAlert] {
        mode == .countdown ? countdown.reconcile(at: now) : []
    }
    public mutating func undoCompletion(at now: Date) {
        if mode == .stopwatch { stopwatch.undoCompletion(at: now) }
    }
    public mutating func runAgain() {
        if mode == .stopwatch { stopwatch.runAgain() }
    }
    public mutating func reset() { self = TimingEngine() }
}
