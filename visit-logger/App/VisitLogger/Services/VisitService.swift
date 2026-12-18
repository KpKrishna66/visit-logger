import Foundation

/// What the ViewModels need from the rest of the app. The live implementation
/// (`LiveVisitService`) wraps `VisitRepository`, the fake server,
/// the network monitor and photo storage. Tests use `MockVisitService`.
///
/// Implementations should be `@Observable` so ViewModels that read these properties
/// update the UI automatically.
@MainActor
protocol VisitService: AnyObject {
    /// All visits, newest first.
    var visits: [Visit] { get }
    /// The phone's own network state.
    var deviceOnline: Bool { get }
    /// Demo switch: pretend there's no signal even when there is.
    var simulateNoSignal: Bool { get set }
    /// Share of uploads the fake server fails even with signal (0...1).
    var serverFailureRate: Double { get set }
    /// Set if saved visits couldn't be opened at launch.
    var loadError: String? { get }

    /// Saves on the phone and returns once it's on disk. Sync happens in the background.
    func logVisit(shopName: String, outcome: VisitOutcome, note: String, photo: Data?) async throws
    func syncNow()
    func retry(visitID: UUID)
    func photoURL(named fileName: String) -> URL?
}

extension VisitService {
    var hasSignal: Bool { deviceOnline && !simulateNoSignal }
}
