import Vapor
import Fluent

/// The customizable, Fable-style layout of a community: creator-defined chat
/// channels, a "Currently watching" title, and dated milestones whose
/// discussion threads are board posts. Reading is open to any signed-in user
/// (it doubles as the pre-join preview); editing is owner/moderator only.
struct CommunityStructureController: RouteCollection {
    private static let maxChannels = 12
    private static let maxMilestones = 40
    private static let maxThreadsPerMilestone = 40

    func boot(routes: any RoutesBuilder) throws {
        let community = routes
            .grouped(UserToken.authenticator(), User.guardMiddleware())
            .grouped("communities", ":communityID")

        community.get("structure", use: structure)
        community.put("current", use: setCurrent)

        let channels = community.grouped("channels")
        channels.post(use: createChannel)
        channels.patch(":channelID", use: updateChannel)
        channels.delete(":channelID", use: deleteChannel)

        let milestones = community.grouped("milestones")
        milestones.post(use: createMilestone)
        milestones.patch(":milestoneID", use: updateMilestone)
        milestones.delete(":milestoneID", use: deleteMilestone)
        milestones.post(":milestoneID", "threads", use: createThread)
        milestones.post(":milestoneID", "watched", use: toggleWatched)
        milestones.put("order", use: reorderMilestones)
        milestones.post("watched-through", use: watchedThrough)
        channels.put("order", use: reorderChannels)

        community.post("read", use: markRead)
        community.get("watch-plan", "options", use: watchPlanOptions)
        community.post("watch-plan", use: createWatchPlan)
        community.post("shelf", use: addShelfTitle)
        community.delete("shelf", ":itemID", use: deleteShelfTitle)
    }

    // MARK: - Read

