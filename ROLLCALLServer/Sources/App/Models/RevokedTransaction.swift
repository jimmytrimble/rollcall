import Vapor
import Fluent

/// An App Store transaction Apple refunded or revoked. Its signed receipt stays
/// cryptographically valid forever, so the client verify endpoint checks this
/// table to stop a refunded purchase being replayed for premium.
final class RevokedTransaction: Model, @unchecked Sendable {
    static let schema = "revoked_transactions"

    @ID(key: .id) var id: UUID?
    @Field(key: "transaction_id") var transactionID: String
    @Timestamp(key: "created_at", on: .create) var createdAt: Date?

    init() {}

    init(transactionID: String) {
        self.transactionID = transactionID
    }
}

struct CreateRevokedTransaction: AsyncMigration {
    func prepare(on database: any Database) async throws {
        try await database.schema("revoked_transactions")
            .id()
            .field("transaction_id", .string, .required)
            .field("created_at", .datetime)
            .unique(on: "transaction_id")
            .create()
    }

    func revert(on database: any Database) async throws {
        try await database.schema("revoked_transactions").delete()
    }
}
