import AppKit
import Combine
import Foundation
import TimerCore

@MainActor
final class AppModel: ObservableObject {
    @Published private(set) var engine = TimingEngine()
    @Published private(set) var now = Date()
    @Published private(set) var storageError: String?
    @Published private(set) var audioError: String?
    @Published private(set) var recoveryMessage: String?
    @Published var isPinned = true {
        didSet {
            UserDefaults.standard.set(isPinned, forKey: "alwaysOnTop")
            onPinChange?(isPinned)
        }
    }
    var onPinChange: ((Bool) -> Void)?
    var onStatusChange: (() -> Void)?
    private let store: SessionStore
    private let sound = SoundPlayer()
    private var ticker: Timer?
    private var needsSave = false
    private var lastSaveAttempt = Date.distantPast
    private var timingActivity: NSObjectProtocol?

    var session: TimingSession { engine.session }
    var needsRecovery: Bool { store.needsRecovery }
    var isEditable: Bool { session.phase == .ready && !needsRecovery }
    var canStart: Bool {
        !needsRecovery && (session.phase == .paused ||
            (session.phase == .ready && !session.timers.isEmpty && (session.mode == .stopwatch || session.timers.allSatisfy { $0.duration > 0 })))
    }

    init(store: SessionStore) {
        self.store = store
        isPinned = UserDefaults.standard.object(forKey: "alwaysOnTop") as? Bool ?? true
        audioError = sound.initializationError
        do {
            if let restored = try store.load() { engine = try TimingEngine(restoring: restored) }
        } catch {
            storageError = "Unable to restore the session. Your saved file is preserved. Reset to archive it and start fresh.\n\(error.localizedDescription)"
        }
    }

    func beginObserving() {
        tick()
        updateTimingActivity()
        let timer = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in self?.tick() }
        }
        timer.tolerance = 0.05
        RunLoop.main.add(timer, forMode: .common)
        ticker = timer
    }

    func tick() {
        now = Date()
        let before = session
        let alerts = engine.reconcile(at: now)
        handleChanges(from: before, alerts: alerts)
        if needsSave && now.timeIntervalSince(lastSaveAttempt) >= 5 { persist() }
    }

    func startOrResume() {
        perform { engine, now in
            if engine.session.phase == .paused { return engine.resume(at: now) }
            return try engine.start(at: now)
        }
    }

    func selectMode(_ mode: TimingMode) {
        perform { engine, _ in try engine.selectMode(mode); return [] }
    }
    func undoCompletion() {
        sound.stop()
        perform { engine, now in engine.undoCompletion(at: now); return [] }
    }
    func runAgain() {
        sound.stop()
        perform { engine, _ in engine.runAgain(); return [] }
    }

    func pause() { perform { $0.pause(at: $1) } }
    func complete(_ id: UUID) { perform { $0.complete(id: id, at: $1) } }
    func addTimer() { perform { engine, _ in try engine.addTimer(); return [] } }
    func remove(_ id: UUID) { perform { engine, _ in try engine.removeTimer(id: id); return [] } }
    func move(_ id: UUID, by offset: Int) {
        perform { engine, _ in try engine.moveTimer(id: id, offset: offset); return [] }
    }

    func update(_ id: UUID, title: String? = nil, duration: TimeInterval? = nil) {
        guard let timer = session.timers.first(where: { $0.id == id }) else { return }
        perform { engine, _ in
            try engine.updateTimer(id: id, title: title ?? timer.title, duration: duration ?? timer.duration)
            return []
        }
    }

    func reset() {
        do {
            let recovery = try store.reset()
            sound.stop()
            engine.reset()
            needsSave = false
            storageError = nil
            recoveryMessage = recovery.map { "Original session archived as \($0.lastPathComponent)." }
            now = Date()
            updateTimingActivity()
            onStatusChange?()
        } catch {
            storageError = "Could not reset saved data: \(error.localizedDescription)"
        }
    }

    func retrySave() { persist() }

    func prepareToQuit() {
        tick()
        if needsSave { persist() }
        ticker?.invalidate()
        sound.stop()
        if let timingActivity { ProcessInfo.processInfo.endActivity(timingActivity) }
        timingActivity = nil
    }

    func openStorageFolder() {
        NSWorkspace.shared.open(store.fileURL.deletingLastPathComponent())
    }

    private func perform(_ action: (inout TimingEngine, Date) throws -> [TimerAlert]) {
        guard !needsRecovery else { return }
        now = Date()
        let before = session
        do {
            let alerts = try action(&engine, now)
            handleChanges(from: before, alerts: alerts)
        } catch { storageError = error.localizedDescription }
    }

    private func handleChanges(from previous: TimingSession, alerts: [TimerAlert]) {
        if previous != session {
            recoveryMessage = nil
            needsSave = true
            persist()
            updateTimingActivity()
            onStatusChange?()
        }
        if let alert = TimerAlert.coalesced(alerts), !sound.play(alert) {
            audioError = "The alert could not play. Check your Mac’s audio output."
        }
    }

    private func persist() {
        guard !needsRecovery else { return }
        lastSaveAttempt = now
        do {
            try store.save(session)
            needsSave = false
            storageError = nil
        } catch {
            needsSave = true
            storageError = "Changes are not saved yet: \(error.localizedDescription)"
        }
    }

    private func updateTimingActivity() {
        if session.phase == .running, timingActivity == nil {
            // Keep background alerts timely without preventing the Mac from sleeping.
            timingActivity = ProcessInfo.processInfo.beginActivity(
                options: .userInitiatedAllowingIdleSystemSleep, reason: "Timing a MultiTimer session"
            )
        } else if session.phase != .running, let timingActivity {
            ProcessInfo.processInfo.endActivity(timingActivity)
            self.timingActivity = nil
        }
    }
}

func formattedTime(_ seconds: TimeInterval) -> String {
    let value = max(0, Int(ceil(seconds)))
    if value >= 3600 { return String(format: "%d:%02d:%02d", value / 3600, value / 60 % 60, value % 60) }
    return String(format: "%02d:%02d", value / 60, value % 60)
}

func formattedElapsed(_ seconds: TimeInterval) -> String {
    let value = max(0, Int(min(seconds.rounded(.down), Double(Int.max / 2))))
    if value >= 3600 { return String(format: "%d:%02d:%02d", value / 3600, value / 60 % 60, value % 60) }
    return String(format: "%02d:%02d", value / 60, value % 60)
}
