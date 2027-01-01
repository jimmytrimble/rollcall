import Vapor
import Fluent

/// A creator-defined text chat channel inside a community (Fable-club style).
/// Every community also has an implicit "Lobby" — messages with a nil
/// `channel_id` — which always exists and can't be deleted.
final class CommunityChannel: Model, @unchecked Sendable {
    static let schema = "community_channels"

    @ID(key: .id) var id: UUID?
    @Parent(key: "community_id") var community: Community
    @Field(key: "name") var name: String
    /// Single emoji shown as the channel icon.
    @Field(key: "emoji") var emoji: String
    @Field(key: "sort_order") var sortOrder: Int
    @Timestamp(key: "created_at", on: .create) var createdAt: Date?

    init() {}

    init(communityID: Community.IDValue, name: String, emoji: String, sortOrder: Int) {
        self.$community.id = communityID
        self.name = name
        self.emoji = emoji
        self.sortOrder = sortOrder
    }

    /// Starter rooms every community gets alongside the built-in Lobby.
    static let defaults: [(name: String, emoji: String)] = [
        ("Intros", "👋"),
        ("Recs", "🍿"),
    ]

    static func seedDefaults(for communityID: Community.IDValue, on db: any Database) async throws {
        for (index, room) in defaults.enumerated() {
            try await CommunityChannel(
                communityID: communityID, name: room.name, emoji: room.emoji, sortOrder: index
            ).save(on: db)
        }
    }
}

/// A dated stop on a community's watch schedule ("Week 1 · Dec 14"). Its
/// discussion threads are `CommunityPost`s carrying this milestone's id, so
/// comments, likes, and moderation all reuse the existing board machinery.
final class CommunityMilestone: Model, @unchecked Sendable {
    static let schema = "community_milestones"

    @ID(key: .id) var id: UUID?
    @Parent(key: "community_id") var community: Community
    @Field(key: "title") var title: String
    /// Optional display date, "yyyy-MM-dd".
    @OptionalField(key: "date") var date: String?
    @Field(key: "sort_order") var sortOrder: Int
    /// The title this milestone belongs to (set by generated watch plans).
    @OptionalField(key: "imdb_id") var imdbID: String?
    /// Episode range covered, for series plans.
    @OptionalField(key: "season") var season: Int?
    @OptionalField(key: "episode_start") var episodeStart: Int?
    @OptionalField(key: "episode_end") var episodeEnd: Int?
    /// When true, members must mark the milestone watched before its threads
    /// open (spoiler lock). nil = false.
    @OptionalField(key: "spoiler_locked") var spoilerLocked: Bool?
    /// Stamped when the "now open" push went out for a dated milestone.
    @OptionalField(key: "notified_at") var notifiedAt: Date?
    @Timestamp(key: "created_at", on: .create) var createdAt: Date?

    init() {}

    init(communityID: Community.IDValue, title: String, date: String?, sortOrder: Int) {
        self.$community.id = communityID
        self.title = title
        self.date = date
        self.sortOrder = sortOrder
    }
}

/// A member's "I've watched this" mark on a milestone — lifts its spoiler
/// lock for them and feeds the community progress count.
final class CommunityMilestoneProgress: Model, @unchecked Sendable {
    static let schema = "community_milestone_progress"

    @ID(key: .id) var id: UUID?
    @Parent(key: "milestone_id") var milestone: CommunityMilestone
    @Parent(key: "user_id") var user: User
    @Timestamp(key: "created_at", on: .create) var createdAt: Date?

    init() {}

    init(milestoneID: CommunityMilestone.IDValue, userID: User.IDValue) {
        self.$milestone.id = milestoneID
        self.$user.id = userID
    }
}

/// A title on the community shelf: queued ("up_next") or finished ("watched").
final class CommunityShelfTitle: Model, @unchecked Sendable {
    static let schema = "community_shelf_titles"
    static let upNext = "up_next"
    static let watched = "watched"

