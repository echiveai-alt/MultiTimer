import Foundation
import Testing
@testable import TimerCore

private let stopwatchEpoch = Date(timeIntervalSince1970: 1_000_000)
private func instant(_ seconds: Double) -> Date { stopwatchEpoch.addingTimeInterval(seconds) }
private func stopwatch(_ count: Int = 3) throws -> StopwatchEngine {
    var engine = StopwatchEngine()
    try engine.setConfigurations((0..<count).map { TimerItem(title: "Task \($0 + 1)", duration: 0) })
    return engine
}

@Suite("Sequential stopwatch")
struct StopwatchEngineTests {
    @Test func fractionalHandoffsHaveNoGapsAndTotalsMatch() throws {
        var engine = try stopwatch()
        let ids = engine.session.tasks.map(\.id)
        #expect(try engine.start(at: instant(0)).isEmpty)
        #expect(engine.complete(id: ids[0], at: instant(2.125)) == [.transition])
        #expect(engine.session.tasks[0].elapsed == 2.125)
        #expect(engine.session.intervalStartedAt == instant(2.125))
        #expect(engine.session.elapsed(for: 1, at: instant(10.75)) == 8.625)
        #expect(engine.complete(id: ids[1], at: instant(10.75)) == [.transition])
        #expect(engine.complete(id: ids[2], at: instant(14)) == [.final])
        #expect(engine.session.tasks.map(\.elapsed) == [2.125, 8.625, 3.25])
        #expect(engine.session.cumulativeElapsed(through: 1, at: instant(999)) == 10.75)
        #expect(engine.session.totalElapsed(at: instant(999)) == 14)
        #expect(engine.session.phase == .ended)
        try engine.session.validate()
    }

    @Test func pauseResumeAndRepeatedActionsExcludeOnlyPausedTime() throws {
        var engine = try stopwatch(1)
        _ = try engine.start(at: instant(0))
        _ = try engine.start(at: instant(5))
        _ = engine.pause(at: instant(7.125))
        _ = engine.pause(at: instant(50))
        #expect(engine.session.totalElapsed(at: instant(100)) == 7.125)
        _ = engine.resume(at: instant(100))
        _ = engine.resume(at: instant(110))
        #expect(engine.session.totalElapsed(at: instant(110.25)) == 17.375)
        _ = engine.complete(id: engine.session.tasks[0].id, at: instant(110.25))
        #expect(engine.session.totalElapsed(at: instant(1000)) == 17.375)
        try engine.session.validate()
    }

    @Test func pausedCompletionSelectsNextWithoutStartingIt() throws {
        var engine = try stopwatch(2)
        _ = try engine.start(at: instant(0))
        _ = engine.pause(at: instant(3.25))
        #expect(engine.complete(id: engine.session.tasks[0].id, at: instant(100)) == [.transition])
        #expect(engine.session.phase == .paused)
        #expect(engine.session.activeIndex == 1)
        #expect(engine.session.intervalStartedAt == nil)
        #expect(engine.session.totalElapsed(at: instant(500)) == 3.25)
        _ = engine.resume(at: instant(500))
        #expect(engine.session.totalElapsed(at: instant(501)) == 4.25)
        try engine.session.validate()
    }

    @Test func futureAndDuplicateCompletionsDoNotAdvance() throws {
        var engine = try stopwatch()
        let ids = engine.session.tasks.map(\.id)
        #expect(engine.complete(id: ids[0], at: instant(0)).isEmpty)
        _ = try engine.start(at: instant(0))
        #expect(engine.complete(id: ids[2], at: instant(5)).isEmpty)
        _ = engine.complete(id: ids[0], at: instant(5))
        let state = engine.session
        #expect(engine.complete(id: ids[0], at: instant(10)).isEmpty)
        #expect(engine.session == state)
    }

