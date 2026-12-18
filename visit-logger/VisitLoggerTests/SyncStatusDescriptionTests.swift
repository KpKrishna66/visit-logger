import XCTest
@testable import VisitLogger

final class SyncStatusDescriptionTests: XCTestCase {
    let now = Date(timeIntervalSince1970: 1_800_000_000)

    func testPendingAndSynced() {
        var visit = Visit(shopName: "A", outcome: .noSale, note: "")
        XCTAssertEqual(SyncStatusDescription(visit: visit, now: now).text, "Saved on phone, waiting to sync")
        visit.syncStatus = .synced
        let synced = SyncStatusDescription(visit: visit, now: now)
        XCTAssertEqual(synced.text, "Synced")
        XCTAssertEqual(synced.tone, .success)
    }

    func testFailedShowsCountdownThenRetrying() {
        var visit = Visit(shopName: "A", outcome: .noSale, note: "")
        visit.syncStatus = .failed
        visit.syncAttempts = 2
        visit.lastSyncError = "No connection"
        visit.nextRetryAt = now.addingTimeInterval(7.2)

        let waiting = SyncStatusDescription(visit: visit, now: now)
        XCTAssertEqual(waiting.text, "No connection. Retry 3 in 8s")
        XCTAssertEqual(waiting.tone, .warning)

        let due = SyncStatusDescription(visit: visit, now: now.addingTimeInterval(10))
        XCTAssertEqual(due.text, "No connection. Retrying…")
    }
}
