import Foundation
import Observation

/// Screen 1: today's visits.
@MainActor
@Observable
final class TodayViewModel {
    var isShowingLogVisit = false
    var isShowingNetworkSettings = false

    private let service: VisitService
    private let now: () -> Date
    private let calendar: Calendar

    init(service: VisitService, now: @escaping () -> Date = Date.init, calendar: Calendar = .current) {
        self.service = service
        self.now = now
        self.calendar = calendar
    }

    // MARK: Output

    var rows: [VisitRowViewModel] {
        let today = now()
        return service.visits
            .filter { calendar.isDate($0.createdAt, inSameDayAs: today) }
            .sorted { $0.createdAt > $1.createdAt }
            .map { visit in
                VisitRowViewModel(visit: visit, photoURL: visit.photoFileName.flatMap(service.photoURL(named:)))
            }
    }

    var isEmpty: Bool { rows.isEmpty }
    var loadError: String? { service.loadError }
    var hasSignal: Bool { service.hasSignal }

    /// "3 visits · 2 synced"
    var summary: String {
        let rows = self.rows
        let synced = rows.filter { $0.visit.isSynced }.count
        return "\(rows.count) visit\(rows.count == 1 ? "" : "s") · \(synced) synced"
    }

    var connectionTitle: String { hasSignal ? "Online" : "No signal" }

    var connectionDetail: String {
        let waiting = rows.filter { !$0.visit.isSynced }.count
        if waiting == 0 { return "Everything is synced." }
        let visits = waiting == 1 ? "1 visit is" : "\(waiting) visits are"
        return hasSignal
            ? "\(visits) waiting to sync. Retrying automatically."
            : "\(visits) saved on this phone and will sync when signal returns."
    }

    // MARK: Input

    func addTapped() { isShowingLogVisit = true }
    func networkSettingsTapped() { isShowingNetworkSettings = true }
    func refresh() { service.syncNow() }
    func appBecameActive() { service.syncNow() }

    func retry(_ row: VisitRowViewModel) {
        guard row.canRetry else { return }
        service.retry(visitID: row.id)
    }

    // MARK: Child ViewModels

    func makeLogVisitViewModel() -> LogVisitViewModel {
        LogVisitViewModel(service: service)
    }

    func makeNetworkSettingsViewModel() -> NetworkSettingsViewModel {
        NetworkSettingsViewModel(service: service)
    }
}
