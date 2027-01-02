import Fluent

/// New `communities` columns: the moderator's pinned welcome note and the
/// current title's backdrop art. Registered BEFORE every migration that reads
/// the `Community` model, for the reason given on `AddCommunityHeaderFields`.
struct AddCommunityWelcomeFields: AsyncMigration {
    private static let fields: [FieldKey] = ["welcome_message", "current_backdrop_url"]

    func prepare(on database: any Database) async throws {
        // One column per ALTER: SQLite (local dev) rejects multi-column adds.
        for key in Self.fields {
            try await database.schema("communities").field(key, .string).update()
        }
    }

    func revert(on database: any Database) async throws {
        for key in Self.fields {
            try await database.schema("communities").deleteField(key).update()
        }
    }
}

/// One-tap emoji reactions on board posts / milestone threads.
struct AddCommunityEngagement: AsyncMigration {
    func prepare(on database: any Database) async throws {
        try await database.schema("community_post_reactions")
            .id()
            .field("post_id", .uuid, .required, .references("community_posts", "id", onDelete: .cascade))
            .field("user_id", .uuid, .required, .references("users", "id", onDelete: .cascade))
            .field("emoji", .string, .required)
            .field("created_at", .datetime)
            .unique(on: "post_id", "user_id", "emoji")
            .create()
    }

    func revert(on database: any Database) async throws {
        try await database.schema("community_post_reactions").delete()
    }
}

/// `communities.hide_moderator`: the owner opted out of the "Moderated by"
/// line. Nullable — nil/false means shown, which is the default. Registered
/// BEFORE every migration that reads the `Community` model (see
/// `AddCommunityHeaderFields`).
struct AddCommunityModeratorVisibility: AsyncMigration {
    func prepare(on database: any Database) async throws {
        try await database.schema("communities").field("hide_moderator", .bool).update()
    }

    func revert(on database: any Database) async throws {
        try await database.schema("communities").deleteField("hide_moderator").update()
    }
}
