import Foundation

/// What happened at the shop.
enum VisitOutcome: String, Codable, CaseIterable, Sendable {
    case orderPlaced
    case followUp
    case noSale
    case shopClosed

    var label: String {
        switch self {
        case .orderPlaced: return "Order placed"
        case .followUp: return "Follow up"
        case .noSale: return "No sale"
        case .shopClosed: return "Shop closed"
        }
    }
}

/// Where a visit is in its trip to the server.
enum SyncStatus: String, Codable, Sendable {
    /// Saved on the phone, not sent yet.
    case pending
    /// An upload is in flight right now.
    case syncing
    /// The server has confirmed it.
    case synced
    /// The last attempt failed; it will be retried at `nextRetryAt`.
    case failed
}

struct Visit: Identifiable, Codable, Equatable, Sendable {
    /// Generated on the phone. The server uses it as an idempotency key, so sending
    /// the same visit twice (e.g. the app died mid-upload) never creates a duplicate.
    let id: UUID
    var shopName: String
    var outcome: VisitOutcome
    var note: String
    let createdAt: Date
    /// File name of the shop-front photo inside the app's photo folder, if any.
    var photoFileName: String?

    var syncStatus: SyncStatus
    var syncAttempts: Int
    var lastSyncError: String?
    var nextRetryAt: Date?
    var syncedAt: Date?

    init(
        id: UUID = UUID(),
        shopName: String,
        outcome: VisitOutcome,
        note: String,
        createdAt: Date = Date(),
        photoFileName: String? = nil
    ) {
        self.id = id
        self.shopName = shopName
        self.outcome = outcome
        self.note = note
        self.createdAt = createdAt
        self.photoFileName = photoFileName
        self.syncStatus = .pending
        self.syncAttempts = 0
        self.lastSyncError = nil
        self.nextRetryAt = nil
        self.syncedAt = nil
    }

    var isSynced: Bool { syncStatus == .synced }
}

/// What actually goes over the wire. Sync bookkeeping stays on the phone.
struct VisitPayload: Codable, Equatable, Sendable {
    let id: UUID
    let shopName: String
    let outcome: VisitOutcome
    let note: String
    let createdAt: Date
    let hasPhoto: Bool

    init(_ visit: Visit) {
        id = visit.id
        shopName = visit.shopName
        outcome = visit.outcome
        note = visit.note
        createdAt = visit.createdAt
        hasPhoto = visit.photoFileName != nil
    }
}