    @Test func undoRunningHandoffMergesTimeAndPreservesTotal() throws {
        var engine = try stopwatch()
        _ = try engine.start(at: instant(0))
        _ = engine.complete(id: engine.session.tasks[0].id, at: instant(5.5))
        let total = engine.session.totalElapsed(at: instant(8.75))
        engine.undoCompletion(at: instant(8.75))
        #expect(engine.session.activeIndex == 0)
        #expect(!engine.session.tasks[0].isCompleted)
        #expect(engine.session.tasks.map(\.elapsed) == [8.75, 0, 0])
        #expect(engine.session.totalElapsed(at: instant(8.75)) == total)
        #expect(engine.session.totalElapsed(at: instant(10)) == 10)
        #expect(engine.session.undoCompletionIndex == nil)
        let state = engine.session
        engine.undoCompletion(at: instant(20))
        #expect(engine.session == state)
        try engine.session.validate()
    }

    @Test func undoAfterPauseAndResumePreservesOnlyActiveTime() throws {
        var engine = try stopwatch()
        _ = try engine.start(at: instant(0))
        _ = engine.complete(id: engine.session.tasks[0].id, at: instant(2))
        _ = engine.pause(at: instant(5))
        engine.undoCompletion(at: instant(100))
        #expect(engine.session.phase == .paused)
        #expect(engine.session.totalElapsed(at: instant(1000)) == 5)
        _ = engine.resume(at: instant(100))
        _ = engine.complete(id: engine.session.tasks[0].id, at: instant(103))
        _ = engine.pause(at: instant(104))
        _ = engine.resume(at: instant(200))
        engine.undoCompletion(at: instant(202))
        #expect(engine.session.phase == .running)
        #expect(engine.session.tasks[0].elapsed == 11)
        #expect(engine.session.totalElapsed(at: instant(203)) == 12)
        try engine.session.validate()
    }

    @Test func undoPausedHandoffKeepsNextTaskZero() throws {
        var engine = try stopwatch(2)
        _ = try engine.start(at: instant(0))
        _ = engine.pause(at: instant(5))
        _ = engine.complete(id: engine.session.tasks[0].id, at: instant(20))
        engine.undoCompletion(at: instant(100))
        #expect(engine.session.phase == .paused)
        #expect(engine.session.activeIndex == 0)
        #expect(engine.session.tasks.map(\.elapsed) == [5, 0])
        try engine.session.validate()
    }

    @Test func undoFinalReopensPausedAndDoesNotIncludeStoppedTime() throws {
        var engine = try stopwatch(2)
        _ = try engine.start(at: instant(0))
        _ = engine.complete(id: engine.session.tasks[0].id, at: instant(4))
        #expect(engine.complete(id: engine.session.tasks[1].id, at: instant(9)) == [.final])
        #expect(engine.complete(id: engine.session.tasks[1].id, at: instant(20)).isEmpty)
        engine.undoCompletion(at: instant(100))
        #expect(engine.session.phase == .paused)
        #expect(engine.session.activeIndex == 1)
        #expect(engine.session.tasks.map(\.elapsed) == [4, 5])
        #expect(engine.session.totalElapsed(at: instant(200)) == 9)
        _ = engine.resume(at: instant(200))
        #expect(engine.complete(id: engine.session.tasks[1].id, at: instant(202)) == [.final])
        #expect(engine.session.totalElapsed(at: instant(500)) == 11)
        try engine.session.validate()
    }

    @Test func undoOnlyLatestHandoffAndRecompletionWorks() throws {
        var engine = try stopwatch()
        let ids = engine.session.tasks.map(\.id)
        _ = try engine.start(at: instant(0))
        _ = engine.complete(id: ids[0], at: instant(2))
        _ = engine.complete(id: ids[1], at: instant(5))
        engine.undoCompletion(at: instant(7))
        #expect(engine.session.tasks[0].isCompleted)
        #expect(engine.session.tasks.map(\.elapsed) == [2, 5, 0])
        #expect(engine.complete(id: ids[1], at: instant(9)) == [.transition])
        #expect(engine.session.totalElapsed(at: instant(10)) == 10)
        try engine.session.validate()
    }

