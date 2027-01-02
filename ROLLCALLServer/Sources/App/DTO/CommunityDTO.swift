import Vapor

struct CommunityDTO: Content {
    let id: UUID
    let name: String
    let slug: String
    let description: String
    let category: String
    let coverColorHex: String
    let coverImageURL: String?
    let isOfficial: Bool
    let status: String
    let guidelines: String
    let memberCount: Int
    /// The caller's relationship to this community.
    let isMember: Bool
    let myRole: String?
    let hasAcceptedGuidelines: Bool
    /// One-line pitch under the name (nil until a moderator writes one).
    let tagline: String?
    /// Up to three genre/vibe pills.
    let tags: [String]
    /// Last chat message, post, or comment.
    let lastActivityAt: Date?
    /// Non-nil when a moderator uploaded cover art: fetch
    /// `/communities/:id/cover?v=<version>` instead of `coverImageURL`.
    let coverVersion: Int?
    /// The owner, for the "Moderated by" line. nil = unowned (official, no members yet).
    let moderatorID: UUID?
    let moderatorName: String?
    /// Only filled on single-community responses (never in lists).
    let moderatorAvatarBase64: String?
    /// False when the owner chose not to be shown; the moderator fields above
    /// are then nil for every caller.
    let showsModerator: Bool
    /// Moderator-written note pinned to the top of the community home.
    let welcomeMessage: String?
    /// What the community is watching now, for browse cards.
    let currentTitle: String?
    let currentPosterURL: String?

    init(_ community: Community, membership: CommunityMembership?,
         moderator: User? = nil, includeModeratorAvatar: Bool = false) throws {
        self.tagline = community.tagline
        self.welcomeMessage = community.welcomeMessage
        self.currentTitle = community.currentTitle
        self.currentPosterURL = community.currentPosterURL
        self.tags = community.tagList
        self.lastActivityAt = community.lastActivityAt
        self.coverVersion = community.coverVersion
        let showsModerator = community.hideModerator != true
        let shown = showsModerator ? moderator : nil
        self.showsModerator = showsModerator
        self.moderatorID = shown?.id
        self.moderatorName = shown?.displayName
        self.moderatorAvatarBase64 = includeModeratorAvatar
            ? shown?.avatarData?.base64EncodedString() : nil
        self.id = try community.requireID()
        self.name = community.name
        self.slug = community.slug
        self.description = community.description
        self.category = community.category
        self.coverColorHex = community.coverColorHex
        // Pick a random backdrop from the pool each response so covers rotate per reload
        // and differ per user; fall back to a single explicit image if set.
        let pool = (community.coverImagePool ?? "")
            .split(separator: ",")
            .map { String($0).trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        self.coverImageURL = pool.randomElement() ?? community.coverImageURL
        self.isOfficial = community.isOfficial
        self.status = community.status
        self.guidelines = community.guidelines
        self.memberCount = community.memberCount

        let active = membership?.status == CommunityMemberStatus.active.rawValue
        self.isMember = active
        self.myRole = active ? membership?.role : nil
        self.hasAcceptedGuidelines = membership?.acceptedGuidelinesAt != nil
    }
}

// MARK: - Proposals (Phase 1b)

/// A user-proposed community gathering votes to go live.
struct CommunityProposalDTO: Content {
    let id: UUID
    let name: String
    let description: String
    let category: String
    let coverColorHex: String
    let creatorName: String
    let votes: Int
    let required: Int
    let iVoted: Bool
    let isMine: Bool
    let createdAt: Date?
    /// Moderation review: "pending" | "approved" (nil = pending, predates review).
    let reviewStatus: String?
}

struct CreateCommunityProposalRequest: Content {
    let name: String
    let description: String
    let category: String?
}

/// Admin decision on a proposed community. The reason is relayed to the creator.
struct ReviewProposalRequest: Content {
    let approve: Bool
    let reason: String
}

/// Owner/moderator edit of the community header. Every field is optional —
/// only what's present changes. An empty `coverImageBase64` removes the
/// uploaded cover.
struct UpdateCommunityRequest: Content {
    let tagline: String?
    let description: String?
    let tags: [String]?
    let coverImageBase64: String?
    /// Empty string clears the pinned welcome note.
    let welcomeMessage: String?
    /// Owner only: whether the "Moderated by" line names them.
    let showsModerator: Bool?
}

struct CommunityReportRequest: Content {
    let reason: String
    /// "community" (default) | "user" | "message" | "post"
    let targetType: String?
    /// For user reports: the member being reported.
    let targetUserID: UUID?
}

// MARK: - Audio rooms

struct CommunityRoomDTO: Content {
    let id: UUID
    let title: String
    let status: String
    let hostID: UUID
    let hostName: String
    let isHost: Bool

