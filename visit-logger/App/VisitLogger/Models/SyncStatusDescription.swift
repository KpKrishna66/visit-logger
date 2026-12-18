import Foundation

/// How a visit's sync state should read on screen. Pure logic, so it's unit-tested
/// and the view model only maps `tone` to a colour and `systemImage` to an icon.
struct SyncStatusDescription: Equatable, Sendable {
    enum Tone: Equatable, Sendable { case success, inProgress, warning }

    let text: String
    let systemImage: String
    let tone: Tone

    init(visit: Visit, now: Date) {
        switch visit.syncStatus {
        case .synced:
            text = "Synced"
            systemImage = "checkmark.icloud.fill"
            tone = .success
        case .syncing:
            text = "Syncing…"
            systemImage = "arrow.triangle.2.circlepath.icloud"
            tone = .inProgress
        case .pending:
            text = "Saved on phone, waiting to sync"
            systemImage = "icloud.and.arrow.up"
            tone = .inProgress
        case .failed:
            let reason = visit.lastSyncError ?? "Failed"
            let seconds = visit.nextRetryAt.map { Int($0.timeIntervalSince(now).rounded(.up)) } ?? 0
            text = seconds > 0
                ? "\(reason). Retry \(visit.syncAttempts + 1) in \(seconds)s"
                : "\(reason). Retrying…"
            systemImage = "exclamationmark.icloud"
            tone = .warning
        }
    }
}
