import SwiftUI

/// One visit in the Today list. Binds only to VisitRowViewModel.
struct VisitRowView: View {
    let row: VisitRowViewModel

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            if let url = row.photoURL, let image = UIImage(contentsOfFile: url.path) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(width: 52, height: 52)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
            }
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(row.shopName).font(.headline)
                    Spacer()
                    Text(row.time, style: .time)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Text(row.outcomeText).font(.subheadline)
                if let note = row.note {
                    Text(note)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
                // Re-render every second so "Retry 3 in 8s" counts down.
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    let status = row.syncStatus(now: context.date)
                    Label(status.text, systemImage: status.systemImage)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(status.tone.color)
                }
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }
}

extension SyncStatusDescription.Tone {
    var color: Color {
        switch self {
        case .success: return .green
        case .inProgress: return .blue
        case .warning: return .orange
        }
    }
}