    @Test func runningAndPausedRestoreIncludeAwayTimeCorrectly() throws {
        var engine = try stopwatch(1)
        _ = try engine.start(at: instant(0))
        engine = try StopwatchEngine(restoring: engine.session)
        #expect(engine.session.totalElapsed(at: instant(86_400)) == 86_400)
        _ = engine.pause(at: instant(86_400.125))
        engine = try StopwatchEngine(restoring: engine.session)
        #expect(engine.session.totalElapsed(at: instant(172_800)) == 86_400.125)
    }

    @Test func readyValidationStartAndRunAgain() throws {
        var empty = StopwatchEngine()
        #expect(throws: SessionError.noTimers) { try empty.start(at: instant(0)) }
        var engine = try stopwatch(1)
        try engine.setConfigurations([TimerItem(title: " ", duration: 42)])
        _ = try engine.start(at: instant(0))
        #expect(engine.session.tasks[0].title == "Task 1")
        #expect(throws: SessionError.setupLocked) { try engine.setConfigurations([]) }
        _ = engine.complete(id: engine.session.tasks[0].id, at: instant(2))
        let id = engine.session.tasks[0].id
        engine.runAgain()
        #expect(engine.session.phase == .ready)
        #expect(engine.session.tasks[0].id == id)
        #expect(engine.session.tasks[0].duration == 42)
        #expect(engine.session.tasks[0].elapsed == 0)
        #expect(!engine.session.tasks[0].isCompleted)
        #expect(engine.session.undoCompletionIndex == nil)
        try engine.session.validate()
    }

    @Test func malformedStateCannotBeRestored() throws {
        var engine = try stopwatch(2)
        var state = engine.session
        state.tasks[0].elapsed = -1
        #expect(throws: SessionError.invalidSavedSession) { try StopwatchEngine(restoring: state) }
        state = engine.session
        state.tasks.append(state.tasks[0])
        #expect(throws: SessionError.invalidSavedSession) { try state.validate() }
        state = engine.session
        state.intervalStartedAt = instant(0)
        #expect(throws: SessionError.invalidSavedSession) { try state.validate() }
        _ = try engine.start(at: instant(0))
        state = engine.session
        state.undoCompletionIndex = 1
        #expect(throws: SessionError.invalidSavedSession) { try state.validate() }
        state = engine.session
        state.tasks[1].elapsed = 1
        #expect(throws: SessionError.invalidSavedSession) { try state.validate() }
        state = engine.session
        state.intervalStartedAt = Date(timeIntervalSinceReferenceDate: .infinity)
        #expect(throws: SessionError.invalidSavedSession) { try state.validate() }
    }

    @Test func modeSwitchingPreservesSetupAndLocksAfterStart() throws {
        var engine = TimingEngine()
        try engine.addTimer()
        let id = engine.session.timers[0].id
        try engine.updateTimer(id: id, title: "Exercise", duration: 12.5)
        try engine.selectMode(.stopwatch)
        try engine.addTimer()
        try engine.moveTimer(id: id, offset: 1)
        try engine.selectMode(.countdown)
        #expect(engine.session.timers[1].id == id)
        #expect(engine.session.timers[1].duration == 12.5)
        try engine.selectMode(.stopwatch)
        try engine.updateTimer(id: id, title: "Exercise", duration: 0)
        _ = try engine.start(at: instant(0))
        #expect(throws: SessionError.setupLocked) { try engine.selectMode(.countdown) }
        #expect(throws: SessionError.setupLocked) { try engine.addTimer() }
        #expect(engine.reconcile(at: instant(1000)).isEmpty)
        #expect(engine.session.activeIndex == 0)
        engine.reset()
        #expect(engine.session == .countdown(TimerSession()))
    }
}
