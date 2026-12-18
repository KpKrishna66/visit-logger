import XCTest
@testable import VisitLogger

@MainActor
final class TodayViewModelTests: XCTestCase {
    let noon = Date(timeIntervalSince1970: 1_800_000_000)
    var utc: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }

    func makeVisit(_ name: String, at date: Date, status: SyncStatus = .pending, photo: String? = nil) -> Visit {
        var v = Visit(shopName: name, outcome: .orderPlaced, note: "", createdAt: date, photoFileName: photo)
        v.syncStatus = status
        return v
    }

    func testShowsOnlyTodaysVisitsNewestFirst() async {
        let service = MockVisitService()
        service.visits = [
            makeVisit("Morning", at: noon.addingTimeInterval(-3600)),
            makeVisit("Yesterday", at: noon.addingTimeInterval(-86_400)),
            makeVisit("Afternoon", at: noon.addingTimeInterval(3600), photo: "a.jpg"),
        ]
        let vm = TodayViewModel(service: service, now: { self.noon }, calendar: utc)

        XCTAssertEqual(vm.rows.map(\.shopName), ["Afternoon", "Morning"])
        XCTAssertEqual(vm.rows.first?.photoURL?.lastPathComponent, "a.jpg")
        XCTAssertNil(vm.rows.last?.photoURL)
        XCTAssertFalse(vm.isEmpty)
    }

    func testSummaryAndConnectionText() async {
        let service = MockVisitService()
        let vm = TodayViewModel(service: service, now: { self.noon }, calendar: utc)
        XCTAssertTrue(vm.isEmpty)
        XCTAssertEqual(vm.summary, "0 visits · 0 synced")
        XCTAssertEqual(vm.connectionDetail, "Everything is synced.")

        service.visits = [makeVisit("A", at: noon, status: .synced), makeVisit("B", at: noon, status: .failed)]
        XCTAssertEqual(vm.summary, "2 visits · 1 synced")
        XCTAssertEqual(vm.connectionTitle, "Online")
        XCTAssertEqual(vm.connectionDetail, "1 visit is waiting to sync. Retrying automatically.")

        service.simulateNoSignal = true
        XCTAssertEqual(vm.connectionTitle, "No signal")
        XCTAssertEqual(vm.connectionDetail, "1 visit is saved on this phone and will sync when signal returns.")

        service.simulateNoSignal = false
        service.deviceOnline = false
        XCTAssertFalse(vm.hasSignal)
    }

    func testRetryOnlyForUnsyncedRows() async {
        let service = MockVisitService()
        service.visits = [makeVisit("Done", at: noon, status: .synced), makeVisit("Stuck", at: noon, status: .failed)]
        let vm = TodayViewModel(service: service, now: { self.noon }, calendar: utc)

        for row in vm.rows { vm.retry(row) }
        XCTAssertEqual(service.retried, [service.visits[1].id])
    }

    func testRefreshAndNavigation() async {
        let service = MockVisitService()
        let vm = TodayViewModel(service: service)
        vm.refresh()
        vm.appBecameActive()
        XCTAssertEqual(service.syncNowCount, 2)

        vm.addTapped()
        XCTAssertTrue(vm.isShowingLogVisit)
        vm.networkSettingsTapped()
        XCTAssertTrue(vm.isShowingNetworkSettings)
    }
}

@MainActor
final class LogVisitViewModelTests: XCTestCase {
    struct DiskFull: LocalizedError { var errorDescription: String? { "Disk full" } }

    func testCannotSaveWithoutShopName() async {
        let service = MockVisitService()
        let vm = LogVisitViewModel(service: service)
        XCTAssertFalse(vm.canSave)
        vm.shopName = "   "
        XCTAssertFalse(vm.canSave)
        let saved = await vm.save()
        XCTAssertFalse(saved)
        XCTAssertTrue(service.logged.isEmpty)
    }

    func testSavePassesFormToService() async {
        let service = MockVisitService()
        let vm = LogVisitViewModel(service: service)
        vm.shopName = "Corner Store"
        vm.outcome = .followUp
        vm.note = "Call back Friday"
        vm.setPhoto(Data([1, 2, 3]))
        XCTAssertEqual(vm.photoButtonTitle, "Change photo")

        let saved = await vm.save()

        XCTAssertTrue(saved)
        XCTAssertFalse(vm.isSaving)
        XCTAssertNil(vm.errorMessage)
        XCTAssertEqual(service.logged.count, 1)
        XCTAssertEqual(service.logged[0].shopName, "Corner Store")
        XCTAssertEqual(service.logged[0].outcome, .followUp)
        XCTAssertEqual(service.logged[0].note, "Call back Friday")
        XCTAssertEqual(service.logged[0].photo, Data([1, 2, 3]))
    }

    func testSaveFailureShowsErrorAndKeepsForm() async {
        let service = MockVisitService()
        service.saveError = DiskFull()
        let vm = LogVisitViewModel(service: service)
        vm.shopName = "Kiosk"

        let saved = await vm.save()

        XCTAssertFalse(saved)
        XCTAssertEqual(vm.errorMessage, "Couldn't save on this phone: Disk full")
        XCTAssertEqual(vm.shopName, "Kiosk", "typed data is kept so the agent can try again")
        XCTAssertTrue(vm.canSave)
    }
}

@MainActor
final class NetworkSettingsViewModelTests: XCTestCase {
    func testWritesThroughToServiceAndClampsRate() async {
        let service = MockVisitService()
        let vm = NetworkSettingsViewModel(service: service)

        vm.simulateNoSignal = true
        XCTAssertTrue(service.simulateNoSignal)

        vm.serverFailureRate = 0.5
        XCTAssertEqual(service.serverFailureRate, 0.5)
        XCTAssertEqual(vm.failureRateText, "Flaky server: 50% of uploads fail")

        vm.serverFailureRate = 3
        XCTAssertEqual(service.serverFailureRate, 1)

        service.deviceOnline = false
        XCTAssertEqual(vm.phoneNetworkText, "Offline")
    }
}

final class VisitRowViewModelTests: XCTestCase {
    func testRowFormatting() {
        var visit = Visit(shopName: "Bakery", outcome: .shopClosed, note: "")
        let row = VisitRowViewModel(visit: visit, photoURL: nil)
        XCTAssertEqual(row.outcomeText, "Shop closed")
        XCTAssertNil(row.note)
        XCTAssertTrue(row.canRetry)

        visit.note = "Back at 3"
        visit.syncStatus = .synced
        let synced = VisitRowViewModel(visit: visit, photoURL: nil)
        XCTAssertEqual(synced.note, "Back at 3")
        XCTAssertFalse(synced.canRetry)
        XCTAssertEqual(synced.syncStatus(now: Date()).text, "Synced")
    }
}
