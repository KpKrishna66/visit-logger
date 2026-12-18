import Foundation

/// Somewhere visits survive an app restart.
protocol VisitStore: Sendable {
    func load() throws -> [Visit]
    func save(_ visits: [Visit]) throws
}

/// Keeps all visits in one JSON file, written atomically (temp file + rename) on every
/// change. A field agent logs tens of visits a day, so rewriting the whole file is cheap
/// and a crash can never leave a half-written file behind.
struct FileVisitStore: VisitStore {
    let fileURL: URL

    init(fileURL: URL) {
        self.fileURL = fileURL
    }

    /// `Application Support/visits.json`, which is backed up and not purged by the OS.
    static func defaultStore() throws -> FileVisitStore {
        let dir = try FileManager.default.url(
            for: .applicationSupportDirectory, in: .userDomainMask,
            appropriateFor: nil, create: true
        )
        return FileVisitStore(fileURL: dir.appendingPathComponent("visits.json"))
    }

    func load() throws -> [Visit] {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return [] }
        let data = try Data(contentsOf: fileURL)
        return try Self.decoder.decode([Visit].self, from: data)
    }

    func save(_ visits: [Visit]) throws {
        try FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true
        )
        let data = try Self.encoder.encode(visits)
        try data.write(to: fileURL, options: [.atomic])
    }

    private static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        return e
    }()

    private static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }()
}

/// For tests and previews.
final class InMemoryVisitStore: VisitStore, @unchecked Sendable {
    private let lock = NSLock()
    private var visits: [Visit]

    init(_ visits: [Visit] = []) {
        self.visits = visits
    }

    func load() throws -> [Visit] {
        lock.lock(); defer { lock.unlock() }
        return visits
    }

    func save(_ visits: [Visit]) throws {
        lock.lock(); defer { lock.unlock() }
        self.visits = visits
    }
}
