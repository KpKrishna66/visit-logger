import Foundation
import Observation

/// The real `VisitService`: wires VisitRepository (storage + sync), the fake server,
/// the phone's network state and photo storage together for the ViewModels.
@MainActor
@Observable
final class LiveVisitService: VisitService {
    private(set) var visits: [Visit] = []
    private(set) var deviceOnline = true
    private(set) var loadError: String?

    var simulateNoSignal: Bool {
        didSet {
            UserDefaults.standard.set(simulateNoSignal, forKey: Self.simulateKey)
            signal.simulateNoSignal = simulateNoSignal
            if !simulateNoSignal { connectionMayHaveReturned() }
        }
    }

    var serverFailureRate: Double = 0.25 {
        didSet {
            let rate = serverFailureRate
            Task { await api.setFailureRate(rate) }
        }
    }

    @ObservationIgnored private let repository: VisitRepository?
    @ObservationIgnored private let api: FakeSyncAPI
    @ObservationIgnored private let signal: SignalState
    @ObservationIgnored private let network: NetworkMonitor
    @ObservationIgnored private let photos: PhotoStore
    private static let simulateKey = "simulateNoSignal"

    init() {
        let signal = SignalState(simulateNoSignal: UserDefaults.standard.bool(forKey: Self.simulateKey))
        let network = NetworkMonitor()
        signal.network = network
        let api = FakeSyncAPI(isReachable: { signal.isReachable })

        self.signal = signal
        self.network = network
        self.api = api
        self.photos = PhotoStore()
        self.simulateNoSignal = signal.simulateNoSignal
        do {
            repository = try VisitRepository(store: try FileVisitStore.defaultStore(), api: api)
        } catch {
            repository = nil
            loadError = "Couldn't open saved visits: \(error.localizedDescription)"
        }

        network.onChange = { [weak self] online in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.deviceOnline = online
                if online { self.connectionMayHaveReturned() }
            }
        }
        network.start()

        // An AsyncStream keeps repository updates in order on their way to the main actor.
        let (updates, continuation) = AsyncStream.makeStream(of: [Visit].self,
                                                             bufferingPolicy: .bufferingNewest(1))
        Task { [weak self] in
            for await visits in updates {
                self?.visits = visits
            }
        }
        let repository = self.repository
        Task {
            await repository?.addObserver { visits in continuation.yield(visits) }
            await repository?.syncDueVisits()
        }
    }

    func logVisit(shopName: String, outcome: VisitOutcome, note: String, photo: Data?) async throws {
        guard let repository else { throw CocoaError(.fileReadUnknown) }
        var photoName: String?
        if let photo {
            photoName = try photos.save(PhotoStore.compressedJPEG(from: photo) ?? photo)
        }
        try await repository.add(shopName: shopName, outcome: outcome, note: note, photoFileName: photoName)
    }

    func syncNow() {
        repository?.requestSync()
    }

    func retry(visitID: UUID) {
        Task { await repository?.retryNow(id: visitID) }
    }

    func photoURL(named fileName: String) -> URL? {
        photos.url(named: fileName)
    }

    private func connectionMayHaveReturned() {
        guard hasSignal else { return }
        Task { await repository?.networkBecameAvailable() }
    }
}

/// What the fake server checks before each request: real signal AND not simulating none.
final class SignalState: @unchecked Sendable {
    private let lock = NSLock()
    private var _simulateNoSignal: Bool
    weak var network: NetworkMonitor?

    init(simulateNoSignal: Bool) {
        _simulateNoSignal = simulateNoSignal
    }

    var simulateNoSignal: Bool {
        get { lock.lock(); defer { lock.unlock() }; return _simulateNoSignal }
        set { lock.lock(); _simulateNoSignal = newValue; lock.unlock() }
    }

    var isReachable: Bool {
        !simulateNoSignal && (network?.isOnline ?? true)
    }
}
