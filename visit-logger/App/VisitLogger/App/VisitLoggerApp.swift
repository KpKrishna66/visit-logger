import SwiftUI

@main
struct VisitLoggerApp: App {
    /// Composition root: build the service once and hand it to the first ViewModel.
    @State private var todayViewModel = TodayViewModel(service: LiveVisitService())

    var body: some Scene {
        WindowGroup {
            TodayView(viewModel: todayViewModel)
        }
    }
}
