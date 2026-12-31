import Fluent
import Foundation

/// New `communities` columns for the club-style header (tagline, tags,
/// last activity, uploaded-cover version) and the current title's type/season.
///
/// Registered BEFORE every migration that reads the `Community` model
/// (seeding, owner promotion): those select all model columns, so the columns
/// must exist first on any database where they're still pending.
struct AddCommunityHeaderFields: AsyncMigration {
    private static let fields: [(FieldKey, DatabaseSchema.DataType)] = [
        ("tagline", .string), ("tags", .string), ("last_activity_at", .datetime),
        ("cover_version", .int), ("current_type", .string), ("current_season", .int),
    ]

    func prepare(on database: any Database) async throws {
        // One column per ALTER: SQLite (local dev) rejects multi-column adds.
        for (key, type) in Self.fields {
            try await database.schema("communities").field(key, type).update()
        }
    }

    func revert(on database: any Database) async throws {
        for (key, _) in Self.fields {
            try await database.schema("communities").deleteField(key).update()
        }
    }
}

/// Club-style community home, round 2: uploaded covers, watch plans
/// (milestones tied to episodes with spoiler locks + per-member progress),
/// an Up next / Previously watched shelf, per-room unread markers, and
/// default starter rooms. Header columns live in `AddCommunityHeaderFields`.
struct AddCommunityClubFeatures: AsyncMigration {
    func prepare(on database: any Database) async throws {
        // One column per ALTER: SQLite (local dev) rejects multi-column adds.
        let milestoneFields: [(FieldKey, DatabaseSchema.DataType)] = [
            ("imdb_id", .string), ("season", .int), ("episode_start", .int),
            ("episode_end", .int), ("spoiler_locked", .bool), ("notified_at", .datetime),
        ]
        for (key, type) in milestoneFields {
            try await database.schema("community_milestones").field(key, type).update()
        }

        // Uploaded cover art lives in its own table so community list queries
        // never drag image blobs along.
        try await database.schema("community_covers")
            .id()
            .field("community_id", .uuid, .required, .references("communities", "id", onDelete: .cascade))
            .field("data", .data, .required)
            .field("updated_at", .datetime)
            .unique(on: "community_id")
            .create()

        // "I've watched this" — one row per member per milestone.
        try await database.schema("community_milestone_progress")
            .id()
            .field("milestone_id", .uuid, .required, .references("community_milestones", "id", onDelete: .cascade))
            .field("user_id", .uuid, .required, .references("users", "id", onDelete: .cascade))
            .field("created_at", .datetime)
            .unique(on: "milestone_id", "user_id")
            .create()

        // Up next / Previously watched shelf.
        try await database.schema("community_shelf_titles")
            .id()
            .field("community_id", .uuid, .required, .references("communities", "id", onDelete: .cascade))
            .field("imdb_id", .string, .required)
            .field("title", .string, .required)
            .field("year", .string)
            .field("poster_url", .string)
            .field("kind", .string, .required)
            .field("created_at", .datetime)
            .create()

        // Per-member "last read" stamp per chat room ("lobby" or a channel id).
        try await database.schema("community_read_markers")
            .id()
            .field("community_id", .uuid, .required, .references("communities", "id", onDelete: .cascade))
            .field("user_id", .uuid, .required, .references("users", "id", onDelete: .cascade))
            .field("channel_key", .string, .required)
            .field("last_read_at", .datetime, .required)
            .unique(on: "community_id", "user_id", "channel_key")
            .create()

        // Starter rooms for every community that hasn't built its own yet, so
        // no moderator ever faces an empty layout.
        let communities = try await Community.query(on: database).all()
        for community in communities {
            let communityID = try community.requireID()
            let existing = try await CommunityChannel.query(on: database)
                .filter(\.$community.$id == communityID)
                .count()
            guard existing == 0 else { continue }
            try await CommunityChannel.seedDefaults(for: communityID, on: database)
        }
    }

    func revert(on database: any Database) async throws {
        try await database.schema("community_read_markers").delete()
        try await database.schema("community_shelf_titles").delete()
        try await database.schema("community_milestone_progress").delete()
        try await database.schema("community_covers").delete()
        for key in ["imdb_id", "season", "episode_start", "episode_end", "spoiler_locked", "notified_at"] {
            try await database.schema("community_milestones").deleteField(FieldKey(stringLiteral: key)).update()
        }
    }
}
