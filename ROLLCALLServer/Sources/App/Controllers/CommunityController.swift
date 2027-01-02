import Vapor
import Fluent

/// Communities (Phase 1 / Milestone 1): browse live communities, join/leave, and accept
/// guidelines. Chat, posts, moderation, and watch parties land in later milestones.
/// Free with limits — joining is capped for free accounts.
struct CommunityController: RouteCollection {
    /// Free accounts can be an active member of at most this many communities.
    static let freeJoinLimit = 5

    /// A representative title per official community, used to fetch a TMDb backdrop for
    /// the cover (resolved lazily and cached in `coverImageURL`). TMDb images are
    /// attributed in the app's legal/about screens.
    static let backdropQueries: [String: String] = [
        "marvel":        "The Avengers",
        "star-wars":     "Star Wars",
        "hunger-games":  "The Hunger Games",
        "silo":          "Silo",
        "rom-coms":      "Crazy Rich Asians",
        "horror":        "The Conjuring",
        "comedy":        "Superbad",
        "sci-fi":        "Interstellar",
        "thriller":      "Gone Girl",
        "anime":         "Spirited Away",
        "a24-indie":     "Everything Everywhere All at Once",
        "classics":      "Casablanca",
    ]

    func boot(routes: any RoutesBuilder) throws {
        let protected = routes
            .grouped(UserToken.authenticator(), User.guardMiddleware())
            .grouped("communities")

        // Cover art is fetched by plain image loaders (no auth header). The
        // bytes are the same public art every member already sees.
        routes.grouped("communities").get(":communityID", "cover", use: cover)

        protected.get(use: list)
        protected.patch(":communityID", use: update)
        protected.get("suggested", use: suggested)
        protected.get("proposed", use: proposed)
        protected.get("nudges", use: nudges)
        protected.post(use: propose)
        protected.post(":communityID", "vote", use: voteProposal)
        protected.post(":communityID", "review", use: reviewProposal)
        protected.delete(":communityID", use: withdrawProposal)
        protected.get(":communityID", use: get)
        protected.post(":communityID", "join", use: join)
        protected.post(":communityID", "leave", use: leave)
        protected.post(":communityID", "accept-guidelines", use: acceptGuidelines)
        // Each report emails and notifies the admins.
        protected.grouped(RateLimitMiddleware(limit: 5, window: 60, scope: "community-report", perUser: true))
            .post(":communityID", "report", use: report)
        protected.post(":communityID", "members", ":userID", "ban", use: banMember)
    }

    // MARK: - Listing

    @Sendable
    func list(req: Request) async throws -> [CommunityDTO] {
        let user = try req.auth.require(User.self)
        let userID = try user.requireID()

        var query = Community.query(on: req.db)
            .filter(\.$status == CommunityStatus.live.rawValue)
        if let category = req.query[String.self, at: "category"], !category.isEmpty {
            query = query.filter(\.$category == category)
        }
        if let q = req.query[String.self, at: "q"]?.trimmingCharacters(in: .whitespacesAndNewlines),
           !q.isEmpty {
            query = query.filter(\.$name ~~ q)
        }

        let communities = try await query
            .sort(\.$memberCount, .descending)
            .sort(\.$name)
            .limit(100)
            .all()
        await backfillCovers(communities, on: req)

        let ids = communities.compactMap { $0.id }
        let memberships = try await CommunityMembership.query(on: req.db)
            .filter(\.$user.$id == userID)
            .filter(\.$community.$id ~~ ids)
            .all()
        let byCommunity = Dictionary(
            memberships.map { ($0.$community.id, $0) },
            uniquingKeysWith: { first, _ in first }
        )

        let owners = try await Self.owners(of: ids, on: req.db)
        return try communities.map {
            let id = try $0.requireID()
            return try CommunityDTO($0, membership: byCommunity[id], moderator: owners[id])
        }
    }

    // MARK: - Suggested (by interests)

