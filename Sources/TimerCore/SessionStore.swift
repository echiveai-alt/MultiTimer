import Foundation

/// Local-only storage. Failed reads block writes until an explicit reset archives the original.
public final class SessionStore {
    public let fileURL: URL
    public private(set) var needsRecovery = false
    private let fileManager: FileManager

    private struct Envelope: Codable {
        var version: Int
        var session: TimingSession
    }

    private struct VersionHeader: Decodable { var version: Int }
    private struct LegacyEnvelope: Decodable { var version: Int; var session: TimerSession }

    public init(fileURL: URL, fileManager: FileManager = .default) {
        self.fileURL = fileURL
        self.fileManager = fileManager
    }

    public func load() throws -> TimingSession? {
        guard fileManager.fileExists(atPath: fileURL.path) else { return nil }
        do {
            let data = try Data(contentsOf: fileURL)
            let decoder = JSONDecoder()
            let header = try decoder.decode(VersionHeader.self, from: data)
            let session: TimingSession
            switch header.version {
            case 1:
                session = .countdown(try decoder.decode(LegacyEnvelope.self, from: data).session)
            case 2:
                session = try decoder.decode(Envelope.self, from: data).session
            default:
                throw SessionError.unsupportedVersion
            }
            try session.validate()
            needsRecovery = false
            return session
        } catch {
            needsRecovery = true
            throw error
        }
    }

    public func save(_ session: TimerSession) throws { try save(.countdown(session)) }

    public func save(_ session: TimingSession) throws {
        guard !needsRecovery else { throw SessionError.recoveryRequired }
        try session.validate()
        try fileManager.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(Envelope(version: 2, session: session))
        try data.write(to: fileURL, options: .atomic)
    }

    /// Returns the recovery file, if one was archived. Never destroys an unreadable session.
    @discardableResult
    public func reset() throws -> URL? {
        var recoveryURL: URL?
        if fileManager.fileExists(atPath: fileURL.path) {
            if needsRecovery {
                let archive = fileURL.deletingLastPathComponent()
                    .appendingPathComponent("session-recovery-\(UUID().uuidString).json")
                try fileManager.moveItem(at: fileURL, to: archive)
                recoveryURL = archive
            } else {
                try fileManager.removeItem(at: fileURL)
            }
        }
        needsRecovery = false
        return recoveryURL
    }
}
