import Foundation
import Observation
@testable import VisitLogger

@MainActor
@Observable
final class MockVisitService: VisitService {
    var visits: [Visit] = []
    var deviceOnline = true
    var simulateNoSignal = false
    var serverFailureRate = 0.25
    var loadError: String?

    var saveError: Error?
    private(set) var logged: [(shopName: String, outcome: VisitOutcome, note: String, photo: Data?)] = []
    private(set) var syncNowCount = 0
    private(set) var retried: [UUID] = []

    func logVisit(shopName: String, outcome: VisitOutcome, note: String, photo: Data?) async throws {
        if let saveError { throw saveError }
        logged.append((shopName, outcome, note, photo))
    }

    func syncNow() { syncNowCount += 1 }
    func retry(visitID: UUID) { retried.append(visitID) }
    func photoURL(named fileName: String) -> URL? { URL(fileURLWithPath: "/photos/\(fileName)") }
}