    /// Communities to suggest on the Theaters tab: live communities the caller hasn't
    /// joined, prioritizing ones that match their interest tags, then popular ones.
    @Sendable
    func suggested(req: Request) async throws -> [CommunityDTO] {
        let user = try req.auth.require(User.self)
        let userID = try user.requireID()
        let interests = InterestTags.parse(user.interests).map { $0.lowercased() }

        let live = try await Community.query(on: req.db)
            .filter(\.$status == CommunityStatus.live.rawValue)
            .all()
        let joined = try await CommunityMembership.query(on: req.db)
            .filter(\.$user.$id == userID)
            .filter(\.$status == CommunityMemberStatus.active.rawValue)
            .all()
        let joinedIDs = Set(joined.map { $0.$community.id })

        func matchesInterests(_ c: Community) -> Bool {
            guard !interests.isEmpty else { return false }
            let name = c.name.lowercased()
            let category = c.category.lowercased()
            return interests.contains { tag in
                name.contains(tag) || category.contains(tag) || tag.contains(name)
            }
        }

        let candidates = live.filter { !joinedIDs.contains((try? $0.requireID()) ?? UUID()) }
        var ranked = candidates.filter(matchesInterests).sorted { $0.memberCount > $1.memberCount }

        // Fill with popular (non-matching) communities so the section is never empty.
        if ranked.count < 6 {
            let rankedIDs = Set(ranked.compactMap { $0.id })
            let filler = candidates
                .filter { !rankedIDs.contains((try? $0.requireID()) ?? UUID()) }
                .sorted { $0.memberCount > $1.memberCount }
            ranked.append(contentsOf: filler.prefix(6 - ranked.count))
        }

        let result = Array(ranked.prefix(12))
        await backfillCovers(result, on: req)
        let owners = try await Self.owners(of: result.compactMap { $0.id }, on: req.db)
        return try result.map {
            try CommunityDTO($0, membership: nil, moderator: owners[try $0.requireID()])
        }
    }

    // MARK: - Nudges (Home tab)

    /// Milestones that opened in the last few days in the caller's communities
    /// and that they haven't marked watched yet. Newest first, at most three.
    @Sendable
    func nudges(req: Request) async throws -> [CommunityNudgeDTO] {
        let user = try req.auth.require(User.self)
        let userID = try user.requireID()

        let memberships = try await CommunityMembership.query(on: req.db)
            .filter(\.$user.$id == userID)
            .filter(\.$status == CommunityMemberStatus.active.rawValue)
            .all()
        let communityIDs = memberships.map { $0.$community.id }
        guard !communityIDs.isEmpty else { return [] }

        let now = Date()
        let days = (0...2).map {
            CommunityStructureController.dayString(now.addingTimeInterval(Double(-$0) * 86_400))
        }
        let milestones = try await CommunityMilestone.query(on: req.db)
            .filter(\.$community.$id ~~ communityIDs)
            .filter(\.$date ~~ days)
            .with(\.$community)
            .all()
        guard !milestones.isEmpty else { return [] }

        let watched = Set(try await CommunityMilestoneProgress.query(on: req.db)
            .filter(\.$milestone.$id ~~ milestones.map { try $0.requireID() })
            .filter(\.$user.$id == userID)
            .all()
            .map { $0.$milestone.id })

        return try milestones
            .filter { milestone in
                guard let id = milestone.id, !watched.contains(id),
                      milestone.community.status == CommunityStatus.live.rawValue else { return false }
                // Dated on (or before) its creation day = it was never "closed",
                // so there's no opening to announce (e.g. the Kickoff).
                if let created = milestone.createdAt,
                   CommunityStructureController.dayString(created) >= (milestone.date ?? "") { return false }
                return true
            }
            .sorted { ($0.date ?? "") > ($1.date ?? "") }
            .prefix(3)
            .map { milestone in
                CommunityNudgeDTO(
                    communityID: milestone.$community.id,
                    communityName: milestone.community.name,
                    milestoneID: try milestone.requireID(),
                    milestoneTitle: milestone.title,
                    showTitle: milestone.community.currentTitle,
                    posterURL: milestone.community.currentPosterURL,
                    date: milestone.date ?? ""
                )
            }
    }

    // MARK: - Detail

    @Sendable
    func get(req: Request) async throws -> CommunityDTO {
        let (community, membership, _) = try await load(req)
        await backfillCovers([community], on: req)
        return try await dto(community, membership, on: req.db)
    }

    // MARK: - Header editing (owner / moderators)

    private static let maxCoverBytes = 600_000

