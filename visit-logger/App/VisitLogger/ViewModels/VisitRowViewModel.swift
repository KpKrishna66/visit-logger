import Foundation

/// Display-ready data for one row of the Today list.
struct VisitRowViewModel: Identifiable, Equatable {
    let visit: Visit
    let photoURL: URL?

    init(visit: Visit, photoURL: URL?) {
        self.visit = visit
        self.photoURL = photoURL
    }

    var id: UUID { visit.id }
    var shopName: String { visit.shopName }
    var outcomeText: String { visit.outcome.label }
    var note: String? { visit.note.isEmpty ? nil : visit.note }
    var time: Date { visit.createdAt }
    var canRetry: Bool { !visit.isSynced }

    /// Re-evaluated every second by the view so retry countdowns tick.
    func syncStatus(now: Date) -> SyncStatusDescription {
        SyncStatusDescription(visit: visit, now: now)
    }
}
