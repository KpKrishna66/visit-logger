import XCTest
@testable import VisitLogger

/// Thread-safe mutable value for fakes.
final class Box<T>: @unchecked Sendable {
    private let lock = NSLock()
    private var _value: T
    init(_ value: T) { _value = value }
    var value: T {
        get { lock.lock(); defer { lock.unlock() }; return _value }
        set { lock.lock(); defer { lock.unlock() }; _value = newValue }
    }
}

final class SyncTests: XCTestCase {
    var clock: Box<Date>!
    var online: Box<Bool>!
    var store: InMemoryVisitStore!

    override func setUp() {
        clock = Box(Date(timeIntervalSince1970: 1_800_000_000))
        online = Box(true)
        store = InMemoryVisitStore()
    }

    /// A server that never fails randomly; reachability is controlled by `online`.
    func makeAPI(failureRate: Double = 0) -> FakeSyncAPI {
        let online = self.online!
        return FakeSyncAPI(
            failureRate: failureRate,
            latency: .zero,
            isReachable: { online.value },
            random: { 0.5 }
        )
    }

    func makeRepo(api: SyncAPI) throws -> VisitRepository {
        let clock = self.clock!
        return try VisitRepository(
            store: store, api: api,
            policy: RetryPolicy(baseDelay: 2, maxDelay: 60),
            now: { clock.value },
            autoSchedule: false
        )
    }

    func testVisitSyncsWhenOnline() async throws {
        let api = makeAPI()
        let repo = try makeRepo(api: api)
        let visit = try await repo.add(shopName: " Corner Store ", outcome: .orderPlaced, note: "2 crates")

        XCTAssertEqual(visit.shopName, "Corner Store")
        XCTAssertEqual(try store.load().first?.syncStatus, .pending, "saved before any network call")

        await repo.syncDueVisits()

        let synced = await repo.allVisits().first!
        XCTAssertEqual(synced.syncStatus, .synced)
        XCTAssertEqual(synced.syncedAt, clock.value)
        let received = await api.received
        XCTAssertNotNil(received[visit.id])
    }

    func testOfflineVisitIsKeptAndRetriedWithBackoffUntilItSyncs() async throws {
        online.value = false
        let api = makeAPI()
        let repo = try makeRepo(api: api)
        let visit = try await repo.add(shopName: "Kiosk", outcome: .followUp, note: "")

        // First attempt fails: retry in 2s.
        await repo.syncDueVisits()
        var v = await repo.allVisits().first!
        XCTAssertEqual(v.syncStatus, .failed)
        XCTAssertEqual(v.syncAttempts, 1)
        XCTAssertEqual(v.lastSyncError, "No connection")
        XCTAssertEqual(v.nextRetryAt, clock.value.addingTimeInterval(2))

        // Not due yet: nothing happens.
        await repo.syncDueVisits()
        v = await repo.allVisits().first!
        XCTAssertEqual(v.syncAttempts, 1)

        // Due, still offline: second failure, backoff doubles to 4s.
        clock.value += 2
        await repo.syncDueVisits()
        v = await repo.allVisits().first!
        XCTAssertEqual(v.syncAttempts, 2)
        XCTAssertEqual(v.nextRetryAt, clock.value.addingTimeInterval(4))

        // Signal is back: the next due retry succeeds.
        online.value = true
        clock.value += 4
        await repo.syncDueVisits()
        v = await repo.allVisits().first!
        XCTAssertEqual(v.syncStatus, .synced)
        XCTAssertNil(v.nextRetryAt)
        let received = await api.received
        XCTAssertEqual(received.count, 1)
        XCTAssertNotNil(received[visit.id])
    }

