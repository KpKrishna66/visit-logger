import SwiftUI

/// Screen 1: today's visits. Binds only to TodayViewModel.
struct TodayView: View {
    @Bindable var viewModel: TodayViewModel
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        NavigationStack {
            List {
                if let error = viewModel.loadError {
                    Text(error).foregroundStyle(.red)
                }
                Section {
                    ConnectionBanner(hasSignal: viewModel.hasSignal,
                                     title: viewModel.connectionTitle,
                                     detail: viewModel.connectionDetail)
                }
                Section {
                    ForEach(viewModel.rows) { row in
                        VisitRowView(row: row)
                            .swipeActions {
                                if row.canRetry {
                                    Button("Retry now") { viewModel.retry(row) }
                                        .tint(.orange)
                                }
                            }
                    }
                } header: {
                    Text(viewModel.summary)
                }
            }
            .overlay {
                if viewModel.isEmpty {
                    ContentUnavailableView("No visits yet today",
                                           systemImage: "storefront",
                                           description: Text("Tap + to log your first shop."))
                }
            }
            .refreshable { viewModel.refresh() }
            .navigationTitle("Today")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { viewModel.networkSettingsTapped() } label: {
                        Image(systemName: "antenna.radiowaves.left.and.right")
                    }
                    .accessibilityLabel("Network test settings")
                }
                ToolbarItem(placement: .primaryAction) {
                    Button { viewModel.addTapped() } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel("Log a visit")
                }
            }
            .sheet(isPresented: $viewModel.isShowingLogVisit) {
                LogVisitView(viewModel: viewModel.makeLogVisitViewModel())
            }
            .sheet(isPresented: $viewModel.isShowingNetworkSettings) {
                NetworkSettingsView(viewModel: viewModel.makeNetworkSettingsViewModel())
                    .presentationDetents([.medium])
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { viewModel.appBecameActive() }
        }
    }
}

private struct ConnectionBanner: View {
    let hasSignal: Bool
    let title: String
    let detail: String

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: hasSignal ? "wifi" : "wifi.slash")
                .foregroundStyle(hasSignal ? .green : .orange)
            VStack(alignment: .leading) {
                Text(title).font(.subheadline.bold())
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}
