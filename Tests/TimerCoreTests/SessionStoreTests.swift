import Foundation
import Testing
@testable import TimerCore

@Suite("Local persistence")
struct SessionStoreTests {
    private func temporaryDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("MultiTimerTests-\(UUID())")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    @Test func missingSessionStartsEmpty() throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = SessionStore(fileURL: directory.appendingPathComponent("session.json"))
        #expect(try loadCountdown(store) == nil)
        #expect(!store.needsRecovery)
    }

    @Test func roundTripRunningAndPausedWithCarry() throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = SessionStore(fileURL: directory.appendingPathComponent("session.json"))
        var engine = TimerEngine()
        try engine.addTimer()
        try engine.addTimer()
        let now = Date(timeIntervalSince1970: 100_000)
        _ = try engine.start(at: now)
        _ = engine.complete(id: engine.session.timers[0].id, at: now.addingTimeInterval(0.125))
        try store.save(engine.session)
        #expect(try loadCountdown(store) == engine.session)
        var restored = try TimerEngine(restoring: #require(try loadCountdown(store)))
        #expect(restored.session.remaining(at: now.addingTimeInterval(100)) == 500)
        _ = restored.pause(at: now.addingTimeInterval(100))
        try store.save(restored.session)
        let paused = try #require(try loadCountdown(store))
        #expect(paused.remaining(at: now.addingTimeInterval(10_000)) == 500)
        #expect(paused.timers[1].carriedTime == 299.875)
    }

    @Test func resetRemovesPersistedSession() throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("session.json")
        let store = SessionStore(fileURL: url)
        var engine = TimerEngine()
        try engine.addTimer()
        try store.save(engine.session)
        #expect(FileManager.default.fileExists(atPath: url.path))
        #expect(try store.reset() == nil)
        #expect(!FileManager.default.fileExists(atPath: url.path))
        #expect(try loadCountdown(store) == nil)
    }

    @Test func corruptedDataIsPreservedAndArchivedOnlyOnReset() throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("session.json")
        let original = Data("{not valid JSON".utf8)
        try original.write(to: url)
        let store = SessionStore(fileURL: url)
        #expect(throws: (any Error).self) { try loadCountdown(store) }
        #expect(store.needsRecovery)
        #expect(throws: SessionError.recoveryRequired) { try store.save(TimerSession()) }
        #expect(try Data(contentsOf: url) == original)
        let archive = try #require(try store.reset())
        #expect(try Data(contentsOf: archive) == original)
        #expect(!FileManager.default.fileExists(atPath: url.path))
        #expect(!store.needsRecovery)
        try store.save(TimerSession())
        #expect(try loadCountdown(store) == TimerSession())
    }

    @Test func unsupportedVersionIsNotOverwritten() throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("session.json")
        let store = SessionStore(fileURL: url)
        try store.save(TimerSession())
        var object = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        object["version"] = 99
        let original = try JSONSerialization.data(withJSONObject: object)
        try original.write(to: url)
        #expect(throws: SessionError.unsupportedVersion) { try loadCountdown(store) }
        #expect(store.needsRecovery)
        #expect(try Data(contentsOf: url) == original)
    }

    @Test func invalidStateIsRejectedBeforeSavingOrRestoring() throws {
        var session = TimerSession()
        session.phase = .running
        #expect(throws: SessionError.invalidSavedSession) { try TimerEngine(restoring: session) }
        var engine = TimerEngine()
        try engine.addTimer()
        session = engine.session
        session.timers.append(session.timers[0])
        #expect(throws: SessionError.invalidSavedSession) { try TimerEngine(restoring: session) }
        session = engine.session
        session.timers[0].isCompleted = true
        #expect(throws: SessionError.invalidSavedSession) { try TimerEngine(restoring: session) }
    }

    @Test func failedWriteLeavesPreviousDataUntouched() throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let blockingFile = directory.appendingPathComponent("not-a-directory")
        let original = Data("keep me".utf8)
        try original.write(to: blockingFile)
        let store = SessionStore(fileURL: blockingFile.appendingPathComponent("session.json"))
        #expect(throws: (any Error).self) { try store.save(TimerSession()) }
        #expect(try Data(contentsOf: blockingFile) == original)
    }

    @Test func handledFinalAlarmStaysHandledAfterRelaunch() throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = SessionStore(fileURL: directory.appendingPathComponent("session.json"))
        var engine = TimerEngine()
        try engine.addTimer()
        let now = Date(timeIntervalSince1970: 1000)
        _ = try engine.start(at: now)
        #expect(engine.reconcile(at: now.addingTimeInterval(400)) == [.final])
        try store.save(engine.session)
        var restored = try TimerEngine(restoring: #require(try loadCountdown(store)))
        #expect(restored.reconcile(at: now.addingTimeInterval(1000)).isEmpty)
    }
}

private func loadCountdown(_ store: SessionStore) throws -> TimerSession? {
    guard let state = try store.load() else { return nil }
    guard case .countdown(let session) = state else { throw SessionError.invalidSavedSession }
    return session
}