    func testNetworkComingBackRetriesImmediately() async throws {
        online.value = false
        let repo = try makeRepo(api: makeAPI())
        try await repo.add(shopName: "A", outcome: .noSale, note: "")
        try await repo.add(shopName: "B", outcome: .noSale, note: "")
        await repo.syncDueVisits()
        let failed = await repo.allVisits().filter { $0.syncStatus == .failed }
        XCTAssertEqual(failed.count, 2)

        online.value = true
        await repo.networkBecameAvailable() // no clock advance needed

        let statuses = await repo.allVisits().map(\.syncStatus)
        XCTAssertEqual(statuses, [.synced, .synced])
    }

    func testServerErrorsAreRetriedToo() async throws {
        let api = makeAPI(failureRate: 1) // every request fails
        let repo = try makeRepo(api: api)
        try await repo.add(shopName: "Flaky", outcome: .orderPlaced, note: "")

        await repo.syncDueVisits()
        var v = await repo.allVisits().first!
        XCTAssertEqual(v.syncStatus, .failed)
        XCTAssertEqual(v.lastSyncError, "Server timed out")

        await api.setFailureRate(0)
        clock.value += 2
        await repo.syncDueVisits()
        v = await repo.allVisits().first!
        XCTAssertEqual(v.syncStatus, .synced)
    }

    func testVisitsSurviveRestartAndInFlightUploadIsResent() async throws {
        online.value = false
        var repo: VisitRepository? = try makeRepo(api: makeAPI())
        try await repo!.add(shopName: "Saved offline", outcome: .shopClosed, note: "back at 3")
        await repo!.syncDueVisits()
        repo = nil // "app killed"

        // Simulate the app dying mid-upload for a second visit.
        var onDisk = try store.load()
        var inFlight = Visit(shopName: "Mid-upload", outcome: .orderPlaced, note: "")
        inFlight.syncStatus = .syncing
        onDisk.append(inFlight)
        try store.save(onDisk)

        online.value = true
        let api = makeAPI()
        let relaunched = try makeRepo(api: api)
        let afterLaunch = await relaunched.allVisits()
        XCTAssertEqual(afterLaunch.count, 2)
        XCTAssertFalse(afterLaunch.contains { $0.syncStatus == .syncing }, "stuck uploads reset on launch")

        await relaunched.networkBecameAvailable()
        let statuses = Set(await relaunched.allVisits().map(\.syncStatus))
        XCTAssertEqual(statuses, [.synced])
        let count = await api.received.count
        XCTAssertEqual(count, 2)
    }

    func testOnlyTodaysVisits() async throws {
        let repo = try makeRepo(api: makeAPI())
        try await repo.add(shopName: "Yesterday", outcome: .noSale, note: "")
        clock.value += 24 * 60 * 60
        try await repo.add(shopName: "Today", outcome: .noSale, note: "")
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC")!
        let today = await repo.visits(on: clock.value, calendar: utc)
        XCTAssertEqual(today.map(\.shopName), ["Today"])
    }

    func testBackoffIsCapped() {
        let policy = RetryPolicy(baseDelay: 2, maxDelay: 60)
        XCTAssertEqual(policy.delay(afterAttempts: 1), 2)
        XCTAssertEqual(policy.delay(afterAttempts: 2), 4)
        XCTAssertEqual(policy.delay(afterAttempts: 5), 32)
        XCTAssertEqual(policy.delay(afterAttempts: 6), 60)
        XCTAssertEqual(policy.delay(afterAttempts: 1000), 60)
    }
}

final class FileVisitStoreTests: XCTestCase {
    func testRoundTripsToDisk() throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathComponent("visits.json")
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }

        let store = FileVisitStore(fileURL: url)
        XCTAssertEqual(try store.load(), [])

        var visit = Visit(shopName: "Bakery", outcome: .orderPlaced, note: "bread",
                          createdAt: Date(timeIntervalSince1970: 1_800_000_000), photoFileName: "x.jpg")
        visit.syncStatus = .failed
        visit.syncAttempts = 3
        try store.save([visit])

        // A fresh instance = the app after a restart.
        XCTAssertEqual(try FileVisitStore(fileURL: url).load(), [visit])
    }
}