    @Sendable
    func structure(req: Request) async throws -> CommunityStructureDTO {
        let (community, membership, user) = try await load(req)
        let communityID = try community.requireID()
        let userID = try user.requireID()
        let isMember = membership?.status == CommunityMemberStatus.active.rawValue

        // Unread = other members' messages since the caller last opened the
        // room (or since they joined, for rooms they've never opened).
        var readAt: [String: Date] = [:]
        if isMember {
            let markers = try await CommunityReadMarker.query(on: req.db)
                .filter(\.$community.$id == communityID)
                .filter(\.$user.$id == userID)
                .all()
            for marker in markers { readAt[marker.channelKey] = marker.lastReadAt }
        }
        let joinedAt = membership?.createdAt ?? Date()
        func unread(_ channelID: UUID?) async throws -> Int {
            guard isMember else { return 0 }
            let since = readAt[CommunityReadMarker.key(for: channelID)] ?? joinedAt
            return try await CommunityMessage.query(on: req.db)
                .filter(\.$community.$id == communityID)
                .filter(\.$channel.$id == channelID)
                .filter(\.$user.$id != userID)
                .filter(\.$createdAt > since)
                .count()
        }

        // Channels, Lobby first. Counts are per-channel COUNT queries — the
        // channel cap keeps this a handful of cheap indexed counts.
        let channels = try await CommunityChannel.query(on: req.db)
            .filter(\.$community.$id == communityID)
            .sort(\.$sortOrder)
            .sort(\.$createdAt)
            .all()

        let lobbyCount = try await CommunityMessage.query(on: req.db)
            .filter(\.$community.$id == communityID)
            .filter(\.$channel.$id == nil)
            .count()
        var channelDTOs = [CommunityChannelDTO(
            id: nil, name: "Lobby", emoji: "🛋️", sortOrder: -1, messageCount: lobbyCount,
            unreadCount: try await unread(nil)
        )]
        for channel in channels {
            let count = try await CommunityMessage.query(on: req.db)
                .filter(\.$channel.$id == channel.requireID())
                .count()
            channelDTOs.append(CommunityChannelDTO(
                id: try channel.requireID(),
                name: channel.name,
                emoji: channel.emoji,
                sortOrder: channel.sortOrder,
                messageCount: count,
                unreadCount: try await unread(try channel.requireID())
            ))
        }

        // Milestones + their threads (posts), with comment counts.
        let milestones = try await CommunityMilestone.query(on: req.db)
            .filter(\.$community.$id == communityID)
            .sort(\.$sortOrder)
            .sort(\.$createdAt)
            .all()
        let threads = milestones.isEmpty ? [] : try await CommunityPost.query(on: req.db)
            .filter(\.$milestone.$id ~~ milestones.map { try $0.requireID() })
            .with(\.$comments)
            .sort(\.$createdAt)
            .all()
        let threadsByMilestone = Dictionary(grouping: threads) { $0.$milestone.id }

        // "I've watched this" marks: totals for progress, the caller's own for locks.
        let progress = milestones.isEmpty ? [] : try await CommunityMilestoneProgress.query(on: req.db)
            .filter(\.$milestone.$id ~~ milestones.map { try $0.requireID() })
            .all()
        var watchedCounts: [UUID: Int] = [:]
        var watchedByMe: Set<UUID> = []
        for mark in progress {
            watchedCounts[mark.$milestone.id, default: 0] += 1
            if mark.$user.id == userID { watchedByMe.insert(mark.$milestone.id) }
        }

        let milestoneDTOs = try milestones.map { milestone in
            let milestoneID = try milestone.requireID()
            let own = threadsByMilestone[milestoneID] ?? []
            return CommunityMilestoneDTO(
                id: milestoneID,
                title: milestone.title,
                date: milestone.date,
                sortOrder: milestone.sortOrder,
                threads: try own.map { post in
                    let postID = try post.requireID()
                    let since = readAt[CommunityReadMarker.key(forPost: postID)] ?? joinedAt
                    return CommunityThreadDTO(
                        postID: postID,
                        title: post.title,
                        commentCount: post.comments.count,
                        newCount: isMember ? post.comments.filter {
                            $0.$author.id != userID && ($0.createdAt ?? .distantPast) > since
                        }.count : 0
                    )
                },
                season: milestone.season,
                episodeStart: milestone.episodeStart,
                episodeEnd: milestone.episodeEnd,
                spoilerLocked: milestone.spoilerLocked ?? false,
                watchedByMe: watchedByMe.contains(milestoneID),
                watchedCount: watchedCounts[milestoneID] ?? 0
            )
        }

        let shelf = try await CommunityShelfTitle.query(on: req.db)
            .filter(\.$community.$id == communityID)
            .sort(\.$createdAt)
            .all()
        let upNext = try shelf.filter { $0.kind == CommunityShelfTitle.upNext }
            .map { try CommunityShelfTitleDTO($0) }
        // Most recently finished first.
        let watched = try shelf.filter { $0.kind == CommunityShelfTitle.watched }
            .reversed()
            .map { try CommunityShelfTitleDTO($0) }

        var current: CurrentlyWatchingDTO?
        if let imdbID = community.currentImdbID, let title = community.currentTitle {
            current = CurrentlyWatchingDTO(
                imdbID: imdbID,
                title: title,
                year: community.currentYear,
                posterURL: community.currentPosterURL,
                type: community.currentType,
                season: community.currentSeason,
                backdropURL: community.currentBackdropURL
            )
        }

        return CommunityStructureDTO(
            channels: channelDTOs,
            currentlyWatching: current,
            milestones: milestoneDTOs,
            upNext: upNext,
            watched: Array(watched.prefix(20)),
            memberCount: community.memberCount,
            canEdit: isModerator(membership)
        )
    }

    // MARK: - Currently watching

    @Sendable
    func setCurrent(req: Request) async throws -> CommunityStructureDTO {
        let (community, membership, _) = try await load(req)
        try requireModerator(membership)
        let body = try req.content.decode(SetCurrentlyWatchingRequest.self)

        let imdbID = body.imdbID?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if imdbID.isEmpty {
            // Finishing a title files it under "Previously watched".
            try await applyCurrent(nil, season: nil, backdropURL: nil, to: community, on: req.db)
        } else {
            let detail = try await resolveTitle(imdbID, req: req)
            try await applyCurrent(detail, season: nil, backdropURL: await backdrop(for: detail, req: req),
                                   to: community, on: req.db)
        }
        try await community.save(on: req.db)
        return try await structure(req: req)
    }

    // MARK: - Channels