    init(_ room: CommunityRoom, callerID: UUID) throws {
        self.id = try room.requireID()
        self.title = room.title
        self.status = room.status
        self.hostID = room.$host.id
        self.hostName = room.host.displayName
        self.isHost = room.$host.id == callerID
    }
}

struct CreateRoomRequest: Content {
    let title: String
}

/// Everything the client needs to connect to LiveKit for a room.
struct JoinRoomResponse: Content {
    let roomID: UUID
    let title: String
    let serverURL: String
    let token: String
    let canPublish: Bool
    /// True for the room host and community owners/moderators.
    let canModerate: Bool
    let hostID: UUID
}

// MARK: - Premiere Nights

struct MyPremiereDTO: Content {
    let id: UUID
    let movieTitle: String
    let imdbID: String?
    let posterURL: String?
    let startsAt: Date
    let communityID: UUID
    let communityName: String
}

struct CommunityEventDTO: Content {
    let id: UUID
    let movieTitle: String
    let imdbID: String?
    let posterURL: String?
    let startsAt: Date
    let hostName: String
    let goingCount: Int
    let isGoing: Bool
    /// Within the live window (start → +4h) right now.
    let isLive: Bool
    /// Caller may cancel it (planner or community moderator).
    let canDelete: Bool

    init(_ event: CommunityEvent, callerID: UUID, canModerate: Bool) throws {
        self.id = try event.requireID()
        self.movieTitle = event.movieTitle
        self.imdbID = event.imdbID
        self.posterURL = event.posterURL
        self.startsAt = event.startsAt
        self.hostName = event.creator.displayName
        self.goingCount = event.rsvps.count
        self.isGoing = event.rsvps.contains { $0.$user.id == callerID }
        let now = Date()
        self.isLive = event.startsAt <= now && now < event.startsAt.addingTimeInterval(CommunityEvent.liveWindow)
        self.canDelete = event.$creator.id == callerID || canModerate
    }
}

struct CreateCommunityEventRequest: Content {
    let movieTitle: String
    let imdbID: String?
    let posterURL: String?
    let startsAt: Date
}

// MARK: - Community board (forum)

/// A board post with its social counts, shaped for the caller.
struct CommunityPostDTO: Content {
    let id: UUID
    let title: String
    let body: String
    let authorID: UUID
    let authorName: String
    /// The author's community role ("owner"/"moderator") for flair; nil for members.
    let authorRole: String?
    let isPinned: Bool
    let likeCount: Int
    let commentCount: Int
    let likedByMe: Bool
    let isMine: Bool
    /// Caller may pin/remove any post here (community moderator/owner or app admin).
    let canModerate: Bool
    /// Optional movie attachment.
    let imdbID: String?
    let movieTitle: String?
    let movieYear: String?
    let moviePoster: String?
    /// Set once the author has edited the post.
    let editedAt: Date?
    let createdAt: Date?
}

struct CreateCommunityPostRequest: Content {
    let title: String
    let body: String
    /// Optional movie attachment (imdbID + movieTitle required together).
    let imdbID: String?
    let movieTitle: String?
    let movieYear: String?
    let moviePoster: String?
}

/// Author-only edit of title/body (attachment stays as posted).
struct EditCommunityPostRequest: Content {
    let title: String
    let body: String
}

struct CommunityPostCommentDTO: Content {
    let id: UUID
    /// Top-level comment this reply belongs to; nil for top-level comments.
    let parentID: UUID?
    let authorID: UUID
    let authorName: String
    let authorRole: String?
    let body: String
    let likeCount: Int
    let likedByMe: Bool
    let createdAt: Date?
    let isMine: Bool
    /// Author, community moderator/owner, or app admin.
    let canDelete: Bool
}

struct CreateCommunityPostCommentRequest: Content {
    let body: String
    /// Reply target: a top-level comment's id (replies-to-replies re-anchor to the root).
    let parentID: UUID?
}

/// A community member with their role, for the manage-members sheet.
struct CommunityMemberDTO: Content {
    let userID: UUID
    let displayName: String
    let name: String?
    let role: String
    let avatarBase64: String?
    let joinedAt: Date?
}

/// Owner-only role change: "moderator" or "member".
struct UpdateMemberRoleRequest: Content {
    let role: String
}

// MARK: - Community structure (Fable-style layout)

/// One chat channel. The implicit Lobby is serialized with a nil id — it
/// always exists and can't be renamed or deleted.
struct CommunityChannelDTO: Content {
    let id: UUID?
    let name: String
    let emoji: String
    let sortOrder: Int
    let messageCount: Int
    /// Messages from other members since the caller last opened the room.
    let unreadCount: Int
}

/// One discussion thread under a milestone (backed by a board post).
struct CommunityThreadDTO: Content {
    let postID: UUID
    let title: String
    let commentCount: Int
    /// Comments from other members since the caller last opened the thread.
    let newCount: Int
}

struct CommunityMilestoneDTO: Content {
    let id: UUID
    let title: String
    /// Optional "yyyy-MM-dd": the day the milestone opens (air date or schedule).
    let date: String?
    let sortOrder: Int
    let threads: [CommunityThreadDTO]
    /// Episode range for series watch plans.
    let season: Int?
    let episodeStart: Int?
    let episodeEnd: Int?
    /// Threads stay hidden until the member marks the milestone watched.
    let spoilerLocked: Bool
    let watchedByMe: Bool
    let watchedCount: Int
}

struct CurrentlyWatchingDTO: Content {
    let imdbID: String
    let title: String
    let year: String?
    let posterURL: String?
    /// "movie" | "series"
    let type: String?
    let season: Int?
    /// Wide backdrop art for the hero card.
    let backdropURL: String?
}

/// A queued or finished title on the community shelf.
struct CommunityShelfTitleDTO: Content {
    let id: UUID
    let imdbID: String
    let title: String
    let year: String?
    let posterURL: String?