    @ID(key: .id) var id: UUID?
    @Parent(key: "community_id") var community: Community
    @Field(key: "imdb_id") var imdbID: String
    @Field(key: "title") var title: String
    @OptionalField(key: "year") var year: String?
    @OptionalField(key: "poster_url") var posterURL: String?
    @Field(key: "kind") var kind: String
    @Timestamp(key: "created_at", on: .create) var createdAt: Date?

    init() {}

    init(communityID: Community.IDValue, imdbID: String, title: String,
         year: String?, posterURL: String?, kind: String) {
        self.$community.id = communityID
        self.imdbID = imdbID
        self.title = title
        self.year = year
        self.posterURL = posterURL
        self.kind = kind
    }
}

/// Uploaded cover art for a community, kept out of the `communities` row.
final class CommunityCover: Model, @unchecked Sendable {
    static let schema = "community_covers"

    @ID(key: .id) var id: UUID?
    @Parent(key: "community_id") var community: Community
    @Field(key: "data") var data: Data
    @Timestamp(key: "updated_at", on: .update) var updatedAt: Date?

    init() {}

    init(communityID: Community.IDValue, data: Data) {
        self.$community.id = communityID
        self.data = data
    }
}

/// When a member last read one chat room. `channelKey` is "lobby" or the
/// channel's UUID string.
final class CommunityReadMarker: Model, @unchecked Sendable {
    static let schema = "community_read_markers"
    static let lobbyKey = "lobby"

    @ID(key: .id) var id: UUID?
    @Parent(key: "community_id") var community: Community
    @Parent(key: "user_id") var user: User
    @Field(key: "channel_key") var channelKey: String
    @Field(key: "last_read_at") var lastReadAt: Date

    init() {}

    init(communityID: Community.IDValue, userID: User.IDValue, channelKey: String, lastReadAt: Date) {
        self.$community.id = communityID
        self.$user.id = userID
        self.channelKey = channelKey
        self.lastReadAt = lastReadAt
    }

    static func key(for channelID: UUID?) -> String {
        channelID?.uuidString ?? lobbyKey
    }

    /// Key for a discussion thread (board post), for "N new" badges.
    static func key(forPost postID: UUID) -> String {
        "post:\(postID.uuidString)"
    }

    /// Stamps "read up to now" for one room. Best-effort: a lost race with a
    /// concurrent stamp is harmless.
    static func touch(communityID: UUID, userID: UUID, channelID: UUID?, on db: any Database) async {
        await touch(communityID: communityID, userID: userID, key: key(for: channelID), on: db)
    }

    static func touch(communityID: UUID, userID: UUID, key: String, on db: any Database) async {
        do {
            if let existing = try await CommunityReadMarker.query(on: db)
                .filter(\.$community.$id == communityID)
                .filter(\.$user.$id == userID)
                .filter(\.$channelKey == key)
                .first() {
                existing.lastReadAt = Date()
                try await existing.save(on: db)
            } else {
                try await CommunityReadMarker(
                    communityID: communityID, userID: userID, channelKey: key, lastReadAt: Date()
                ).save(on: db)
            }
        } catch {
            // Unique-constraint race or transient DB hiccup — unread counts self-heal.
        }
    }
}

/// One member's emoji reaction on a post (unique per post + user + emoji).
final class CommunityPostReaction: Model, @unchecked Sendable {
    static let schema = "community_post_reactions"
    /// The fixed reaction palette, in display order.
    static let allowed = ["😂", "😱", "😭", "🔥", "❤️", "🤯"]

    @ID(key: .id) var id: UUID?
    @Parent(key: "post_id") var post: CommunityPost
    @Parent(key: "user_id") var user: User
    @Field(key: "emoji") var emoji: String
    @Timestamp(key: "created_at", on: .create) var createdAt: Date?

    init() {}

    init(postID: CommunityPost.IDValue, userID: User.IDValue, emoji: String) {
        self.$post.id = postID
        self.$user.id = userID
        self.emoji = emoji
    }
}