    @Sendable
    func createChannel(req: Request) async throws -> CommunityChannelDTO {
        let (community, membership, _) = try await load(req)
        try requireModerator(membership)
        let communityID = try community.requireID()
        let body = try req.content.decode(CreateChannelRequest.self)

        let name = body.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (1...40).contains(name.count) else {
            throw Abort(.badRequest, reason: "Give the room a name (up to 40 characters).")
        }
        let emoji = Self.sanitizedEmoji(body.emoji)

        let count = try await CommunityChannel.query(on: req.db)
            .filter(\.$community.$id == communityID)
            .count()
        guard count < Self.maxChannels else {
            throw Abort(.badRequest, reason: "A theater can have up to \(Self.maxChannels) chat rooms.")
        }

        let channel = CommunityChannel(
            communityID: communityID, name: name, emoji: emoji, sortOrder: count
        )
        try await channel.save(on: req.db)
        return CommunityChannelDTO(
            id: try channel.requireID(), name: name, emoji: emoji,
            sortOrder: channel.sortOrder, messageCount: 0, unreadCount: 0
        )
    }

    @Sendable
    func updateChannel(req: Request) async throws -> HTTPStatus {
        let (community, membership, _) = try await load(req)
        try requireModerator(membership)
        let channel = try await findChannel(req, in: community)
        let body = try req.content.decode(UpdateChannelRequest.self)

        if let raw = body.name {
            let name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard (1...40).contains(name.count) else {
                throw Abort(.badRequest, reason: "Room names can be up to 40 characters.")
            }
            channel.name = name
        }
        if let emoji = body.emoji {
            channel.emoji = Self.sanitizedEmoji(emoji)
        }
        if let order = body.sortOrder {
            channel.sortOrder = max(0, min(order, Self.maxChannels))
        }
        try await channel.save(on: req.db)
        return .noContent
    }

    @Sendable
    func deleteChannel(req: Request) async throws -> HTTPStatus {
        let (community, membership, _) = try await load(req)
        try requireModerator(membership)
        let channel = try await findChannel(req, in: community)
        // Messages in the channel cascade-delete with it (FK onDelete).
        try await channel.delete(on: req.db)
        return .noContent
    }

    // MARK: - Milestones

    @Sendable
    func createMilestone(req: Request) async throws -> CommunityMilestoneDTO {
        let (community, membership, _) = try await load(req)
        try requireModerator(membership)
        let communityID = try community.requireID()
        let body = try req.content.decode(CreateMilestoneRequest.self)

        let title = body.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (1...60).contains(title.count) else {
            throw Abort(.badRequest, reason: "Give the milestone a title (up to 60 characters).")
        }
        let date = try Self.validatedDate(body.date)

        let count = try await CommunityMilestone.query(on: req.db)
            .filter(\.$community.$id == communityID)
            .count()
        guard count < Self.maxMilestones else {
            throw Abort(.badRequest, reason: "A theater can have up to \(Self.maxMilestones) milestones.")
        }

        let milestone = CommunityMilestone(
            communityID: communityID, title: title, date: date, sortOrder: count
        )
        milestone.imdbID = community.currentImdbID
        milestone.spoilerLocked = body.spoilerLocked ?? false
        try await milestone.save(on: req.db)
        return CommunityMilestoneDTO(
            id: try milestone.requireID(), title: title, date: date,
            sortOrder: milestone.sortOrder, threads: [],
            season: nil, episodeStart: nil, episodeEnd: nil,
            spoilerLocked: milestone.spoilerLocked ?? false,
            watchedByMe: false, watchedCount: 0
        )
    }

    @Sendable
    func updateMilestone(req: Request) async throws -> HTTPStatus {
        let (community, membership, _) = try await load(req)
        try requireModerator(membership)
        let milestone = try await findMilestone(req, in: community)
        let body = try req.content.decode(UpdateMilestoneRequest.self)

        if let raw = body.title {
            let title = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard (1...60).contains(title.count) else {
                throw Abort(.badRequest, reason: "Milestone titles can be up to 60 characters.")
            }
            milestone.title = title
        }
        if let raw = body.date {
            // Empty string clears the date chip.
            milestone.date = raw.isEmpty ? nil : try Self.validatedDate(raw)
        }
        if let order = body.sortOrder {
            milestone.sortOrder = max(0, min(order, Self.maxMilestones))
        }
        if let locked = body.spoilerLocked {
            milestone.spoilerLocked = locked
        }
        try await milestone.save(on: req.db)
        return .noContent
    }

