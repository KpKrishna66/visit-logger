import Foundation
import Observation

/// Screen 2: the form to log a visit. Saving never waits for the network.
@MainActor
@Observable
final class LogVisitViewModel {
    var shopName = ""
    var outcome: VisitOutcome = .orderPlaced
    var note = ""
    private(set) var photo: Data?
    private(set) var isSaving = false
    private(set) var errorMessage: String?

    let outcomes = VisitOutcome.allCases
    private let service: VisitService

    init(service: VisitService) {
        self.service = service
    }

    var canSave: Bool {
        !shopName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !isSaving
    }

    var photoButtonTitle: String { photo == nil ? "Add photo" : "Change photo" }

    func setPhoto(_ data: Data?) {
        photo = data
    }

    /// Returns true when the visit is safely on the phone and the form can close.
    @discardableResult
    func save() async -> Bool {
        guard canSave else { return false }
        isSaving = true
        errorMessage = nil
        defer { isSaving = false }
        do {
            try await service.logVisit(shopName: shopName, outcome: outcome, note: note, photo: photo)
            return true
        } catch {
            errorMessage = "Couldn't save on this phone: \(error.localizedDescription)"
            return false
        }
    }
}