    /// Edits the club header: tagline, description, tags, cover art. Only the
    /// fields present in the body change.
    @Sendable
    func update(req: Request) async throws -> CommunityDTO {
        let (community, membership, _) = try await load(req)
        let isMod = membership?.status == CommunityMemberStatus.active.rawValue
            && (membership?.role == CommunityRole.owner.rawValue
                || membership?.role == CommunityRole.moderator.rawValue)
        guard isMod else {
            throw Abort(.forbidden, reason: "Only the owner or a moderator can edit this community.")
        }
        let communityID = try community.requireID()
        let body = try req.content.decode(UpdateCommunityRequest.self)

        if let raw = body.tagline {
            let tagline = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard tagline.count <= 80 else {
                throw Abort(.badRequest, reason: "Keep the tagline to 80 characters.")
            }
            community.tagline = tagline.isEmpty ? nil : tagline
        }
        if let raw = body.description {
            let description = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard (10...300).contains(description.count) else {
                throw Abort(.badRequest, reason: "Describe the community in 10–300 characters.")
            }
            community.description = description
        }
        if let raw = body.tags {
            var seen = Set<String>()
            let tags = raw
                .map { $0.replacingOccurrences(of: ",", with: " ").trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty && seen.insert($0.lowercased()).inserted }
            guard tags.count <= 3, tags.allSatisfy({ $0.count <= 20 }) else {
                throw Abort(.badRequest, reason: "Pick up to 3 tags, 20 characters each.")
            }
            community.tags = tags.isEmpty ? nil : tags.joined(separator: ",")
        }
        if let shows = body.showsModerator, shows != (community.hideModerator != true) {
            // It's the owner's name on the line, so only they decide.
            guard membership?.role == CommunityRole.owner.rawValue else {
                throw Abort(.forbidden, reason: "Only the owner can change whether they're shown.")
            }
            community.hideModerator = !shows
        }
        if let raw = body.welcomeMessage {
            let welcome = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard welcome.count <= 280 else {
                throw Abort(.badRequest, reason: "Keep the welcome note to 280 characters.")
            }
            community.welcomeMessage = welcome.isEmpty ? nil : welcome
        }
        let text = [community.tagline ?? "", community.description, community.tags ?? "",
                    community.welcomeMessage ?? ""].joined(separator: " ")
        if ChatContentFilter.firstViolation(in: text) != nil {
            throw Abort(.badRequest, reason: "Some of that wording isn't allowed here.")
        }

        if let base64 = body.coverImageBase64 {
            let existing = try await CommunityCover.query(on: req.db)
                .filter(\.$community.$id == communityID)
                .first()
            if base64.isEmpty {
                try await existing?.delete(on: req.db)
                community.coverVersion = nil
            } else {
                guard let data = Data(base64Encoded: base64), !data.isEmpty,
                      data.count <= Self.maxCoverBytes,
                      data.starts(with: [0xFF, 0xD8]) else {   // JPEG only
                    throw Abort(.badRequest, reason: "That image didn't work — try a different photo.")
                }
                if let existing {
                    existing.data = data
                    try await existing.save(on: req.db)
                } else {
                    try await CommunityCover(communityID: communityID, data: data).save(on: req.db)
                }
                community.coverVersion = (community.coverVersion ?? 0) + 1
            }
        }

        try await community.save(on: req.db)
        return try await dto(community, membership, on: req.db)
    }

    /// Serves the uploaded cover (JPEG). The client cache-busts with `?v=`.
    @Sendable
    func cover(req: Request) async throws -> Response {
        guard let communityID = req.parameters.get("communityID", as: UUID.self),
              let cover = try await CommunityCover.query(on: req.db)
                .filter(\.$community.$id == communityID)
                .first() else {
            throw Abort(.notFound)
        }
        var headers = HTTPHeaders()
        headers.contentType = .jpeg
        headers.replaceOrAdd(name: .cacheControl, value: "public, max-age=31536000, immutable")
        return Response(status: .ok, headers: headers, body: .init(data: cover.data))
    }

    // MARK: - Join / leave