    @Sendable
    func deleteMilestone(req: Request) async throws -> HTTPStatus {
        let (community, membership, _) = try await load(req)
        try requireModerator(membership)
        let milestone = try await findMilestone(req, in: community)
        // Threads survive as regular board posts (FK sets milestone_id NULL) —
        // deleting a schedule must never delete members' discussions.
        try await milestone.delete(on: req.db)
        return .noContent
    }

    /// Creates a discussion thread under a milestone — a board post authored
    /// by the moderator, so comments/likes/moderation all work as usual.
    @Sendable
    func createThread(req: Request) async throws -> CommunityThreadDTO {
        let (community, membership, user) = try await load(req)
        try requireModerator(membership)
        let milestone = try await findMilestone(req, in: community)
        let body = try req.content.decode(CreateThreadRequest.self)

        let title = body.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (1...80).contains(title.count) else {
            throw Abort(.badRequest, reason: "Give the thread a title (up to 80 characters).")
        }

        let existing = try await CommunityPost.query(on: req.db)
            .filter(\.$milestone.$id == milestone.requireID())
            .count()
        guard existing < Self.maxThreadsPerMilestone else {
            throw Abort(.badRequest, reason: "A milestone can have up to \(Self.maxThreadsPerMilestone) threads.")
        }

        let post = CommunityPost(
            communityID: try community.requireID(),
            authorID: try user.requireID(),
            title: title,
            body: ""
        )
        post.$milestone.id = try milestone.requireID()
        try await post.save(on: req.db)
        return CommunityThreadDTO(postID: try post.requireID(), title: title, commentCount: 0, newCount: 0)
    }

    // MARK: - Reordering

    @Sendable
    func reorderChannels(req: Request) async throws -> HTTPStatus {
        let (community, membership, _) = try await load(req)
        try requireModerator(membership)
        let ids = try req.content.decode(ReorderRequest.self).ids
        let channels = try await CommunityChannel.query(on: req.db)
            .filter(\.$community.$id == community.requireID())
            .all()
        for channel in channels {
            guard let index = ids.firstIndex(of: try channel.requireID()) else { continue }
            channel.sortOrder = index
            try await channel.save(on: req.db)
        }
        return .noContent
    }

    @Sendable
    func reorderMilestones(req: Request) async throws -> HTTPStatus {
        let (community, membership, _) = try await load(req)
        try requireModerator(membership)
        let ids = try req.content.decode(ReorderRequest.self).ids
        let milestones = try await CommunityMilestone.query(on: req.db)
            .filter(\.$community.$id == community.requireID())
            .all()
        for milestone in milestones {
            guard let index = ids.firstIndex(of: try milestone.requireID()) else { continue }
            milestone.sortOrder = index
            try await milestone.save(on: req.db)
        }
        return .noContent
    }

    // MARK: - Read markers & progress

    /// Stamps one chat room as read for the caller (clears its unread badge).
    @Sendable
    func markRead(req: Request) async throws -> HTTPStatus {
        let (community, membership, user) = try await load(req)
        guard membership?.status == CommunityMemberStatus.active.rawValue else { return .noContent }
        let body = try req.content.decode(MarkRoomReadRequest.self)
        await CommunityReadMarker.touch(
            communityID: try community.requireID(), userID: try user.requireID(),
            channelID: body.channelID, on: req.db
        )
        return .noContent
    }

    /// Toggles the caller's "I've watched this" on a milestone — lifts its
    /// spoiler lock for them and counts toward community progress.
    @Sendable
    func toggleWatched(req: Request) async throws -> MilestoneProgressDTO {
        let (community, membership, user) = try await load(req)
        guard membership?.status == CommunityMemberStatus.active.rawValue else {
            throw Abort(.forbidden, reason: "Join the community to track what you've watched.")
        }
        let milestone = try await findMilestone(req, in: community)
        let milestoneID = try milestone.requireID()
        let userID = try user.requireID()

        var watched: Bool
        if let existing = try await CommunityMilestoneProgress.query(on: req.db)
            .filter(\.$milestone.$id == milestoneID)
            .filter(\.$user.$id == userID)
            .first() {
            try await existing.delete(on: req.db)
            watched = false
        } else {
            do {
                try await CommunityMilestoneProgress(milestoneID: milestoneID, userID: userID).save(on: req.db)
            } catch where isConstraintViolation(error) {
                // Double-tap race — it's already recorded.
            }
            watched = true
        }
        let count = try await CommunityMilestoneProgress.query(on: req.db)
            .filter(\.$milestone.$id == milestoneID)
            .count()
        return MilestoneProgressDTO(watchedByMe: watched, watchedCount: count)
    }

