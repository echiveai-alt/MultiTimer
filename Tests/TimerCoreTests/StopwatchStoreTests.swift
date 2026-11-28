import Foundation
import Testing
@testable import TimerCore

@Suite("Stopwatch storage and migration")
struct StopwatchStoreTests {
    private func withStore(_ action: (SessionStore) throws -> Void) throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("StopwatchStoreTests-\(UUID())")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        try action(SessionStore(fileURL: directory.appendingPathComponent("session.json")))
    }

    @Test func runningPausedFinishedAndUndoSurviveDiskRoundTrips() throws {
        try withStore { store in
            let now = Date(timeIntervalSince1970: 1_000_000)
            var engine = TimingEngine()
            try engine.addTimer()
            try engine.addTimer()
            try engine.selectMode(.stopwatch)
            _ = try engine.start(at: now)
            _ = engine.complete(id: engine.session.timers[0].id, at: now.addingTimeInterval(2.125))
            try store.save(engine.session)
            #expect(try store.load() == engine.session)
            engine = try TimingEngine(restoring: #require(try store.load()))
            #expect(engine.reconcile(at: now.addingTimeInterval(100)).isEmpty)
            #expect(engine.session.stopwatch?.totalElapsed(at: now.addingTimeInterval(100)) == 100)
            _ = engine.pause(at: now.addingTimeInterval(100.25))
            try store.save(engine.session)
            engine = try TimingEngine(restoring: #require(try store.load()))
            #expect(engine.session.stopwatch?.totalElapsed(at: now.addingTimeInterval(1000)) == 100.25)
            engine.undoCompletion(at: now.addingTimeInterval(1000))
            #expect(engine.session.phase == .paused)
            #expect(engine.session.activeIndex == 0)
            #expect(engine.session.stopwatch?.tasks.map(\.elapsed) == [100.25, 0])
            _ = engine.complete(id: engine.session.timers[0].id, at: now.addingTimeInterval(1001))
            _ = engine.resume(at: now.addingTimeInterval(1002))
            #expect(engine.complete(id: engine.session.timers[1].id, at: now.addingTimeInterval(1004)) == [.final])
            try store.save(engine.session)
            engine = try TimingEngine(restoring: #require(try store.load()))
            #expect(engine.session.phase == .ended)
            #expect(engine.reconcile(at: now.addingTimeInterval(2000)).isEmpty)
            engine.undoCompletion(at: now.addingTimeInterval(2000))
            #expect(engine.session.phase == .paused)
            #expect(engine.session.stopwatch?.totalElapsed(at: now.addingTimeInterval(2000)) == 102.25)
            try store.save(engine.session)
            #expect(try store.load() == engine.session)
        }
    }

    @Test(arguments: [SessionPhase.ready, .running, .paused, .ended])
    func legacyCountdownLoadsWithoutChangingProgressOrFile(phase: SessionPhase) throws {
        try withStore { store in
            var engine = TimerEngine()
            try engine.addTimer()
            try engine.addTimer()
            let now = Date(timeIntervalSince1970: 1_000_000)
            if phase != .ready {
                _ = try engine.start(at: now)
                _ = engine.complete(id: engine.session.timers[0].id, at: now.addingTimeInterval(2.125))
                if phase == .paused { _ = engine.pause(at: now.addingTimeInterval(5.5)) }
                if phase == .ended { _ = engine.reconcile(at: now.addingTimeInterval(1000)) }
            }
            struct LegacyEnvelope: Encodable { let version = 1; let session: TimerSession }
            let original = try JSONEncoder().encode(LegacyEnvelope(session: engine.session))
            try original.write(to: store.fileURL)
            let loaded = try #require(try store.load())
            #expect(loaded == .countdown(engine.session))
            #expect(try Data(contentsOf: store.fileURL) == original)
            try store.save(loaded)
            let data = try Data(contentsOf: store.fileURL)
            let object = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
            #expect(object["version"] as? Int == 2)
            #expect(try store.load() == loaded)
        }
    }

    @Test func malformedStopwatchBlocksWritesAndArchivesOriginal() throws {
        try withStore { store in
            var state = StopwatchSession(configurations: [TimerItem(title: "Task")])
            state.phase = .running
            struct Envelope: Encodable { let version = 2; let session: TimingSession }
            let original = try JSONEncoder().encode(Envelope(session: .stopwatch(state)))
            try original.write(to: store.fileURL)
            #expect(throws: SessionError.invalidSavedSession) { try store.load() }
            #expect(store.needsRecovery)
            #expect(throws: SessionError.recoveryRequired) { try store.save(.stopwatch(StopwatchSession())) }
            #expect(try Data(contentsOf: store.fileURL) == original)
            let archived = try #require(try store.reset())
            #expect(try Data(contentsOf: archived) == original)
            #expect(!store.needsRecovery)
        }
    }

    @Test func invalidStopwatchSaveLeavesExistingResultsUntouched() throws {
        try withStore { store in
            let state = StopwatchSession(configurations: [TimerItem(title: "Task")])
            try store.save(.stopwatch(state))
            let original = try Data(contentsOf: store.fileURL)
            var invalid = state
            invalid.tasks[0].elapsed = -1
            #expect(throws: SessionError.invalidSavedSession) { try store.save(.stopwatch(invalid)) }
            #expect(try Data(contentsOf: store.fileURL) == original)
            #expect(try store.load() == .stopwatch(state))
        }
    }

    @Test func setupModeAndCountdownDurationsSurviveRelaunch() throws {
        try withStore { store in
            var engine = TimingEngine()
            try engine.addTimer()
            let id = engine.session.timers[0].id
            try engine.updateTimer(id: id, title: "Exercise", duration: 37.5)
            try engine.selectMode(.stopwatch)
            try store.save(engine.session)
            engine = try TimingEngine(restoring: #require(try store.load()))
            #expect(engine.session.mode == .stopwatch)
            try engine.selectMode(.countdown)
            #expect(engine.session.timers[0].duration == 37.5)
            #expect(engine.session.timers[0].id == id)
        }
    }
}
