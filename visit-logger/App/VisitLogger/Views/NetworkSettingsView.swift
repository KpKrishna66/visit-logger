import SwiftUI

/// "Network test" panel. Binds only to NetworkSettingsViewModel.
struct NetworkSettingsView: View {
    @Bindable var viewModel: NetworkSettingsViewModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle("Simulate no signal", isOn: $viewModel.simulateNoSignal)
                    LabeledContent("Phone network", value: viewModel.phoneNetworkText)
                } footer: {
                    Text("Airplane mode works too. Both make the fake server unreachable.")
                }
                Section {
                    VStack(alignment: .leading) {
                        Text(viewModel.failureRateText)
                        Slider(value: $viewModel.serverFailureRate, in: 0...1, step: 0.05)
                    }
                } footer: {
                    Text("Even with signal, the fake server randomly fails this share of uploads, so you can watch retries.")
                }
            }
            .navigationTitle("Network test")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}