    /// "I'm caught up through here": marks the given milestone and every one
    /// before it watched for the caller, and clears any marks after it. nil
    /// clears them all. One tap for someone joining mid-season.
    @Sendable
    func watchedThrough(req: Request) async throws -> CommunityStructureDTO {
        let (community, membership, user) = try await load(req)
        guard membership?.status == CommunityMemberStatus.active.rawValue else {
            throw Abort(.forbidden, reason: "Join the community to track what you've watched.")
        }
        let communityID = try community.requireID()
        let userID = try user.requireID()
        let body = try req.content.decode(WatchedThroughRequest.self)

        let milestones = try await CommunityMilestone.query(on: req.db)
            .filter(\.$community.$id == communityID)
            .sort(\.$sortOrder)
            .sort(\.$createdAt)
            .all()
        var watched: Set<UUID> = []
        if let target = body.milestoneID {
            guard let index = milestones.firstIndex(where: { $0.id == target }) else {
                throw Abort(.notFound)
            }
            watched = Set(try milestones[...index].map { try $0.requireID() })
        }

        let existing = try await CommunityMilestoneProgress.query(on: req.db)
            .filter(\.$milestone.$id ~~ milestones.map { try $0.requireID() })
            .filter(\.$user.$id == userID)
            .all()
        let already = Set(existing.map { $0.$milestone.id })
        for mark in existing where !watched.contains(mark.$milestone.id) {
            try await mark.delete(on: req.db)
        }
        for milestoneID in watched where !already.contains(milestoneID) {
            try await CommunityMilestoneProgress(milestoneID: milestoneID, userID: userID).save(on: req.db)
        }
        return try await structure(req: req)
    }

    // MARK: - Shelf (Up next / Previously watched)

    private static let maxUpNext = 10

    @Sendable
    func addShelfTitle(req: Request) async throws -> CommunityStructureDTO {
        let (community, membership, _) = try await load(req)
        try requireModerator(membership)
        let communityID = try community.requireID()
        let body = try req.content.decode(AddShelfTitleRequest.self)
        let detail = try await resolveTitle(body.imdbID, req: req)

        guard detail.imdbID != community.currentImdbID else {
            throw Abort(.badRequest, reason: "You're already watching that one.")
        }
        let queued = try await CommunityShelfTitle.query(on: req.db)
            .filter(\.$community.$id == communityID)
            .filter(\.$kind == CommunityShelfTitle.upNext)
            .all()
        guard !queued.contains(where: { $0.imdbID == detail.imdbID }) else {
            throw Abort(.badRequest, reason: "That title is already in Up next.")
        }
        guard queued.count < Self.maxUpNext else {
            throw Abort(.badRequest, reason: "Up next can hold \(Self.maxUpNext) titles — start one to make room.")
        }
        try await CommunityShelfTitle(
            communityID: communityID, imdbID: detail.imdbID, title: detail.title,
            year: detail.year, posterURL: (detail.poster == "N/A") ? nil : detail.poster,
            kind: CommunityShelfTitle.upNext
        ).save(on: req.db)
        return try await structure(req: req)
    }

    @Sendable
    func deleteShelfTitle(req: Request) async throws -> HTTPStatus {
        let (community, membership, _) = try await load(req)
        try requireModerator(membership)
        guard let itemID = req.parameters.get("itemID", as: UUID.self) else {
            throw Abort(.badRequest, reason: "Invalid itemID")
        }
        try await CommunityShelfTitle.query(on: req.db)
            .filter(\.$id == itemID)
            .filter(\.$community.$id == community.requireID())
            .delete()
        return .noContent
    }

    // MARK: - Watch plans