    @Sendable
    func join(req: Request) async throws -> CommunityDTO {
        let (community, existing, user) = try await load(req)
        let userID = try user.requireID()

        guard community.status == CommunityStatus.live.rawValue else {
            throw Abort(.badRequest, reason: "This community isn't live yet")
        }
        if let existing {
            if existing.status == CommunityMemberStatus.banned.rawValue {
                throw Abort(.forbidden, reason: "You can't join this community")
            }
            return try await dto(community, existing, on: req.db)   // already a member
        }

        if !user.isPremium {
            let count = try await CommunityMembership.query(on: req.db)
                .filter(\.$user.$id == userID)
                .filter(\.$status == CommunityMemberStatus.active.rawValue)
                .count()
            guard count < Self.freeJoinLimit else {
                // 402: the fix is upgrading, not permissions.
                throw Abort(.paymentRequired,
                            reason: "Free accounts can join up to \(Self.freeJoinLimit) communities. Go Premium for unlimited.")
            }
        }

        // Seeded (official) communities launch owner-less: the first person to
        // join becomes the owner — the de facto moderator who can customize
        // rooms, milestones, and the board. User-created communities already
        // get their owner at goLive, so this never fires for them.
        var role: CommunityRole = .member
        if community.isOfficial {
            let ownerCount = try await CommunityMembership.query(on: req.db)
                .filter(\.$community.$id == community.requireID())
                .filter(\.$role == CommunityRole.owner.rawValue)
                .count()
            if ownerCount == 0 { role = .owner }
        }

        let membership = CommunityMembership(
            communityID: try community.requireID(),
            userID: userID,
            role: role
        )
        try await membership.save(on: req.db)
        community.memberCount += 1
        try await community.save(on: req.db)
        return try await dto(community, membership, on: req.db)
    }

    @Sendable
    func leave(req: Request) async throws -> HTTPStatus {
        let (community, existing, _) = try await load(req)
        guard let existing, existing.status == CommunityMemberStatus.active.rawValue else {
            return .noContent
        }
        let leaverID = existing.$user.id
        try await existing.delete(on: req.db)
        community.memberCount = max(0, community.memberCount - 1)
        try await community.save(on: req.db)
        await CommunityChatHub.shared.disconnect(userID: leaverID, community: try community.requireID())
        return .noContent
    }

    // MARK: - Guidelines

    @Sendable
    func acceptGuidelines(req: Request) async throws -> CommunityDTO {
        let (community, existing, _) = try await load(req)
        guard let membership = existing, membership.status == CommunityMemberStatus.active.rawValue else {
            throw Abort(.badRequest, reason: "Join the community first")
        }
        membership.acceptedGuidelinesAt = Date()
        try await membership.save(on: req.db)
        return try await dto(community, membership, on: req.db)
    }

    // MARK: - Proposals (Phase 1b: user-created communities)

    /// Votes needed for a proposed community to go live.
    static let proposalVoteThreshold = 5
    /// Active proposals one account may have open at once.
    static let freeProposalLimit = 1
    static let premiumProposalLimit = 3

    private static let proposalPalette = [
        "C0392B", "8E44AD", "2980B9", "16A085", "D35400", "2C3E50", "27AE60", "B8860B",
    ]

