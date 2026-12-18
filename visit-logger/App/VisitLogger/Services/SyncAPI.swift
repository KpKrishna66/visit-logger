import Foundation

enum SyncError: Error, Equatable, LocalizedError {
    case offline
    case server(String)

    var errorDescription: String? {
        switch self {
        case .offline: return "No connection"
        case .server(let message): return message
        }
    }
}

/// The server. The app talks to `FakeSyncAPI`; a real backend would be a
/// URLSession-based type with the same one method.
protocol SyncAPI: Sendable {
    /// Upload one visit. Must be idempotent on `payload.id`.
    func upload(_ payload: VisitPayload) async throws
}

/// A stand-in backend that behaves like a bad field connection.
///
/// - `isReachable` is asked before every request. The app wires it to the phone's real
///   network state plus an in-app "simulate no signal" switch, so airplane mode works.
/// - `failureRate` makes a share of requests fail even when "online" (flaky signal).
/// - It dedupes by visit id, like a real idempotent endpoint would.
actor FakeSyncAPI: SyncAPI {
    var failureRate: Double
    var latency: Duration
    private let isReachable: @Sendable () async -> Bool
    private var randomSource: @Sendable () -> Double

    /// Every visit the "server" has accepted, keyed by id.
    private(set) var received: [UUID: VisitPayload] = [:]
    /// Total requests that reached the server (including duplicates).
    private(set) var requestCount = 0

    init(
        failureRate: Double = 0.25,
        latency: Duration = .milliseconds(600),
        isReachable: @escaping @Sendable () async -> Bool = { true },
        random: @escaping @Sendable () -> Double = { Double.random(in: 0..<1) }
    ) {
        self.failureRate = failureRate
        self.latency = latency
        self.isReachable = isReachable
        self.randomSource = random
    }

    func setFailureRate(_ rate: Double) {
        failureRate = rate
    }

    func upload(_ payload: VisitPayload) async throws {
        guard await isReachable() else { throw SyncError.offline }
        if latency > .zero {
            try await Task.sleep(for: latency)
        }
        // Check again: the signal can drop while the request is in flight.
        guard await isReachable() else { throw SyncError.offline }
        requestCount += 1
        if randomSource() < failureRate {
            throw SyncError.server("Server timed out")
        }
        received[payload.id] = payload
    }
}