    /// What the plan sheet can offer for a title: seasons for a series, the
    /// film series a movie belongs to.
    @Sendable
    func watchPlanOptions(req: Request) async throws -> WatchPlanOptionsDTO {
        let (_, membership, _) = try await load(req)
        try requireModerator(membership)
        guard let imdbID = req.query[String.self, at: "imdbID"] else {
            throw Abort(.badRequest, reason: "Pick a title first.")
        }
        let detail = try await resolveTitle(imdbID, req: req)
        let isSeries = detail.type == "series"

        var collection: TMDbCollection?
        if !isSeries, let tmdb = try? TMDbService.make(for: req) {
            collection = try? await tmdb.collection(imdbID: detail.imdbID)
        }
        let films = collection?.parts.count ?? 0
        return WatchPlanOptionsDTO(
            imdbID: detail.imdbID,
            title: detail.title,
            type: isSeries ? "series" : "movie",
            totalSeasons: isSeries ? max(1, Int(detail.totalSeasons ?? "") ?? 1) : nil,
            collectionName: films >= 2 ? collection?.name : nil,
            collectionCount: films >= 2 ? films : nil
        )
    }

    /// One milestone-to-be, before anything touches the database.
    private struct PlannedMilestone {
        var title: String
        var date: String?
        var locked: Bool
        var season: Int?
        var episodeStart: Int?
        var episodeEnd: Int?
        var threads: [String]
    }

    /// Sets the current title and (re)builds the milestone schedule from it:
    /// episodes for a series, films for a collection, or a simple
    /// before/after pair for a single movie. The plan is computed in full
    /// before any write, so a lookup failure leaves the community untouched.
    @Sendable
    func createWatchPlan(req: Request) async throws -> CommunityStructureDTO {
        let (community, membership, user) = try await load(req)
        try requireModerator(membership)
        let communityID = try community.requireID()
        let body = try req.content.decode(CreateWatchPlanRequest.self)
        let detail = try await resolveTitle(body.imdbID, req: req)
        let isSeries = detail.type == "series"
        let season = isSeries ? max(1, body.season ?? 1) : nil

        let backdropURL = await backdrop(for: detail, req: req)
        guard body.buildMilestones ?? true else {
            try await applyCurrent(detail, season: season, backdropURL: backdropURL, to: community, on: req.db)
            return try await structure(req: req)
        }

        let pace = body.pace ?? "weekly"
        let start = Self.parseDay(try Self.validatedDate(body.startDate)) ?? Date()
        let today = Self.dayString(Date())
        /// Discussion day for the nth scheduled stop (0 = kickoff).
        func scheduled(_ step: Int) -> String? {
            switch pace {
            case "weekly": return Self.dayString(start.addingTimeInterval(Double(step) * 7 * 86_400))
            case "daily": return Self.dayString(start.addingTimeInterval(Double(step) * 86_400))
            default: return nil
            }
        }
        /// An air/release date only matters while it's still ahead of us.
        func upcoming(_ day: String?) -> String? {
            guard let day, (try? Self.validatedDate(day)) != nil, day >= today else { return nil }
            return day
        }

        var plan: [PlannedMilestone] = [PlannedMilestone(
            title: "Kickoff", date: scheduled(0), locked: false,
            threads: ["Hopes & predictions (no spoilers)"]
        )]
        let room = Self.maxMilestones - 1   // the kickoff takes one slot

        if isSeries, let season {
            let omdb = try OMDBService.make(for: req)
            let episodes = ((try? await omdb.season(imdbID: detail.imdbID, season: season))?.episodes ?? [])
                .filter { $0.number != nil }
                .sorted { ($0.number ?? 0) < ($1.number ?? 0) }
            guard !episodes.isEmpty else {
                throw Abort(.badRequest, reason: "We couldn't find episodes for season \(season) yet — try another season.")
            }
            // 0 = whole season in one milestone; otherwise N episodes each,
            // widened if the season wouldn't fit under the milestone cap.
            var per = body.episodesPerMilestone ?? 1
            if per <= 0 { per = episodes.count }
            per = min(per, Self.maxThreadsPerMilestone)
            while (episodes.count + per - 1) / per > room { per += 1 }

            var index = 0
            var step = 1
            while index < episodes.count {
                let group = Array(episodes[index..<min(index + per, episodes.count)])
                let first = group.first?.number ?? 0
                let last = group.last?.number ?? first
                let title: String
                if group.count == episodes.count, episodes.count > 1 {
                    title = "Season \(season)"
                } else if first == last {
                    title = "Episode \(first)"
                } else {
                    title = "Episodes \(first)–\(last)"
                }
                plan.append(PlannedMilestone(
                    title: title,
                    date: pace == "airDates" ? upcoming(group.last?.released) : scheduled(step),
                    locked: true,
                    season: season, episodeStart: first, episodeEnd: last,
                    threads: group.map { String("E\($0.number ?? 0) · \($0.title)".prefix(80)) }
                ))
                index += per
                step += 1
            }
        } else if body.wholeCollection == true,
                  let tmdb = try? TMDbService.make(for: req),
                  let collection = try? await tmdb.collection(imdbID: detail.imdbID),
                  collection.parts.count >= 2 {
            for (offset, film) in collection.parts.prefix(room).enumerated() {
                plan.append(PlannedMilestone(
                    title: String(film.title.prefix(60)),
                    date: pace == "airDates" ? upcoming(film.releaseDate) : scheduled(offset + 1),
                    locked: true,
                    threads: ["What did you think?"]
                ))
            }
        } else {
            plan.append(PlannedMilestone(
                title: "Spoiler talk",
                date: pace == "airDates" ? upcoming(Self.omdbReleaseDay(detail.released)) : scheduled(1),
                locked: true,
                threads: ["What did you think?", "Favorite scenes & moments", "The ending"]
            ))
        }

        // Out with the old schedule: empty threads vanish, ones with real
        // discussion move to the board (the milestone FK nulls on delete).
        let old = try await CommunityMilestone.query(on: req.db)
            .filter(\.$community.$id == communityID)
            .all()
        if !old.isEmpty {
            let oldThreads = try await CommunityPost.query(on: req.db)
                .filter(\.$milestone.$id ~~ old.map { try $0.requireID() })
                .with(\.$comments)
                .all()
            for thread in oldThreads where thread.comments.isEmpty {
                try await thread.delete(on: req.db)
            }
            for milestone in old {
                try await milestone.delete(on: req.db)
            }
        }

        try await applyCurrent(detail, season: season, backdropURL: backdropURL, to: community, on: req.db)

        let authorID = try user.requireID()
        for (order, planned) in plan.enumerated() {
            let milestone = CommunityMilestone(
                communityID: communityID, title: planned.title, date: planned.date, sortOrder: order
            )
            milestone.imdbID = detail.imdbID
            milestone.season = planned.season
            milestone.episodeStart = planned.episodeStart
            milestone.episodeEnd = planned.episodeEnd
            milestone.spoilerLocked = planned.locked
            try await milestone.save(on: req.db)
            for thread in planned.threads {
                let post = CommunityPost(
                    communityID: communityID, authorID: authorID, title: thread, body: ""
                )
                post.$milestone.id = try milestone.requireID()
                try await post.save(on: req.db)
            }
        }
        return try await structure(req: req)
    }