    /// Create a proposed community. It goes live once enough people vote for it.
    @Sendable
    func propose(req: Request) async throws -> CommunityProposalDTO {
        let user = try req.auth.require(User.self)
        let userID = try user.requireID()
        let body = try req.content.decode(CreateCommunityProposalRequest.self)

        let name = body.name.trimmingCharacters(in: .whitespacesAndNewlines)
        let description = body.description.trimmingCharacters(in: .whitespacesAndNewlines)
        let category = (body.category ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard (3...40).contains(name.count) else {
            throw Abort(.badRequest, reason: "Give it a name between 3 and 40 characters.")
        }
        guard (10...300).contains(description.count) else {
            throw Abort(.badRequest, reason: "Describe it in 10–300 characters so people know what they're voting for.")
        }
        if ChatContentFilter.firstViolation(in: name + " " + description) != nil {
            throw Abort(.badRequest, reason: "That name or description isn't allowed here.")
        }

        // One open proposal free / three for premium.
        let openProposals = try await Community.query(on: req.db)
            .filter(\.$status == CommunityStatus.proposed.rawValue)
            .filter(\.$createdBy.$id == userID)
            .count()
        let limit = user.isPremium ? Self.premiumProposalLimit : Self.freeProposalLimit
        guard openProposals < limit else {
            // 402: the fix is upgrading, not permissions.
            throw Abort(.paymentRequired, reason: user.isPremium
                ? "You can have up to \(limit) open proposals at once."
                : "Free accounts can have 1 open proposal at a time. Go Premium for up to \(Self.premiumProposalLimit).")
        }

        // No duplicate names against anything live or still proposed.
        let clash = try await Community.query(on: req.db)
            .filter(\.$status != CommunityStatus.archived.rawValue)
            .all()
            .contains { $0.name.lowercased() == name.lowercased() }
        guard !clash else {
            throw Abort(.conflict, reason: "A community with that name already exists.")
        }

        let community = Community(
            name: name,
            slug: try await uniqueSlug(for: name, on: req.db),
            description: description,
            category: category.isEmpty ? "Community" : String(category.prefix(30)),
            coverColorHex: Self.proposalPalette[abs(name.hashValue) % Self.proposalPalette.count],
            isOfficial: false,
            createdByID: userID,
            status: .proposed,
            guidelines: "Be kind, keep spoilers tagged, and stay on topic. Moderators may remove content that breaks the vibe.",
            requiredToGoLive: Self.proposalVoteThreshold
        )
        community.reviewStatus = "pending"
        try await community.save(on: req.db)
        let communityID = try community.requireID()

        // The proposer's vote comes free.
        try await CommunityProposalVote(communityID: communityID, userID: userID).save(on: req.db)

        // Let the moderation inbox know a user-created community is gathering votes.
        await EmailService.sendCommunityReport(
            communityName: name,
            reporterLabel: user.displayName,
            target: "new community proposal",
            reason: "Category: \(community.category)\n\n\(description)",
            on: req
        )
        await ModerationService.notifyAdmins(
            type: "proposal_review",
            title: "New community proposal: \(name)",
            body: "By \(user.displayName) · \(community.category)\n\(description)",
            communityID: communityID,
            on: req
        )

        return CommunityProposalDTO(
            id: communityID, name: name, description: description,
            category: community.category, coverColorHex: community.coverColorHex,
            creatorName: user.displayName, votes: 1, required: community.requiredToGoLive,
            iVoted: true, isMine: true, createdAt: community.createdAt,
            reviewStatus: community.reviewStatus
        )
    }

    /// Open proposals, most-voted first.
    @Sendable
    func proposed(req: Request) async throws -> [CommunityProposalDTO] {
        let user = try req.auth.require(User.self)
        let userID = try user.requireID()

        let proposals = try await Community.query(on: req.db)
            .filter(\.$status == CommunityStatus.proposed.rawValue)
            .with(\.$createdBy)
            .sort(\.$createdAt, .descending)
            .limit(50)
            .all()
        guard !proposals.isEmpty else { return [] }

        let ids = proposals.compactMap { $0.id }
        let votes = try await CommunityProposalVote.query(on: req.db)
            .filter(\.$community.$id ~~ ids)
            .all()
        var counts: [UUID: Int] = [:]
        var mine: Set<UUID> = []
        for vote in votes {
            counts[vote.$community.id, default: 0] += 1
            if vote.$user.id == userID { mine.insert(vote.$community.id) }
        }

        return try proposals.map { proposal in
            let id = try proposal.requireID()
            return CommunityProposalDTO(
                id: id,
                name: proposal.name,
                description: proposal.description,
                category: proposal.category,
                coverColorHex: proposal.coverColorHex,
                creatorName: proposal.createdBy?.displayName ?? "A ROLL.CALL member",
                votes: counts[id] ?? 0,
                required: max(1, proposal.requiredToGoLive),
                iVoted: mine.contains(id),
                isMine: proposal.$createdBy.id == userID,
                createdAt: proposal.createdAt,
                reviewStatus: proposal.reviewStatus
            )
        }
        .sorted { $0.votes > $1.votes }
    }

    /// Toggle your vote on a proposal. Hitting the threshold flips it live: the
    /// proposer becomes owner and every voter is auto-joined (they asked for it).
    @Sendable
    func voteProposal(req: Request) async throws -> CommunityProposalDTO {
        let (community, _, user) = try await load(req)
        let userID = try user.requireID()
        let communityID = try community.requireID()
        guard community.status == CommunityStatus.proposed.rawValue else {
            throw Abort(.badRequest, reason: "This community is already live")
        }

        if let existing = try await CommunityProposalVote.query(on: req.db)
            .filter(\.$community.$id == communityID)
            .filter(\.$user.$id == userID)
            .first() {
            guard community.$createdBy.id != userID else {
                throw Abort(.badRequest, reason: "You proposed this one — your vote stays.")
            }
            try await existing.delete(on: req.db)
        } else {
            do {
                try await CommunityProposalVote(communityID: communityID, userID: userID).save(on: req.db)
            } catch where isConstraintViolation(error) {
                // Lost a race with a concurrent vote — it's already recorded.
            }
        }

        let votes = try await CommunityProposalVote.query(on: req.db)
            .filter(\.$community.$id == communityID)
            .all()

        // Enough votes alone isn't enough — an admin must have approved it too.
        if votes.count >= max(1, community.requiredToGoLive), community.isReviewApproved {
            try await goLive(community, votes: votes, on: req)
        }

        try await community.$createdBy.load(on: req.db)
        return CommunityProposalDTO(
            id: communityID,
            name: community.name,
            description: community.description,
            category: community.category,
            coverColorHex: community.coverColorHex,
            creatorName: community.createdBy?.displayName ?? "A ROLL.CALL member",
            votes: votes.count,
            required: max(1, community.requiredToGoLive),
            iVoted: votes.contains { $0.$user.id == userID },
            isMine: community.$createdBy.id == userID,
            createdAt: community.createdAt,
            reviewStatus: community.reviewStatus
        )
    }

    /// Admin-only: approve or deny a proposed community, with a reason that's relayed
    /// to the creator's notifications. Deny deletes the proposal outright (votes
    /// cascade); the creator keeps the decision notification since it stores a plain
    /// UUID, not a foreign key.
    @Sendable
    func reviewProposal(req: Request) async throws -> HTTPStatus {
        let (community, _, admin) = try await load(req)
        guard admin.isAdmin == true else {
            throw Abort(.forbidden, reason: "Only app admins can review proposals")
        }
        guard community.status == CommunityStatus.proposed.rawValue else {
            throw Abort(.badRequest, reason: "Only proposed communities can be reviewed")
        }
        let body = try req.content.decode(ReviewProposalRequest.self)
        let reason = body.reason.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (3...500).contains(reason.count) else {
            throw Abort(.badRequest, reason: "Give the creator a reason (3–500 characters).")
        }

        let communityID = try community.requireID()
        let creatorID = community.$createdBy.id

        if body.approve {
            community.reviewStatus = "approved"
            try await community.save(on: req.db)
            if let creatorID {
                await ModerationService.notify(
                    userID: creatorID,
                    type: "proposal_decision",
                    title: "\"\(community.name)\" was approved ✅",
                    body: "Your community proposal passed review. It goes live as soon as it reaches \(max(1, community.requiredToGoLive)) votes.\n\nModerator note: \(reason)",
                    communityID: communityID,
                    on: req
                )
            }
            // If the votes are already there, flip it live right away.
            let votes = try await CommunityProposalVote.query(on: req.db)
                .filter(\.$community.$id == communityID)
                .all()
            if votes.count >= max(1, community.requiredToGoLive) {
                try await goLive(community, votes: votes, on: req)
            }
        } else {
            // Notify first — the notification survives the delete (no FK on community_id).
            if let creatorID {
                await ModerationService.notify(
                    userID: creatorID,
                    type: "proposal_decision",
                    title: "\"\(community.name)\" wasn't approved",
                    body: "A moderator reviewed your community proposal and it can't go live.\n\nReason: \(reason)",
                    communityID: nil,
                    on: req
                )
            }
            try await community.delete(on: req.db)
        }
        return .noContent
    }

    /// The proposer can withdraw a proposal that hasn't gone live yet.
    @Sendable
    func withdrawProposal(req: Request) async throws -> HTTPStatus {
        let (community, _, user) = try await load(req)
        guard community.status == CommunityStatus.proposed.rawValue else {
            throw Abort(.badRequest, reason: "Live communities can't be withdrawn")
        }
        guard community.$createdBy.id == (try user.requireID()) else {
            throw Abort(.forbidden, reason: "Only the proposer can withdraw this")
        }
        try await community.delete(on: req.db)
        return .noContent
    }

    private func goLive(_ community: Community, votes: [CommunityProposalVote], on req: Request) async throws {
        let communityID = try community.requireID()
        community.status = CommunityStatus.live.rawValue
        try await community.save(on: req.db)

        // Starter rooms, so the new owner never faces an empty layout.
        let channelCount = try await CommunityChannel.query(on: req.db)
            .filter(\.$community.$id == communityID)
            .count()
        if channelCount == 0 {
            try await CommunityChannel.seedDefaults(for: communityID, on: req.db)
        }

        // Everyone who voted gets a seat; the proposer owns the room.
        var joined = 0
        for vote in votes {
            let voterID = vote.$user.id
            let existing = try await CommunityMembership.query(on: req.db)
                .filter(\.$community.$id == communityID)
                .filter(\.$user.$id == voterID)
                .first()
            guard existing == nil else { continue }
            let membership = CommunityMembership(
                communityID: communityID,
                userID: voterID,
                role: voterID == community.$createdBy.id ? .owner : .member
            )
            try await membership.save(on: req.db)
            joined += 1
        }
        community.memberCount += joined
        try await community.save(on: req.db)

        for vote in votes {
            await PushService.sendCommunityLive(
                recipientID: vote.$user.id,
                communityID: communityID,
                communityName: community.name,
                on: req
            )
        }
    }

    private func uniqueSlug(for name: String, on db: any Database) async throws -> String {
        let base = name.lowercased()
            .map { $0.isLetter || $0.isNumber ? String($0) : "-" }
            .joined()
            .split(separator: "-")
            .joined(separator: "-")
        let root = base.isEmpty ? "community" : String(base.prefix(40))
        var candidate = root
        var attempt = 2
        while try await Community.query(on: db).filter(\.$slug == candidate).count() > 0 {
            candidate = "\(root)-\(attempt)"
            attempt += 1
        }
        return candidate
    }

    // MARK: - Moderation / safety

    /// Report a community (or a member/message within it). Stored for review and emailed
    /// to the moderation admin. Any authenticated user may report.
    @Sendable
    func report(req: Request) async throws -> HTTPStatus {
        let (community, _, reporter) = try await load(req)
        let body = try req.content.decode(CommunityReportRequest.self)
        let reason = body.reason.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (1...1000).contains(reason.count) else {
            throw Abort(.badRequest, reason: "Please describe the issue (up to 1000 characters).")
        }
        let targetType = String((body.targetType ?? "community").prefix(40))

        try await CommunityReport(
            communityID: try community.requireID(),
            reporterID: try reporter.requireID(),
            targetType: targetType,
            targetID: body.targetUserID?.uuidString,
            reason: reason
        ).save(on: req.db)

        let target = targetType + (body.targetUserID.map { " (\($0.uuidString))" } ?? "")
        await EmailService.sendCommunityReport(
            communityName: community.name,
            reporterLabel: reporter.displayName,
            target: target,
            reason: reason,
            on: req
        )
        await ModerationService.notifyAdmins(
            type: "community_report",
            title: "Community reported: \(community.name)",
            body: "\(reporter.displayName) reported \(target)\n\(reason)",
            communityID: try community.requireID(),
            on: req
        )
        return .noContent
    }

    /// Ban a member (owner/moderator only). Reuses the membership `banned` status so the
    /// user can't rejoin; their content is hidden client-side via the global block list.
    @Sendable
    func banMember(req: Request) async throws -> HTTPStatus {
        let (community, myMembership, user) = try await load(req)
        let isAppAdmin = user.isAdmin == true
        // The caller's membership must be ACTIVE — a banned ex-moderator keeps
        // their role string but must have no power here.
        let isActiveMod = myMembership?.status == CommunityMemberStatus.active.rawValue
            && (myMembership?.role == CommunityRole.owner.rawValue
                || myMembership?.role == CommunityRole.moderator.rawValue)
        guard isActiveMod || isAppAdmin else {
            throw Abort(.forbidden, reason: "Only community moderators can remove members")
        }
        guard let targetUserID = req.parameters.get("userID", as: UUID.self) else {
            throw Abort(.badRequest, reason: "Invalid userID")
        }
        guard let target = try await CommunityMembership.query(on: req.db)
            .filter(\.$community.$id == community.requireID())
            .filter(\.$user.$id == targetUserID)
            .first() else {
            throw Abort(.notFound)
        }
        // Nobody bans the community owner, and only the owner (or an app admin)
        // can ban a fellow moderator.
        guard target.role != CommunityRole.owner.rawValue else {
            throw Abort(.forbidden, reason: "The community owner can't be removed.")
        }
        if target.role == CommunityRole.moderator.rawValue {
            let isOwner = myMembership?.status == CommunityMemberStatus.active.rawValue
                && myMembership?.role == CommunityRole.owner.rawValue
            guard isOwner || isAppAdmin else {
                throw Abort(.forbidden, reason: "Only the community owner can remove a moderator.")
            }
        }
        let wasActive = target.status == CommunityMemberStatus.active.rawValue
        target.status = CommunityMemberStatus.banned.rawValue
        try await target.save(on: req.db)
        if wasActive {
            community.memberCount = max(0, community.memberCount - 1)
            try await community.save(on: req.db)
        }

        // The ban applies now, not at their next reconnect: drop their chat
        // sockets and pull them out of any live audio room here.
        let communityID = try community.requireID()
        await CommunityChatHub.shared.disconnect(userID: targetUserID, community: communityID)
        let liveRooms = try await CommunityRoom.query(on: req.db)
            .filter(\.$community.$id == communityID)
            .filter(\.$status == CommunityRoomStatus.live.rawValue)
            .all()
        for room in liveRooms {
            room.ban(targetUserID)
            try await room.save(on: req.db)
            do {
                try await LiveKitRoomService.removeParticipant(
                    identity: targetUserID.uuidString, room: room.livekitRoom, on: req
                )
            } catch {
                req.logger.info("RemoveParticipant on ban failed (likely not in the room): \(error)")
            }
        }
        return .noContent
    }

    // MARK: - Helpers

    /// The owner of each community, for the "Moderated by" line.
    static func owners(of communityIDs: [UUID], on db: any Database) async throws -> [UUID: User] {
        guard !communityIDs.isEmpty else { return [:] }
        let memberships = try await CommunityMembership.query(on: db)
            .filter(\.$community.$id ~~ communityIDs)
            .filter(\.$role == CommunityRole.owner.rawValue)
            .filter(\.$status == CommunityMemberStatus.active.rawValue)
            .with(\.$user)
            .all()
        return Dictionary(
            memberships.map { ($0.$community.id, $0.user) },
            uniquingKeysWith: { first, _ in first }
        )
    }

    /// Single-community DTO, including the moderator and their avatar.
    private func dto(
        _ community: Community, _ membership: CommunityMembership?, on db: any Database
    ) async throws -> CommunityDTO {
        let id = try community.requireID()
        let owner = try await Self.owners(of: [id], on: db)[id]
        return try CommunityDTO(
            community, membership: membership, moderator: owner, includeModeratorAvatar: true
        )
    }

    /// Lazily resolve TMDb backdrop cover art for official communities that don't have a
    /// cover yet, caching the URL in `coverImageURL` so it's only fetched once. Resolves
    /// the HTTP lookups concurrently, then persists sequentially (SQLite-safe).
    private func backfillCovers(_ communities: [Community], on req: Request) async {
        let missing = communities.filter {
            $0.isOfficial && ($0.coverImagePool ?? "").isEmpty && Self.backdropQueries[$0.slug] != nil
        }
        guard !missing.isEmpty, let tmdb = try? TMDbService.make(for: req) else { return }

        let resolved: [UUID: [String]] = await withTaskGroup(of: (UUID, [String]).self) { group in
            for community in missing {
                guard let id = community.id, let query = Self.backdropQueries[community.slug] else { continue }
                group.addTask { (id, (try? await tmdb.backdropURLs(query: query)) ?? []) }
            }
            var map: [UUID: [String]] = [:]
            for await (id, urls) in group {
                if !urls.isEmpty { map[id] = urls }
            }
            return map
        }

        for community in missing {
            if let id = community.id, let urls = resolved[id], !urls.isEmpty {
                community.coverImagePool = urls.joined(separator: ",")
                try? await community.save(on: req.db)
            }
        }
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
