import PhotosUI
import SwiftUI

/// Screen 2: log a visit. Binds only to LogVisitViewModel.
struct LogVisitView: View {
    @State var viewModel: LogVisitViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var photoItem: PhotosPickerItem?
    @FocusState private var shopFieldFocused: Bool

    var body: some View {
        NavigationStack {
            Form {
                Section("Shop") {
                    TextField("Shop name", text: $viewModel.shopName)
                        .textInputAutocapitalization(.words)
                        .focused($shopFieldFocused)
                }
                Section("Outcome") {
                    Picker("Outcome", selection: $viewModel.outcome) {
                        ForEach(viewModel.outcomes, id: \.self) { outcome in
                            Text(outcome.label).tag(outcome)
                        }
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                }
                Section("Note") {
                    TextField("Anything worth remembering", text: $viewModel.note, axis: .vertical)
                        .lineLimit(3...6)
                }
                Section("Shop front photo (optional)") {
                    PhotosPicker(selection: $photoItem, matching: .images) {
                        Label(viewModel.photoButtonTitle, systemImage: "camera")
                    }
                    if let data = viewModel.photo, let image = UIImage(data: data) {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFit()
                            .frame(maxHeight: 200)
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                    }
                }
                if let error = viewModel.errorMessage {
                    Text(error).foregroundStyle(.red)
                }
            }
            .navigationTitle("Log a visit")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        Task {
                            if await viewModel.save() { dismiss() }
                        }
                    }
                    .disabled(!viewModel.canSave)
                }
            }
            .onAppear { shopFieldFocused = true }
            .onChange(of: photoItem) { _, item in
                Task {
                    // Loading picker data is a view/platform concern; the ViewModel just gets bytes.
                    let data = try? await item?.loadTransferable(type: Data.self)
                    viewModel.setPhoto(data)
                }
            }
        }
    }
}