    /// Swaps the community's current title. The outgoing one is filed under
    /// "Previously watched"; the incoming one leaves the shelf. nil clears it.
    private func applyCurrent(
        _ detail: OMDBMovieDetail?, season: Int?, backdropURL: String?,
        to community: Community, on db: any Database
    ) async throws {
        let communityID = try community.requireID()
        if let oldID = community.currentImdbID, let oldTitle = community.currentTitle,
           oldID != detail?.imdbID {
            let already = try await CommunityShelfTitle.query(on: db)
                .filter(\.$community.$id == communityID)
                .filter(\.$kind == CommunityShelfTitle.watched)
                .filter(\.$imdbID == oldID)
                .count()
            if already == 0 {
                try await CommunityShelfTitle(
                    communityID: communityID, imdbID: oldID, title: oldTitle,
                    year: community.currentYear, posterURL: community.currentPosterURL,
                    kind: CommunityShelfTitle.watched
                ).save(on: db)
            }
        }
        if let detail {
            try await CommunityShelfTitle.query(on: db)
                .filter(\.$community.$id == communityID)
                .filter(\.$imdbID == detail.imdbID)
                .delete()
            community.currentImdbID = detail.imdbID
            community.currentTitle = detail.title
            community.currentYear = detail.year
            community.currentPosterURL = (detail.poster == "N/A") ? nil : detail.poster
            community.currentType = detail.type == "series" ? "series" : "movie"
            community.currentSeason = season
            community.currentBackdropURL = backdropURL
        } else {
            community.currentBackdropURL = nil
            community.currentImdbID = nil
            community.currentTitle = nil
            community.currentYear = nil
            community.currentPosterURL = nil
            community.currentType = nil
            community.currentSeason = nil
        }
        try await community.save(on: db)
    }

