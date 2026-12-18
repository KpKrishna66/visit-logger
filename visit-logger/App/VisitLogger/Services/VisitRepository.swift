import Foundation

/// The single owner of visits on the phone.
///
/// Rules that make "nothing is lost" hold:
/// 1. A visit is written to disk *before* `add` returns. Sync is never on the save path.
/// 2. Every status change is written to disk too, so a restart resumes where it stopped.
/// 3. A visit that was mid-upload when the app died comes back as `pending` and is sent
///    again. The server dedupes on the visit id, so that's safe.
/// 4. Failed uploads are retried with exponential backoff, forever, and straight away
///    when the network comes back.
actor VisitRepository {
    typealias Observer = @Sendable ([Visit]) -> Void

    private let store: VisitStore
    private let api: SyncAPI
    private let policy: RetryPolicy
    private let now: @Sendable () -> Date
    private let autoSchedule: Bool

    private var visits: [Visit] = []
    private var observers: [UUID: Observer] = [:]
    private var isSyncing = false
    private var syncRequestedWhileBusy = false
    private var retryTask: Task<Void, Never>?

    /// - Parameter autoSchedule: when true, the repository starts background syncs by
    ///   itself (after `add` and when a retry comes due). Tests turn it off and drive
    ///   `syncDueVisits()` with a fake clock.
    init(
        store: VisitStore,
        api: SyncAPI,
        policy: RetryPolicy = RetryPolicy(),
        now: @escaping @Sendable () -> Date = { Date() },
        autoSchedule: Bool = true
    ) throws {
        self.store = store
        self.api = api
        self.policy = policy
        self.now = now
        self.autoSchedule = autoSchedule

        var loaded = try store.load()
        // Rule 3: an upload that was in flight when the app died never got an answer.
        for i in loaded.indices where loaded[i].syncStatus == .syncing {
            loaded[i].syncStatus = .pending
        }
        self.visits = loaded
    }

    // MARK: Reading

    func allVisits() -> [Visit] {
        visits.sorted { $0.createdAt > $1.createdAt }
    }

    func visits(on day: Date, calendar: Calendar = .current) -> [Visit] {
        allVisits().filter { calendar.isDate($0.createdAt, inSameDayAs: day) }
    }

    /// Calls `observer` now and after every change. Returns a token for `removeObserver`.
    @discardableResult
    func addObserver(_ observer: @escaping Observer) -> UUID {
        let token = UUID()
        observers[token] = observer
        observer(allVisits())
        return token
    }

    func removeObserver(_ token: UUID) {
        observers[token] = nil
    }

    // MARK: Writing

    /// Saves the visit on the phone and returns once it is on disk.
    /// Throws only if the disk write fails, in which case nothing was saved.
    @discardableResult
    func add(
        shopName: String,
        outcome: VisitOutcome,
        note: String,
        photoFileName: String? = nil
    ) throws -> Visit {
        let visit = Visit(
            shopName: shopName.trimmingCharacters(in: .whitespacesAndNewlines),
            outcome: outcome,
            note: note.trimmingCharacters(in: .whitespacesAndNewlines),
            createdAt: now(),
            photoFileName: photoFileName
        )
        var updated = visits
        updated.append(visit)
        try store.save(updated) // Rule 1: on disk before we say "saved".
        visits = updated
        notify()
        if autoSchedule { startSync() }
        return visit
    }

    // MARK: Sync

    /// Kick a background sync without waiting for it.
    nonisolated func requestSync() {
        Task { await self.startSync() }
    }

    /// Call when connectivity returns: waiting retries are made due right away.
    func networkBecameAvailable() async {
        for i in visits.indices where visits[i].syncStatus == .failed {
            visits[i].nextRetryAt = nil
        }
        persistQuietly()
        notify()
        await syncDueVisits()
    }

    /// "Retry now" from the UI.
    func retryNow(id: UUID) async {
        guard let i = visits.firstIndex(where: { $0.id == id }), !visits[i].isSynced else { return }
        visits[i].nextRetryAt = nil
        persistQuietly()
        notify()
        await syncDueVisits()
    }

    /// Uploads every visit that is pending, or failed and past its retry time, one at a
    /// time, oldest first. Returns when the pass is done.
    func syncDueVisits() async {
        if isSyncing {
            syncRequestedWhileBusy = true
            return
        }
        isSyncing = true
        defer { isSyncing = false }

        repeat {
            syncRequestedWhileBusy = false
            let current = now()
            let dueIDs = visits
                .filter { visit in
                    switch visit.syncStatus {
                    case .pending: return true
                    case .failed: return (visit.nextRetryAt ?? .distantPast) <= current
                    case .syncing, .synced: return false
                    }
                }
                .sorted { $0.createdAt < $1.createdAt }
                .map(\.id)

            for id in dueIDs {
                await upload(id: id)
            }
        } while syncRequestedWhileBusy

        scheduleNextRetry()
    }

    private func startSync() {
        Task { await syncDueVisits() }
    }

    private func upload(id: UUID) async {
        guard let i = visits.firstIndex(where: { $0.id == id }) else { return }
        visits[i].syncStatus = .syncing
        persistQuietly()
        notify()
        let payload = VisitPayload(visits[i])

        do {
            try await api.upload(payload)
            update(id) { v in
                v.syncStatus = .synced
                v.syncedAt = self.now()
                v.lastSyncError = nil
                v.nextRetryAt = nil
            }
        } catch {
            update(id) { v in
                v.syncAttempts += 1
                v.syncStatus = .failed
                v.lastSyncError = (error as? LocalizedError)?.errorDescription ?? "\(error)"
                v.nextRetryAt = self.now().addingTimeInterval(self.policy.delay(afterAttempts: v.syncAttempts))
            }
        }
    }

    /// Mutates a visit by id (the array may have changed while we awaited the network).
    private func update(_ id: UUID, _ change: (inout Visit) -> Void) {
        guard let i = visits.firstIndex(where: { $0.id == id }) else { return }
        change(&visits[i])
        persistQuietly()
        notify()
    }

    /// Sets one timer for the earliest waiting retry.
    private func scheduleNextRetry() {
        retryTask?.cancel()
        retryTask = nil
        guard autoSchedule,
              let next = visits.compactMap({ $0.syncStatus == .failed ? $0.nextRetryAt : nil }).min()
        else { return }
        let wait = max(0, next.timeIntervalSince(now()))
        retryTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(wait))
            guard !Task.isCancelled else { return }
            await self?.syncDueVisits()
        }
    }

    /// Status changes are bookkeeping: if the write fails, the worst case is one extra
    /// (deduped) upload after a restart, so we don't surface it as an error.
    private func persistQuietly() {
        try? store.save(visits)
    }

    private func notify() {
        let snapshot = allVisits()
        for observer in observers.values { observer(snapshot) }
    }
}
