import Foundation
import Observation

/// The "Network test" panel: simulate no signal and a flaky server.
@MainActor
@Observable
final class NetworkSettingsViewModel {
    private let service: VisitService

    init(service: VisitService) {
        self.service = service
    }

    var simulateNoSignal: Bool {
        get { service.simulateNoSignal }
        set { service.simulateNoSignal = newValue }
    }

    var serverFailureRate: Double {
        get { service.serverFailureRate }
        set { service.serverFailureRate = min(max(newValue, 0), 1) }
    }

    var phoneNetworkText: String { service.deviceOnline ? "Connected" : "Offline" }

    var failureRateText: String {
        "Flaky server: \(Int((serverFailureRate * 100).rounded()))% of uploads fail"
    }
}