    /// Wide backdrop art for the hero card. Purely decorative, so any failure
    /// (no TMDb key, no match) just means the card falls back to the poster.
    private func backdrop(for detail: OMDBMovieDetail, req: Request) async -> String? {
        guard let tmdb = try? TMDbService.make(for: req) else { return nil }
        return (try? await tmdb.backdropURLs(query: detail.title, limit: 1))?.first
    }

    /// Resolves a title server-side so cards can't be spoofed with arbitrary text.
    private func resolveTitle(_ raw: String, req: Request) async throws -> OMDBMovieDetail {
        let imdbID = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !imdbID.isEmpty, imdbID.count <= 32 else {
            throw Abort(.badRequest, reason: "That title ID doesn't look right.")
        }
        let omdb = try OMDBService.make(for: req)
        guard let detail = try? await OMDBDetailCache.shared.detail(for: imdbID, using: omdb) else {
            throw Abort(.badRequest, reason: "We couldn't find that title — try picking it from search again.")
        }
        return detail
    }

    // MARK: - Helpers

    private static let dayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "UTC")
        return formatter
    }()

    static func dayString(_ date: Date) -> String { dayFormatter.string(from: date) }

    private static func parseDay(_ raw: String?) -> Date? {
        raw.flatMap { dayFormatter.date(from: $0) }
    }

    /// OMDB detail release dates look like "16 Jul 2010" → "2010-07-16".
    private static func omdbReleaseDay(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let formatter = DateFormatter()
        formatter.dateFormat = "dd MMM yyyy"
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "UTC")
        return formatter.date(from: raw).map { dayString($0) }
    }

    private static func sanitizedEmoji(_ raw: String?) -> String {
        let trimmed = (raw ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= 4 else { return "💬" }
        return trimmed
    }

    /// Accepts only "yyyy-MM-dd"; nil passes through.
    private static func validatedDate(_ raw: String?) throws -> String? {
        guard let raw, !raw.isEmpty else { return nil }
        guard raw.range(of: "^\\d{4}-\\d{2}-\\d{2}$", options: .regularExpression) != nil else {
            throw Abort(.badRequest, reason: "That date doesn't look right.")
        }
        return raw
    }

    private func isModerator(_ membership: CommunityMembership?) -> Bool {
        guard membership?.status == CommunityMemberStatus.active.rawValue else { return false }
        return membership?.role == CommunityRole.owner.rawValue
            || membership?.role == CommunityRole.moderator.rawValue
    }

    private func requireModerator(_ membership: CommunityMembership?) throws {
        guard isModerator(membership) else {
            throw Abort(.forbidden, reason: "Only the owner or a moderator can customize this theater.")
        }
    }

    private func findChannel(_ req: Request, in community: Community) async throws -> CommunityChannel {
        guard let channelID = req.parameters.get("channelID", as: UUID.self) else {
            throw Abort(.badRequest, reason: "Invalid channelID")
        }
        guard let channel = try await CommunityChannel.query(on: req.db)
            .filter(\.$id == channelID)
            .filter(\.$community.$id == community.requireID())
            .first() else {
            throw Abort(.notFound)
        }
        return channel
    }

    private func findMilestone(_ req: Request, in community: Community) async throws -> CommunityMilestone {
        guard let milestoneID = req.parameters.get("milestoneID", as: UUID.self) else {
            throw Abort(.badRequest, reason: "Invalid milestoneID")
        }
        guard let milestone = try await CommunityMilestone.query(on: req.db)
            .filter(\.$id == milestoneID)
            .filter(\.$community.$id == community.requireID())
            .first() else {
            throw Abort(.notFound)
        }
        return milestone
    }

    private func load(_ req: Request) async throws -> (Community, CommunityMembership?, User) {
        let user = try req.auth.require(User.self)
        let userID = try user.requireID()
        guard let communityID = req.parameters.get("communityID", as: UUID.self) else {
            throw Abort(.badRequest, reason: "Invalid communityID")
        }
        guard let community = try await Community.find(communityID, on: req.db) else {
            throw Abort(.notFound)
        }
        let membership = try await CommunityMembership.query(on: req.db)
            .filter(\.$community.$id == communityID)
            .filter(\.$user.$id == userID)
            .first()
        return (community, membership, user)
    }
}
