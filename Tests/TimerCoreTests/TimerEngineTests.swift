import Foundation
import Testing
@testable import TimerCore

private let epoch = Date(timeIntervalSince1970: 1_000_000)
private func time(_ offset: Double) -> Date { epoch.addingTimeInterval(offset) }

private func configured(_ durations: [Double]) throws -> TimerEngine {
    var engine = TimerEngine()
    for (index, duration) in durations.enumerated() {
        try engine.addTimer()
        try engine.updateTimer(id: engine.session.timers[index].id, title: "Task \(index + 1)", duration: duration)
    }
    return engine
}

@Suite("Timer state machine")
struct TimerEngineTests {
    @Test func defaultsAndLimit() throws {
        var engine = TimerEngine()
        for _ in 0..<8 { try engine.addTimer() }
        #expect(engine.session.timers.count == 8)
        #expect(engine.session.timers.allSatisfy { $0.duration == 300 })
        #expect(throws: SessionError.timerLimit) { try engine.addTimer() }
        #expect(engine.session.timers.count == 8)
    }

    @Test func rejectEmptyAndInvalidDurations() throws {
        var engine = TimerEngine()
        #expect(throws: SessionError.noTimers) { try engine.start(at: epoch) }
        try engine.addTimer()
        let id = engine.session.timers[0].id
        for value in [-1.0, .infinity, .nan, TimerEngine.maximumDuration + 1] {
            #expect(throws: SessionError.invalidDuration) {
                try engine.updateTimer(id: id, title: "Test", duration: value)
            }
        }
        try engine.updateTimer(id: id, title: " ", duration: 0)
        #expect(throws: SessionError.invalidDuration) { try engine.start(at: epoch) }
        try engine.updateTimer(id: id, title: " ", duration: 1)
        _ = try engine.start(at: epoch)
        #expect(engine.session.timers[0].title == "Task 1")
    }

    @Test func setupChangesAndLock() throws {
        var engine = try configured([10, 20, 30])
        let first = engine.session.timers[0].id
        try engine.moveTimer(id: first, offset: 1)
        #expect(engine.session.timers.map(\.duration) == [20, 10, 30])
        try engine.removeTimer(id: first)
        #expect(engine.session.timers.map(\.duration) == [20, 30])
        _ = try engine.start(at: epoch)
        let snapshot = engine.session
        #expect(throws: SessionError.setupLocked) { try engine.addTimer() }
        #expect(throws: SessionError.setupLocked) { try engine.removeTimer(id: first) }
        #expect(throws: SessionError.setupLocked) { try engine.moveTimer(id: first, offset: 1) }
        #expect(throws: SessionError.setupLocked) { try engine.updateTimer(id: first, title: "Changed", duration: 5) }
        #expect(engine.session == snapshot)
    }

    @Test func singleTimerEndsExactlyOnce() throws {
        var engine = try configured([10])
        _ = try engine.start(at: epoch)
        #expect(engine.reconcile(at: time(9.99)).isEmpty)
        #expect(engine.reconcile(at: time(10)) == [.final])
        #expect(engine.session.phase == .ended)
        #expect(engine.session.timers[0].isExpired)
        #expect(!engine.session.timers[0].isCompleted)
        #expect(engine.reconcile(at: time(1000)).isEmpty)
        #expect(engine.complete(id: engine.session.timers[0].id, at: time(1001)).isEmpty)
        #expect(engine.session.timers[0].isCompleted)
        try engine.session.validate()
    }

    @Test func automaticHandoffDoesNotAcknowledgeTask() throws {
        var engine = try configured([10, 20])
        _ = try engine.start(at: epoch)
        #expect(engine.reconcile(at: time(12)) == [.transition])
        #expect(engine.session.activeIndex == 1)
        #expect(engine.session.remaining(at: time(12)) == 18)
        #expect(engine.session.hasUnfinishedEarlierTasks)
        _ = engine.complete(id: engine.session.timers[0].id, at: time(15))
        #expect(!engine.session.hasUnfinishedEarlierTasks)
        #expect(engine.session.remaining(at: time(15)) == 15)
    }

    @Test func everyEarlierTaskMustBeAcknowledged() throws {
        var engine = try configured([10, 10, 10, 20])
        _ = try engine.start(at: epoch)
        #expect(engine.reconcile(at: time(31)) == [.transition, .transition, .transition])
        _ = engine.complete(id: engine.session.timers[2].id, at: time(31))
        _ = engine.complete(id: engine.session.timers[0].id, at: time(31))
        #expect(engine.session.hasUnfinishedEarlierTasks)
        _ = engine.complete(id: engine.session.timers[1].id, at: time(31))
        #expect(!engine.session.hasUnfinishedEarlierTasks)
        #expect(engine.session.remaining(at: time(31)) == 19)
    }

    @Test func earlyCompletionTransfersTime() throws {
        var engine = try configured([300, 300])
        _ = try engine.start(at: epoch)
        #expect(engine.complete(id: engine.session.timers[0].id, at: time(180)).isEmpty)
        #expect(engine.session.timers[0].isCompleted)
        #expect(!engine.session.timers[0].isExpired)
        #expect(engine.session.timers[1].carriedTime == 120)
        #expect(engine.session.remaining(at: time(180)) == 420)
        #expect(engine.session.deadline == time(600))
    }

    @Test func cascadingCarryPreservesTotalDeadline() throws {
        var engine = try configured([60, 120, 180, 240, 300, 360, 420, 480])
        _ = try engine.start(at: epoch)
        let originalTotal = engine.session.totalRemaining(at: epoch)
        for index in 0..<7 {
            let now = time(Double(index + 1) * 3.25)
            _ = engine.complete(id: engine.session.timers[index].id, at: now)
            #expect(engine.session.totalRemaining(at: now) + now.timeIntervalSince(epoch) == originalTotal)
            try engine.session.validate()
        }
        #expect(engine.session.deadline == time(originalTotal))
        #expect(engine.reconcile(at: time(originalTotal)) == [.final])
    }

    @Test func pauseAndResumeShiftDeadlineOnlyByPausedTime() throws {
        var engine = try configured([20, 30])
        _ = try engine.start(at: epoch)
        _ = engine.pause(at: time(7.5))
        #expect(engine.session.phase == .paused)
        #expect(engine.session.remaining(at: time(1000)) == 12.5)
        #expect(engine.reconcile(at: time(1000)).isEmpty)
        _ = engine.resume(at: time(1000))
        #expect(engine.session.deadline == time(1012.5))
        #expect(engine.reconcile(at: time(1012.5)) == [.transition])
        #expect(engine.session.deadline == time(1042.5))
    }

    @Test func completionWhilePausedCarriesAndStaysPaused() throws {
        var engine = try configured([20, 30])
        _ = try engine.start(at: epoch)
        _ = engine.pause(at: time(8))
        _ = engine.complete(id: engine.session.timers[0].id, at: time(500))
        #expect(engine.session.phase == .paused)
        #expect(engine.session.activeIndex == 1)
        #expect(engine.session.pausedRemaining == 42)
        #expect(engine.session.deadline == nil)
        try engine.session.validate()
        _ = engine.resume(at: time(600))
        #expect(engine.session.deadline == time(642))
    }

    @Test func boundaryClickAcknowledgesWithoutSkipping() throws {
        var engine = try configured([10, 20, 30])
        _ = try engine.start(at: epoch)
        let first = engine.session.timers[0].id
        #expect(engine.complete(id: first, at: time(10)) == [.transition])
        #expect(engine.session.activeIndex == 1)
        #expect(engine.session.timers[0].isCompleted)
        #expect(engine.session.timers[1].carriedTime == 0)
        #expect(engine.complete(id: first, at: time(10)).isEmpty)
        #expect(engine.session.activeIndex == 1)
    }

    @Test func lateClickReconcilesBeforeAcknowledging() throws {
        var engine = try configured([10, 10, 10])
        _ = try engine.start(at: epoch)
        #expect(engine.complete(id: engine.session.timers[0].id, at: time(22)) == [.transition, .transition])
        #expect(engine.session.activeIndex == 2)
        #expect(engine.session.remaining(at: time(22)) == 8)
        #expect(engine.session.hasUnfinishedEarlierTasks)
    }

    @Test func futureAndRepeatedCompletionAreIgnored() throws {
        var engine = try configured([10, 20, 30])
        let ids = engine.session.timers.map(\.id)
        #expect(engine.complete(id: ids[0], at: epoch).isEmpty)
        #expect(!engine.session.timers[0].isCompleted)
        _ = try engine.start(at: epoch)
        _ = engine.complete(id: ids[2], at: time(2))
        #expect(!engine.session.timers[2].isCompleted)
        _ = engine.complete(id: ids[0], at: time(2))
        let snapshot = engine.session
        _ = engine.complete(id: ids[0], at: time(2))
        #expect(engine.session == snapshot)
    }

    @Test func earlyFinalCompletionAlertsOnceEvenWhenPaused() throws {
        var engine = try configured([100])
        _ = try engine.start(at: epoch)
        _ = engine.pause(at: time(1))
        let id = engine.session.timers[0].id
        #expect(engine.complete(id: id, at: time(2)) == [.final])
        #expect(engine.session.phase == .ended)
        #expect(engine.complete(id: id, at: time(3)).isEmpty)
        #expect(engine.resume(at: time(4)).isEmpty)
        #expect(try engine.start(at: time(5)).isEmpty)
        try engine.session.validate()
    }

    @Test func pauseAtExpirationPausesTheNextTimer() throws {
        var engine = try configured([10, 20])
        _ = try engine.start(at: epoch)
        #expect(engine.pause(at: time(11)) == [.transition])
        #expect(engine.session.phase == .paused)
        #expect(engine.session.pausedRemaining == 19)
    }

    @Test func catchUpEightTimersAndCoalesceAlerts() throws {
        var engine = try configured(Array(repeating: 10, count: 8))
        _ = try engine.start(at: epoch)
        let restored = try TimerEngine(restoring: engine.session)
        engine = restored
        let alerts = engine.reconcile(at: time(100_000))
        #expect(alerts == Array(repeating: TimerAlert.transition, count: 7) + [.final])
        #expect(TimerAlert.coalesced(alerts) == .final)
        #expect(TimerAlert.coalesced([.transition, .transition]) == .transition)
        #expect(TimerAlert.coalesced([]) == nil)
        #expect(engine.session.timers.allSatisfy { $0.isExpired && !$0.isCompleted })
        engine = try TimerEngine(restoring: engine.session)
        #expect(engine.reconcile(at: time(100_001)).isEmpty)
    }

    @Test func resetClearsAllTimingAndCompletionState() throws {
        var engine = try configured([20, 30])
        _ = try engine.start(at: epoch)
        _ = engine.complete(id: engine.session.timers[0].id, at: time(3))
        _ = engine.pause(at: time(4))
        engine.reset()
        #expect(engine.session == TimerSession())
        #expect(engine.reconcile(at: time(1000)).isEmpty)
        try engine.addTimer()
        #expect(engine.session.timers[0].duration == 300)
    }

    @Test func repeatedStartAndPauseDoNotResetTime() throws {
        var engine = try configured([20])
        _ = try engine.start(at: epoch)
        _ = try engine.start(at: time(5))
        #expect(engine.session.deadline == time(20))
        _ = engine.pause(at: time(7))
        _ = engine.pause(at: time(100))
        #expect(engine.session.pausedRemaining == 13)
    }
}