    init(_ item: CommunityShelfTitle) throws {
        self.id = try item.requireID()
        self.imdbID = item.imdbID
        self.title = item.title
        self.year = item.year
        self.posterURL = item.posterURL
    }
}

/// The whole customizable layout of a community in one response.
struct CommunityStructureDTO: Content {
    let channels: [CommunityChannelDTO]
    let currentlyWatching: CurrentlyWatchingDTO?
    let milestones: [CommunityMilestoneDTO]
    let upNext: [CommunityShelfTitleDTO]
    let watched: [CommunityShelfTitleDTO]
    /// Active members, for "12 of 40 watched" progress.
    let memberCount: Int
    /// Caller is the owner or a moderator and may customize the layout.
    let canEdit: Bool
}

struct CreateChannelRequest: Content {
    let name: String
    let emoji: String?
}

struct UpdateChannelRequest: Content {
    let name: String?
    let emoji: String?
    let sortOrder: Int?
}

/// New top-to-bottom order for rooms or milestones.
struct ReorderRequest: Content {
    let ids: [UUID]
}

/// nil / empty imdbID clears the card.
struct SetCurrentlyWatchingRequest: Content {
    let imdbID: String?
}

struct CreateMilestoneRequest: Content {
    let title: String
    /// Optional "yyyy-MM-dd".
    let date: String?
    let spoilerLocked: Bool?
}

struct UpdateMilestoneRequest: Content {
    let title: String?
    let date: String?
    let sortOrder: Int?
    let spoilerLocked: Bool?
}

struct CreateThreadRequest: Content {
    let title: String
}

struct MarkRoomReadRequest: Content {
    /// nil = the Lobby.
    let channelID: UUID?
}

struct MilestoneProgressDTO: Content {
    let watchedByMe: Bool
    let watchedCount: Int
}

/// "I'm caught up through here" — marks that milestone and every one before
/// it watched. nil clears all of the caller's marks ("just starting").
struct WatchedThroughRequest: Content {
    let milestoneID: UUID?
}

/// One emoji's tally on a post, shaped for the caller.
struct PostReactionDTO: Content {
    let emoji: String
    let count: Int
    let mine: Bool
}

struct ToggleReactionRequest: Content {
    let emoji: String
}

/// A milestone that recently opened in one of the caller's communities and
/// that they haven't marked watched — the Home tab's nudge card.
struct CommunityNudgeDTO: Content {
    let communityID: UUID
    let communityName: String
    let milestoneID: UUID
    let milestoneTitle: String
    let showTitle: String?
    let posterURL: String?
    /// "yyyy-MM-dd"
    let date: String
}

struct AddShelfTitleRequest: Content {
    let imdbID: String
}

/// What the watch-plan sheet can offer for a picked title.
struct WatchPlanOptionsDTO: Content {
    let imdbID: String
    let title: String
    /// "movie" | "series"
    let type: String
    /// Series only.
    let totalSeasons: Int?
    /// Movies that belong to a film series: its name and film count.
    let collectionName: String?
    let collectionCount: Int?
}

/// Sets the community's current title and builds its milestones in one go.
struct CreateWatchPlanRequest: Content {
    let imdbID: String
    /// Series: which season to schedule (default 1).
    let season: Int?
    /// Series: episodes per milestone. 0 = the whole season in one milestone.
    let episodesPerMilestone: Int?
    /// Movies: true = one milestone per film in the title's collection.
    let wholeCollection: Bool?
    /// "airDates" | "weekly" | "daily" | "none" (default "weekly").
    let pace: String?
    /// "yyyy-MM-dd" the schedule starts (default today, UTC).
    let startDate: String?
    /// false = set the title only, leave milestones alone.
    let buildMilestones: Bool?
}

// MARK: - Community chat

struct CommunityMessageDTO: Content {
    let id: UUID
    let authorID: UUID
    let authorName: String
    let content: String
    let createdAt: Date?
    /// Convenience for history responses; live frames send false and the client
    /// compares `authorID` against its own user instead.
    let isMine: Bool

    init(id: UUID, authorID: UUID, authorName: String, content: String, createdAt: Date?, isMine: Bool) {
        self.id = id
        self.authorID = authorID
        self.authorName = authorName
        self.content = content
        self.createdAt = createdAt
        self.isMine = isMine
    }

    init(_ message: CommunityMessage, callerID: UUID) throws {
        self.id = try message.requireID()
        self.authorID = message.$user.id
        self.authorName = message.user.displayName
        self.content = message.content
        self.createdAt = message.createdAt
        self.isMine = message.$user.id == callerID
    }
}
