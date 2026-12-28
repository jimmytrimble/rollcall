import Foundation
import Fluent

/// Seeded (official) communities launched owner-less, so nobody could moderate
/// or customize them. This backfill makes the EARLIEST active member of each
/// one the owner (join order = de facto ownership), and explicitly hands the
/// Marvel community to the app owner's "TestingAccount" login. Going forward,
/// `CommunityController.join` gives ownership to the first joiner directly.
struct PromoteFirstCommunityOwners: AsyncMigration {
    func prepare(on database: any Database) async throws {
        let officials = try await Community.query(on: database)
            .filter(\.$isOfficial == true)
            .filter(\.$status == CommunityStatus.live.rawValue)
            .all()

        for community in officials {
            let members = try await CommunityMembership.query(on: database)
                .filter(\.$community.$id == community.requireID())
                .filter(\.$status == CommunityMemberStatus.active.rawValue)
                .sort(\.$createdAt, .ascending)
                .all()
            guard !members.contains(where: { $0.role == CommunityRole.owner.rawValue }),
                  let first = members.first else { continue }
            first.role = CommunityRole.owner.rawValue
            try await first.save(on: database)
        }

        try await promoteTestingAccountForMarvel(on: database)
    }

    /// TestingAccount runs Marvel regardless of who joined it first; whoever
    /// held ownership keeps moderator powers instead.
    private func promoteTestingAccountForMarvel(on database: any Database) async throws {
        guard let marvel = try await Community.query(on: database)
            .filter(\.$slug == "marvel")
            .first() else { return }
        let marvelID = try marvel.requireID()

        // Display names aren't indexed for case-insensitive lookup portably
        // (SQLite dev / Postgres prod), so match in Swift — the table is small.
        let users = try await User.query(on: database).all()
        guard let testing = users.first(where: { $0.displayName.lowercased() == "testingaccount" }),
              let testingID = testing.id else { return }

        let memberships = try await CommunityMembership.query(on: database)
            .filter(\.$community.$id == marvelID)
            .all()

        for membership in memberships
        where membership.role == CommunityRole.owner.rawValue && membership.$user.id != testingID {
            membership.role = CommunityRole.moderator.rawValue
            try await membership.save(on: database)
        }

        if let own = memberships.first(where: { $0.$user.id == testingID }) {
            own.role = CommunityRole.owner.rawValue
            own.status = CommunityMemberStatus.active.rawValue
            if own.acceptedGuidelinesAt == nil { own.acceptedGuidelinesAt = Date() }
            try await own.save(on: database)
        } else {
            let membership = CommunityMembership(
                communityID: marvelID,
                userID: testingID,
                role: .owner,
                acceptedGuidelinesAt: Date()
            )
            try await membership.save(on: database)
            marvel.memberCount += 1
            try await marvel.save(on: database)
        }
    }

    /// One-way backfill — reverting would erase legitimate ownership changes
    /// made after it ran, so it deliberately does nothing.
    func revert(on database: any Database) async throws {}
}
