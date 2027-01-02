import SwiftUI
import PhotosUI
#if canImport(UIKit)
import UIKit
#endif

// MARK: - Community structure (Fable-style layout)
//
// The customizable anatomy of a community's home: the club header, chat
// rooms, the watching shelf (current title, up next, previously watched),
// and dated, spoiler-locked milestones whose discussion threads are board
// posts. Moderators edit all of it in place; the watch-plan sheet builds a
// whole schedule from one picked title.

// MARK: - Routes

/// Opens one milestone thread (a board post) from the community home.
/// Only the post id travels; the loader fetches the full post on push.
struct CommunityThreadRoute: Hashable {
    let community: CommunityDTO
    let postID: UUID
    let title: String
}

/// Fetches the board post behind a milestone thread, then shows the regular
/// post detail screen (comments, likes, moderation all come for free).
struct CommunityThreadLoaderView: View {
    let route: CommunityThreadRoute

    @State private var post: CommunityPostDTO?
    @State private var failed = false

    private let service = CommunityService()

    var body: some View {
        ZStack {
            Theme.backgroundGradient.ignoresSafeArea()
            if let post {
                CommunityPostDetailView(community: route.community, post: post)
            } else if failed {
                VStack(spacing: 14) {
                    EmptyStateView(
                        icon: "bubble.left.and.text.bubble.right",
                        title: "Couldn't open this thread",
                        message: "It may have been removed, or the connection hiccuped."
                    )
                    Button {
                        failed = false
                        Task { await load() }
                    } label: {
                        Text("Try again")
                            .font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 22).padding(.vertical, 10)
                            .background(Theme.accentGradient, in: Capsule())
                            .foregroundStyle(Theme.onAccent)
                    }
                    .buttonStyle(PressableButtonStyle())
                }
            } else {
                ProgressView().tint(Theme.accent)
            }
        }
        .navigationTitle(route.title)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .task { await load() }
    }

    private func load() async {
        guard post == nil else { return }
        do {
            post = try await service.post(route.community.id, postID: route.postID)
        } catch {
            failed = true
        }
    }
}

// MARK: - Shared formatting

/// "yyyy-MM-dd" formatter for milestone dates. A milestone date is a calendar
/// day (not an instant), so it's read and written in the viewer's own calendar.
let milestoneDateFormatter: DateFormatter = {
    let formatter = DateFormatter()
    formatter.dateFormat = "yyyy-MM-dd"
    formatter.locale = Locale(identifier: "en_US_POSIX")
    return formatter
}()

// MARK: - Header

/// Club-style header: square cover, name, one-line pitch, and who moderates.
struct CommunityHeaderView: View {
    let community: CommunityDTO

    var body: some View {
        VStack(spacing: 10) {
            CommunityCoverBackground(community: community, iconSize: 84, iconOpacity: 0.22)
                .frame(width: 180, height: 180)
                .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                        .stroke(Theme.hairline, lineWidth: 1)
                )
                .shadow(color: .black.opacity(0.25), radius: 14, y: 8)
                .padding(.bottom, 4)

            HStack(spacing: 6) {
                Text(community.name)
                    .font(.title.weight(.black))
                    .foregroundStyle(Theme.textPrimary)
                    .multilineTextAlignment(.center)
                if community.isOfficial {
                    Image(systemName: "checkmark.seal.fill")
                        .font(.subheadline).foregroundStyle(Theme.gold)
                        .accessibilityLabel("Official community")
                }
            }

            Text(community.tagline ?? community.description)
                .font(.subheadline)
                .foregroundStyle(Theme.textSecondary)
                .multilineTextAlignment(.center)
                .lineLimit(2)

            moderator
        }
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder
    private var moderator: some View {
        if let name = community.moderatorName {
            HStack(spacing: 10) {
                ProfileAvatar(imageData: community.moderatorAvatarData, label: name, size: 36)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Moderated by")
                        .font(.caption2).foregroundStyle(Theme.textSecondary)
                    Text(name)
                        .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.textPrimary)
                }
            }
            .padding(.top, 2)
            .accessibilityElement(children: .combine)
        } else if community.isOfficial {
            Label("Moderated by ROLL.CALL", systemImage: "checkmark.shield.fill")
                .font(.caption.weight(.semibold))
                .foregroundStyle(Theme.textSecondary)
                .padding(.top, 2)
        }
    }
}

/// Members · last activity · genre tags, as a horizontally scrolling pill row.
struct CommunityPillsRow: View {
    let community: CommunityDTO

    private var tags: [String] {
        let tags = community.tags ?? []
        return tags.isEmpty ? [community.category] : tags
    }

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                pill(community.memberCount.formatted(.number.notation(.compactName)),
                     icon: "person.2.fill")
                    .accessibilityLabel("\(community.memberCount) members")
                if let activity = community.lastActivityLabel {
                    pill(activity, icon: "clock.fill")
                }
                ForEach(tags, id: \.self) { tag in
                    pill(tag, icon: nil)
                }
            }
        }
    }

    private func pill(_ text: String, icon: String?) -> some View {
        HStack(spacing: 5) {
            if let icon {
                Image(systemName: icon).font(.caption2)
            }
            Text(text).font(.caption.weight(.semibold))
        }
        .foregroundStyle(Theme.textPrimary)
        .padding(.horizontal, 12).padding(.vertical, 7)
        .background(Theme.fill, in: Capsule())
    }
}

// MARK: - Card chrome

/// Title row for a collapsible club card: title, optional trailing chip, and
/// the round chevron that folds the card.
struct ClubCardHeader<Accessory: View>: View {
    let title: String
    @Binding var isExpanded: Bool
    @ViewBuilder var accessory: () -> Accessory

    var body: some View {
        HStack(spacing: 8) {
            Text(title)
                .font(.headline.weight(.heavy))
                .foregroundStyle(Theme.textPrimary)
                .lineLimit(2)
            Spacer(minLength: 8)
            accessory()
            Button {
                withAnimation(.snappy(duration: 0.25)) { isExpanded.toggle() }
            } label: {
                Image(systemName: "chevron.down")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(Theme.textPrimary)
                    .rotationEffect(.degrees(isExpanded ? 0 : -90))
                    .frame(width: 32, height: 32)
                    .overlay(Circle().stroke(Theme.hairline, lineWidth: 1))
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(isExpanded ? "Collapse \(title)" : "Expand \(title)")
        }
    }
}

extension ClubCardHeader where Accessory == EmptyView {
    init(title: String, isExpanded: Binding<Bool>) {
        self.init(title: title, isExpanded: isExpanded) { EmptyView() }
    }
}

extension View {
    /// The rounded container every club section sits in.
    func clubCard() -> some View {
        self
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .cardStyle(cornerRadius: 18)
    }
}

/// Small count capsule (violet = unread / social, neutral = totals).
struct CountBadge: View {
    let count: Int
    var highlighted = true

    var body: some View {
        Text(count > 99 ? "99+" : "\(count)")
            .font(.caption.weight(.bold))
            .monospacedDigit()
            .foregroundStyle(highlighted ? Theme.onViolet : Theme.textSecondary)
            .padding(.horizontal, 9).padding(.vertical, 4)
            .frame(minWidth: 30)
            .background(highlighted ? AnyShapeStyle(Theme.violet) : AnyShapeStyle(Theme.fill), in: Capsule())
    }
}

// MARK: - Display rows

/// One chat room row inside the "Chat rooms" card.
struct ChatRoomRow: View {
    let channel: CommunityChannelDTO
    /// Non-members see the room but can't enter.
    var isPreview = false

    private var unread: Int { channel.unreadCount ?? 0 }

    var body: some View {
        HStack(spacing: 12) {
            Text(channel.emoji)
                .font(.title3)
                .frame(width: 44, height: 44)
                .background(Theme.fill, in: Circle())
            VStack(alignment: .leading, spacing: 2) {
                Text(channel.name)
                    .font(.subheadline.weight(.bold)).foregroundStyle(Theme.textPrimary)
                Text("\(channel.messageCount) message\(channel.messageCount == 1 ? "" : "s")")
                    .font(.caption).foregroundStyle(Theme.textSecondary)
            }
            Spacer()
            if isPreview {
                Image(systemName: "lock.fill")
                    .font(.caption).foregroundStyle(Theme.textTertiary)
            } else if unread > 0 {
                CountBadge(count: unread)
                    .accessibilityLabel("\(unread) unread")
            } else {
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.bold)).foregroundStyle(Theme.textTertiary)
            }
        }
        .contentShape(Rectangle())
    }
}

/// The wide "Currently watching" hero that leads the shelf.
struct CurrentlyWatchingCard: View {
    let watching: CurrentlyWatchingDTO

    /// Text sits on dark scene art when there is some, in either theme.
    private var hasBackdrop: Bool { watching.backdropAsURL != nil }

    var body: some View {
        NavigationLink(value: watching.summary) {
            ZStack(alignment: .bottomTrailing) {
                LinearGradient(colors: [Theme.gold.opacity(0.30), Theme.surface],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                if let backdrop = watching.backdropAsURL {
                    // Scene art behind the card, darkened so the text stays readable.
                    CachedAsyncImage(url: backdrop) { image in
                        image.resizable().scaledToFill()
                    } placeholder: { Color.clear }
                    .frame(width: 290, height: 150)
                    .clipped()
                    .overlay(
                        LinearGradient(colors: [.black.opacity(0.25), .black.opacity(0.8)],
                                       startPoint: .leading, endPoint: .trailing)
                    )
                    .accessibilityHidden(true)
                }
                HStack(alignment: .bottom, spacing: 0) {
                    CachedAsyncImage(url: watching.posterAsURL) { image in
                        image.resizable().scaledToFill()
                    } placeholder: {
                        Rectangle().fill(Theme.fill)
                            .overlay(Image(systemName: "film").foregroundStyle(Theme.textTertiary))
                    }
                    .frame(width: 96, height: 144)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .shadow(color: .black.opacity(0.35), radius: 8, y: 4)
                    .rotationEffect(.degrees(-7))
                    .offset(x: 18, y: 22)
                    Spacer(minLength: 0)
                }
                VStack(alignment: .trailing, spacing: 3) {
                    Text("Currently watching")
                        .font(.caption2.weight(.heavy))
                        .textCase(.uppercase)
                        .foregroundStyle(Theme.gold)
                    Text(watching.title)
                        .font(.headline.weight(.heavy))
                        .foregroundStyle(hasBackdrop ? .white : Theme.textPrimary)
                        .multilineTextAlignment(.trailing)
                        .lineLimit(3)
                    if let subtitle = watching.subtitle {
                        Text(subtitle)
                            .font(.caption)
                            .foregroundStyle(hasBackdrop ? .white.opacity(0.8) : Theme.textSecondary)
                    }
                }
                .padding(14)
                .frame(maxWidth: 160, alignment: .trailing)
            }
            .frame(width: 290, height: 150)
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .stroke(Theme.gold.opacity(0.35), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Currently watching \(watching.title)")
    }
}

/// A queued or finished title on the shelf beside the hero.
private struct ShelfPoster: View {
    let item: CommunityShelfTitleDTO
    let label: String
    let isUpNext: Bool
    /// Edit-mode actions (nil for members).
    var onRemove: (() -> Void)?
    var onStart: (() -> Void)?

    var body: some View {
        NavigationLink(value: item.summary) {
            ZStack(alignment: .bottom) {
                CachedAsyncImage(url: item.posterAsURL) { image in
                    image.resizable().scaledToFill()
                } placeholder: {
                    Rectangle().fill(Theme.fill)
                        .overlay(
                            Text(item.title)
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(Theme.textSecondary)
                                .multilineTextAlignment(.center)
                                .padding(6)
                        )
                }
                .frame(width: 100, height: 150)
                Text(label)
                    .font(.system(size: 9, weight: .heavy))
                    .tracking(0.8)
                    .foregroundStyle(isUpNext ? Theme.onAccent : .white)
                    .padding(.horizontal, 8).padding(.vertical, 4)
                    .background(isUpNext ? AnyShapeStyle(Theme.gold) : AnyShapeStyle(Color.black.opacity(0.7)),
                                in: Capsule())
                    .padding(.bottom, 8)
            }
            .frame(width: 100, height: 150)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(label): \(item.title)")
        .overlay(alignment: .topTrailing) {
            if let onRemove {
                Button(action: onRemove) {
                    Image(systemName: "xmark")
                        .font(.caption2.weight(.heavy))
                        .foregroundStyle(.white)
                        .frame(width: 24, height: 24)
                        .background(Color.black.opacity(0.75), in: Circle())
                }
                .buttonStyle(.plain)
                .padding(6)
                .accessibilityLabel("Remove \(item.title)")
            }
        }
        .contextMenu {
            if let onStart {
                Button(action: onStart) {
                    Label("Start watching this", systemImage: "play.fill")
                }
            }
        }
    }
}

// MARK: - Milestone card

/// What a moderator can do to a milestone while the page is in edit mode.
struct MilestoneEditorActions {
    var onMoveUp: (() -> Void)?
    var onMoveDown: (() -> Void)?
    let onToggleLock: () -> Void
    let onDelete: () -> Void
    let onAddThread: (String) async -> Void
}

/// One milestone: a foldable card with its date, community progress, and
/// discussion threads — hidden behind a spoiler lock or an opening date
/// until the member is ready for them.
struct CommunityMilestoneCard: View {
    let community: CommunityDTO
    let milestone: CommunityMilestoneDTO
    let memberCount: Int
    @Binding var isExpanded: Bool
    let onToggleWatched: () -> Void
    var onWatchTogether: (() -> Void)?
    /// Non-nil while a moderator is editing the page.
    var editor: MilestoneEditorActions?

    @State private var threadDraft = ""
    @State private var isAddingThread = false

    private var dateText: String? {
        milestone.opensOn?.formatted(.dateTime.month(.abbreviated).day())
    }

    /// Threads are visible to moderators in edit mode no matter what.
    private var gate: Gate {
        if editor != nil { return .open }
        if milestone.isUpcoming { return .upcoming }
        if milestone.isSpoilerLocked && !milestone.isWatchedByMe { return .spoilers }
        return .open
    }

    private enum Gate { case open, upcoming, spoilers }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ClubCardHeader(title: milestone.title, isExpanded: $isExpanded) {
                if let dateText {
                    Label(dateText, systemImage: "calendar")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Theme.textPrimary)
                        .padding(.horizontal, 10).padding(.vertical, 7)
                        .overlay(Capsule().stroke(Theme.hairline, lineWidth: 1))
                }
            }
            statusLine
            if isExpanded {
                content
                if let editor {
                    editorControls(editor)
                }
            }
        }
        .clubCard()
    }

    // MARK: Status (always visible)

    @ViewBuilder
    private var statusLine: some View {
        if milestone.isUpcoming, let dateText {
            Label("Opens \(dateText)", systemImage: "clock")
                .font(.caption).foregroundStyle(Theme.textSecondary)
        } else if milestone.isSpoilerLocked || (milestone.watchedCount ?? 0) > 0 {
            let watched = milestone.watchedCount ?? 0
            let total = max(memberCount, watched, 1)
            HStack(spacing: 8) {
                ProgressView(value: Double(watched), total: Double(total))
                    .tint(Theme.gold)
                    .frame(width: 70)
                Text("\(watched) of \(total) watched")
                    .font(.caption).foregroundStyle(Theme.textSecondary)
                if milestone.isWatchedByMe {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.caption).foregroundStyle(Theme.gold)
                        .accessibilityLabel("You've watched this")
                }
            }
        }
    }

    // MARK: Expanded content

    @ViewBuilder
    private var content: some View {
        switch gate {
        case .upcoming:
            gateNotice(
                icon: "calendar.badge.clock",
                text: "Discussion opens \(dateText ?? "soon"). We'll let you know when it does."
            )
        case .spoilers:
            VStack(alignment: .leading, spacing: 10) {
                gateNotice(
                    icon: "eye.slash.fill",
                    text: community.isMember
                        ? "Spoilers inside. Mark it watched when you're caught up and the threads open."
                        : "Spoilers inside. Join to follow along and unlock the discussion as you watch."
                )
                if community.isMember {
                    Button(action: onToggleWatched) {
                        Label("I've watched it", systemImage: "checkmark")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity).padding(.vertical, 11)
                            .background(Theme.accentGradient,
                                        in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .foregroundStyle(Theme.onAccent)
                    }
                    .buttonStyle(PressableButtonStyle())
                }
            }
        case .open:
            VStack(alignment: .leading, spacing: 12) {
                if milestone.threads.isEmpty {
                    Text("No discussion threads yet.")
                        .font(.caption).foregroundStyle(Theme.textSecondary)
                } else {
                    ForEach(milestone.threads) { thread in
                        threadRow(thread)
                    }
                }
                if editor == nil, community.isMember {
                    footer
                }
            }
        }
    }

    private func gateNotice(icon: String, text: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.body.weight(.semibold))
                .foregroundStyle(Theme.gold)
                .frame(width: 36, height: 36)
                .background(Theme.gold.opacity(0.12), in: Circle())
            Text(text)
                .font(.caption).foregroundStyle(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder
    private func threadRow(_ thread: CommunityThreadDTO) -> some View {
        let row = HStack(spacing: 12) {
            Image(systemName: "number")
                .font(.subheadline.weight(.bold))
                .foregroundStyle(Theme.textPrimary)
                .frame(width: 40, height: 40)
                .background(Theme.fill, in: Circle())
            VStack(alignment: .leading, spacing: 2) {
                Text(thread.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                if thread.commentCount > 0 {
                    Text("\(thread.commentCount) comment\(thread.commentCount == 1 ? "" : "s")")
                        .font(.caption).foregroundStyle(Theme.textSecondary)
                }
            }
            Spacer()
            if !community.isMember {
                Image(systemName: "lock.fill").font(.caption).foregroundStyle(Theme.textTertiary)
            } else if let fresh = thread.newCount, fresh > 0 {
                Text("\(fresh > 99 ? "99+" : "\(fresh)") new")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(Theme.onViolet)
                    .padding(.horizontal, 9).padding(.vertical, 4)
                    .background(Theme.violet, in: Capsule())
            } else if thread.commentCount > 0 {
                CountBadge(count: thread.commentCount, highlighted: false)
            } else {
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.bold)).foregroundStyle(Theme.textTertiary)
            }
        }
        .contentShape(Rectangle())

        if community.isMember {
            NavigationLink(value: CommunityThreadRoute(
                community: community, postID: thread.postID, title: thread.title
            )) { row }
            .buttonStyle(.plain)
        } else {
            row
        }
    }

    /// Member actions under an open milestone: progress toggle + watch together.
    private var footer: some View {
        HStack(spacing: 8) {
            Button(action: onToggleWatched) {
                Label(milestone.isWatchedByMe ? "Watched" : "Mark watched",
                      systemImage: milestone.isWatchedByMe ? "checkmark.circle.fill" : "circle")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(milestone.isWatchedByMe ? Theme.gold : Theme.textPrimary)
                    .padding(.horizontal, 12).padding(.vertical, 8)
                    .background(Theme.fill, in: Capsule())
            }
            .buttonStyle(.plain)
            if let onWatchTogether {
                Button(action: onWatchTogether) {
                    Label("Watch together", systemImage: "calendar.badge.plus")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Theme.gold)
                        .padding(.horizontal, 12).padding(.vertical, 8)
                        .background(Theme.gold.opacity(0.12), in: Capsule())
                }
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: Edit mode

    private func editorControls(_ editor: MilestoneEditorActions) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                TextField("", text: $threadDraft,
                          prompt: Text("Add a thread").foregroundColor(.gray))
                    .font(.subheadline)
                    .padding(.horizontal, 12).padding(.vertical, 9)
                    .background(Theme.fill, in: RoundedRectangle(cornerRadius: 10))
                    .foregroundStyle(Theme.textPrimary)
                    .onSubmit { addThread(editor) }
                Button { addThread(editor) } label: {
                    if isAddingThread {
                        ProgressView().scaleEffect(0.7).tint(Theme.gold)
                    } else {
                        Image(systemName: "plus.circle.fill").font(.title3).foregroundStyle(Theme.gold)
                    }
                }
                .buttonStyle(.plain)
                .disabled(threadDraft.trimmingCharacters(in: .whitespaces).isEmpty || isAddingThread)
                .accessibilityLabel("Add thread")
            }
            HStack(spacing: 8) {
                editChip(milestone.isSpoilerLocked ? "Spoiler lock on" : "Spoiler lock off",
                         icon: milestone.isSpoilerLocked ? "eye.slash.fill" : "eye",
                         tint: milestone.isSpoilerLocked ? Theme.gold : Theme.textSecondary,
                         action: editor.onToggleLock)
                Spacer()
                if let up = editor.onMoveUp {
                    editIcon("arrow.up", label: "Move up", action: up)
                }
                if let down = editor.onMoveDown {
                    editIcon("arrow.down", label: "Move down", action: down)
                }
                editIcon("trash", label: "Remove milestone", action: editor.onDelete)
            }
        }
        .padding(.top, 2)
    }

    private func editChip(_ text: String, icon: String, tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(text, systemImage: icon)
                .font(.caption.weight(.semibold))
                .foregroundStyle(tint)
                .padding(.horizontal, 12).padding(.vertical, 8)
                .background(Theme.fill, in: Capsule())
        }
        .buttonStyle(.plain)
    }

    private func addThread(_ editor: MilestoneEditorActions) {
        let title = threadDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, !isAddingThread else { return }
        Task {
            isAddingThread = true
            defer { isAddingThread = false }
            await editor.onAddThread(title)
            threadDraft = ""
        }
    }
}

/// Round icon button used by the in-place editors.
private func editIcon(_ systemName: String, label: String, action: @escaping () -> Void) -> some View {
    Button(action: action) {
        Image(systemName: systemName)
            .font(.caption.weight(.bold))
            .foregroundStyle(Theme.textSecondary)
            .frame(width: 32, height: 32)
            .background(Theme.fill, in: Circle())
    }
    .buttonStyle(.plain)
    .accessibilityLabel(label)
}

// MARK: - The customizable sections (rooms · watching · milestones)

/// Chat rooms, the watching shelf, and milestones — the moderator-built part
/// of a community home. Members get a calm, foldable read view; flipping
/// `isEditing` turns the very same cards into their own editors, so there's
/// no separate settings screen to learn.
struct CommunityClubSections: View {
    let community: CommunityDTO
    @Binding var structure: CommunityStructureDTO
    @Binding var isEditing: Bool
    /// Opens the premiere-night planner, prefilled with the current title.
    var onWatchTogether: (MovieSummary) -> Void
    /// A poll was just opened from the Up next shelf — refresh the poll card.
    var onPollCreated: () -> Void = {}

    @State private var roomsExpanded = true
    @State private var showAllRooms = false
    @State private var expandedMilestones: Set<UUID> = []
    @State private var didSeedExpansion = false

    @State private var planPreselect: MovieSummary?
    @State private var showingPlanSheet = false
    @State private var showingUpNextPicker = false
    @State private var showingFinishConfirm = false
    @State private var showingVoteConfirm = false
    @State private var renamingChannel: CommunityChannelDTO?
    @State private var renameText = ""
    @State private var deletingChannel: CommunityChannelDTO?
    @State private var deletingMilestone: CommunityMilestoneDTO?

    private let service = CommunityService()
    private static let collapsedRoomCount = 3

    private var editing: Bool { isEditing && structure.canEdit }
    private var upNext: [CommunityShelfTitleDTO] { structure.upNext ?? [] }
    private var watched: [CommunityShelfTitleDTO] { structure.watched ?? [] }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            roomsCard
            watchingSection
            milestonesSection
        }
        .onAppear { seedExpansion() }
        .onChange(of: structure.milestones.map(\.id)) { seedExpansion() }
        .sheet(isPresented: $showingPlanSheet) {
            WatchPlanSheet(
                communityID: community.id,
                preselected: planPreselect,
                replacesMilestones: !structure.milestones.isEmpty
            ) { updated in
                structure = updated
                didSeedExpansion = false
                seedExpansion()
            }
        }
        .sheet(isPresented: $showingUpNextPicker) {
            TitlePickerSheet(title: "Add to Up next") { imdbID in
                await addUpNext(imdbID)
            }
        }
        .alert("Rename room", isPresented: renameBinding) {
            TextField("Room name", text: $renameText)
            Button("Save") { Task { await renameChannel() } }
            Button("Cancel", role: .cancel) {}
        }
        .confirmationDialog(
            "Delete \"\(deletingChannel?.name ?? "this room")\"? Its messages are deleted too.",
            isPresented: deleteChannelBinding, titleVisibility: .visible
        ) {
            Button("Delete room", role: .destructive) { Task { await deleteChannel() } }
            Button("Keep it", role: .cancel) {}
        }
        .confirmationDialog(
            "Remove \"\(deletingMilestone?.title ?? "this milestone")\"? Its threads move to the community board.",
            isPresented: deleteMilestoneBinding, titleVisibility: .visible
        ) {
            Button("Remove milestone", role: .destructive) { Task { await deleteMilestone() } }
            Button("Keep it", role: .cancel) {}
        }
        .confirmationDialog(
            "Finished with \(structure.currentlyWatching?.title ?? "this title")? It moves to Previously watched. Milestones stay until you start the next plan.",
            isPresented: $showingFinishConfirm, titleVisibility: .visible
        ) {
            Button("Mark finished") { Task { await finishCurrent() } }
            Button("Not yet", role: .cancel) {}
        }
        .confirmationDialog(
            "Let members vote on what's next? Voting stays open for 3 days, then the winner gets a premiere night a week from today.",
            isPresented: $showingVoteConfirm, titleVisibility: .visible
        ) {
            Button("Start the vote") { Task { await startUpNextVote() } }
            Button("Not now", role: .cancel) {}
        }
    }

    // MARK: Chat rooms

    private var roomsCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            ClubCardHeader(title: "Chat rooms", isExpanded: $roomsExpanded) {
                let unread = structure.channels.reduce(0) { $0 + ($1.unreadCount ?? 0) }
                if !roomsExpanded, unread > 0 {
                    CountBadge(count: unread)
                }
            }
            if roomsExpanded {
                if editing {
                    roomEditors
                } else {
                    roomRows
                }
            }
        }
        .clubCard()
    }

    @ViewBuilder
    private var roomRows: some View {
        let all = structure.channels
        let visible = showAllRooms ? all : Array(all.prefix(Self.collapsedRoomCount))
        ForEach(visible) { channel in
            if community.isMember {
                NavigationLink(value: CommunityChatRoute(community: community, channel: channel)) {
                    ChatRoomRow(channel: channel)
                }
                .buttonStyle(.plain)
            } else {
                ChatRoomRow(channel: channel, isPreview: true)
            }
        }
        if all.count > Self.collapsedRoomCount {
            Button {
                withAnimation(.snappy(duration: 0.25)) { showAllRooms.toggle() }
            } label: {
                Text(showAllRooms ? "Show fewer" : "Show all \(all.count) rooms")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.textSecondary)
            }
            .buttonStyle(.plain)
        }
    }

    @ViewBuilder
    private var roomEditors: some View {
        let custom = structure.channels.filter { $0.id != nil }
        ForEach(structure.channels) { channel in
            HStack(spacing: 10) {
                Text(channel.emoji).font(.body)
                    .frame(width: 36, height: 36)
                    .background(Theme.fill, in: Circle())
                Text(channel.name)
                    .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
                Spacer()
                if channel.id == nil {
                    Text("Always on")
                        .font(.caption2.weight(.bold)).foregroundStyle(Theme.textTertiary)
                } else {
                    if channel.id != custom.first?.id {
                        editIcon("arrow.up", label: "Move \(channel.name) up") {
                            Task { await moveChannel(channel, by: -1) }
                        }
                    }
                    if channel.id != custom.last?.id {
                        editIcon("arrow.down", label: "Move \(channel.name) down") {
                            Task { await moveChannel(channel, by: 1) }
                        }
                    }
                    editIcon("pencil", label: "Rename \(channel.name)") {
                        renameText = channel.name
                        renamingChannel = channel
                    }
                    editIcon("trash", label: "Delete \(channel.name)") {
                        deletingChannel = channel
                    }
                }
            }
        }
        AddChannelRow { name, emoji in
            await addChannel(name: name, emoji: emoji)
        }
    }

    // MARK: Watching shelf

    @ViewBuilder
    private var watchingSection: some View {
        let hasShelf = structure.currentlyWatching != nil || !upNext.isEmpty || !watched.isEmpty
        VStack(alignment: .leading, spacing: 10) {
            if hasShelf {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .top, spacing: 12) {
                        if let watching = structure.currentlyWatching {
                            CurrentlyWatchingCard(watching: watching)
                        }
                        ForEach(upNext) { item in
                            ShelfPoster(
                                item: item, label: "UP NEXT", isUpNext: true,
                                onRemove: editing ? { Task { await removeShelf(item) } } : nil,
                                onStart: structure.canEdit ? { startPlan(with: item.summary) } : nil
                            )
                        }
                        ForEach(watched) { item in
                            ShelfPoster(
                                item: item, label: "WATCHED", isUpNext: false,
                                onRemove: editing ? { Task { await removeShelf(item) } } : nil
                            )
                        }
                    }
                }
                .scrollClipDisabled()
            }

            if editing {
                HStack(spacing: 8) {
                    shelfAction(structure.currentlyWatching == nil ? "Pick a title" : "Change title",
                                icon: "film") { startPlan(with: nil) }
                    shelfAction("Up next", icon: "plus") { showingUpNextPicker = true }
                    if structure.currentlyWatching != nil {
                        shelfAction("Finish", icon: "checkmark") { showingFinishConfirm = true }
                    }
                }
                if upNext.count >= 2 {
                    shelfAction("Put Up next to a vote", icon: "chart.bar.xaxis") {
                        showingVoteConfirm = true
                    }
                }
            } else if structure.canEdit, structure.currentlyWatching == nil {
                startPrompt
            }
        }
    }

    /// First-run nudge for moderators: one decision builds the whole schedule.
    private var startPrompt: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("What's the community watching?")
                .font(.headline.weight(.heavy)).foregroundStyle(Theme.textPrimary)
            Text("Pick a movie or show and we'll build the milestones and discussion threads for you. You can tweak anything afterward.")
                .font(.caption).foregroundStyle(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            Button { startPlan(with: upNext.first?.summary) } label: {
                Label("Pick a title", systemImage: "film")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity).padding(.vertical, 11)
                    .background(Theme.accentGradient,
                                in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .foregroundStyle(Theme.onAccent)
            }
            .buttonStyle(PressableButtonStyle())
        }
        .clubCard()
    }

    private func shelfAction(_ title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon)
                .font(.caption.weight(.semibold))
                .frame(maxWidth: .infinity).padding(.vertical, 10)
                .background(Theme.gold.opacity(0.12), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .foregroundStyle(Theme.gold)
        }
        .buttonStyle(PressableButtonStyle())
    }

    private func startPlan(with movie: MovieSummary?) {
        planPreselect = movie
        showingPlanSheet = true
    }

    // MARK: Milestones

    @ViewBuilder
    private var milestonesSection: some View {
        let milestones = structure.milestones
        ForEach(Array(milestones.enumerated()), id: \.element.id) { index, milestone in
            CommunityMilestoneCard(
                community: community,
                milestone: milestone,
                memberCount: structure.memberCount ?? community.memberCount,
                isExpanded: expansionBinding(milestone.id),
                onToggleWatched: { Task { await toggleWatched(milestone) } },
                onWatchTogether: structure.currentlyWatching.map { watching in
                    { onWatchTogether(watching.summary) }
                },
                editor: editing ? editorActions(for: milestone, at: index, of: milestones.count) : nil
            )
        }
        if editing {
            AddMilestoneRow { title, date in
                await addMilestone(title: title, date: date)
            }
        }
    }

    private func editorActions(
        for milestone: CommunityMilestoneDTO, at index: Int, of count: Int
    ) -> MilestoneEditorActions {
        var actions = MilestoneEditorActions(
            onToggleLock: { Task { await toggleLock(milestone) } },
            onDelete: { deletingMilestone = milestone },
            onAddThread: { title in await addThread(milestone, title: title) }
        )
        if index > 0 {
            actions.onMoveUp = { Task { await moveMilestone(milestone, by: -1) } }
        }
        if index < count - 1 {
            actions.onMoveDown = { Task { await moveMilestone(milestone, by: 1) } }
        }
        return actions
    }

    private func expansionBinding(_ id: UUID) -> Binding<Bool> {
        Binding(
            // Everything is open while editing so nothing hides from the moderator.
            get: { editing || expandedMilestones.contains(id) },
            set: { open in
                if open { expandedMilestones.insert(id) } else { expandedMilestones.remove(id) }
            }
        )
    }

    /// Opens just the milestone the member is "on": the first open one they
    /// haven't watched. Everything else stays folded so the page reads calm.
    private func seedExpansion() {
        let milestones = structure.milestones
        let stale = expandedMilestones.isDisjoint(with: milestones.map(\.id))
        guard !milestones.isEmpty, !didSeedExpansion || stale else { return }
        didSeedExpansion = true
        let open = milestones.filter { !$0.isUpcoming }
        let current = open.first { !$0.isWatchedByMe } ?? open.last ?? milestones[0]
        expandedMilestones = [current.id]
    }

    // MARK: Dialog bindings

    private var renameBinding: Binding<Bool> {
        Binding(get: { renamingChannel != nil },
                set: { if !$0 { renamingChannel = nil } })
    }

    private var deleteChannelBinding: Binding<Bool> {
        Binding(get: { deletingChannel != nil },
                set: { if !$0 { deletingChannel = nil } })
    }

    private var deleteMilestoneBinding: Binding<Bool> {
        Binding(get: { deletingMilestone != nil },
                set: { if !$0 { deletingMilestone = nil } })
    }

    // MARK: Mutations

    /// Re-fetches the layout after a change so counts and ordering stay honest.
    private func reload() async {
        if let fresh = try? await service.structure(community.id) {
            structure = fresh
        }
    }

    /// Runs one edit, then refreshes; failures surface as a friendly toast.
    private func perform(_ work: () async throws -> Void) async {
        do {
            try await work()
            await reload()
        } catch {
            Toasts.shared.showError(error)
        }
    }

    private func addChannel(name: String, emoji: String?) async {
        await perform {
            _ = try await service.createChannel(community.id, name: name, emoji: emoji)
            Haptics.success()
        }
    }

    private func renameChannel() async {
        guard let channel = renamingChannel, let channelID = channel.id else { return }
        let name = renameText.trimmingCharacters(in: .whitespacesAndNewlines)
        renamingChannel = nil
        guard !name.isEmpty, name != channel.name else { return }
        await perform {
            try await service.updateChannel(community.id, channelID: channelID, name: name)
        }
    }

    private func deleteChannel() async {
        guard let channelID = deletingChannel?.id else { return }
        deletingChannel = nil
        await perform {
            try await service.deleteChannel(community.id, channelID: channelID)
        }
    }

    private func moveChannel(_ channel: CommunityChannelDTO, by offset: Int) async {
        var ids = structure.channels.compactMap(\.id)
        guard let id = channel.id, let index = ids.firstIndex(of: id),
              ids.indices.contains(index + offset) else { return }
        ids.swapAt(index, index + offset)
        Haptics.light()
        await perform {
            try await service.reorderChannels(community.id, ids: ids)
        }
    }

    private func addMilestone(title: String, date: String?) async {
        await perform {
            _ = try await service.createMilestone(community.id, title: title, date: date)
            Haptics.success()
        }
    }

    private func deleteMilestone() async {
        guard let milestoneID = deletingMilestone?.id else { return }
        deletingMilestone = nil
        await perform {
            try await service.deleteMilestone(community.id, milestoneID: milestoneID)
        }
    }

    private func moveMilestone(_ milestone: CommunityMilestoneDTO, by offset: Int) async {
        var ids = structure.milestones.map(\.id)
        guard let index = ids.firstIndex(of: milestone.id),
              ids.indices.contains(index + offset) else { return }
        ids.swapAt(index, index + offset)
        Haptics.light()
        await perform {
            try await service.reorderMilestones(community.id, ids: ids)
        }
    }

    private func toggleLock(_ milestone: CommunityMilestoneDTO) async {
        await perform {
            try await service.updateMilestone(
                community.id, milestoneID: milestone.id, spoilerLocked: !milestone.isSpoilerLocked
            )
        }
    }

    private func addThread(_ milestone: CommunityMilestoneDTO, title: String) async {
        await perform {
            _ = try await service.createThread(community.id, milestoneID: milestone.id, title: title)
            Haptics.success()
        }
    }

    private func toggleWatched(_ milestone: CommunityMilestoneDTO) async {
        do {
            let progress = try await service.toggleMilestoneWatched(community.id, milestoneID: milestone.id)
            if let index = structure.milestones.firstIndex(where: { $0.id == milestone.id }) {
                withAnimation(.snappy(duration: 0.25)) {
                    structure.milestones[index].watchedByMe = progress.watchedByMe
                    structure.milestones[index].watchedCount = progress.watchedCount
                    if progress.watchedByMe { expandedMilestones.insert(milestone.id) }
                }
            }
            Haptics.success()
        } catch {
            Toasts.shared.showError(error)
        }
    }

    private func addUpNext(_ imdbID: String) async {
        do {
            structure = try await service.addUpNext(community.id, imdbID: imdbID)
            Haptics.success()
        } catch {
            Toasts.shared.showError(error)
        }
    }

    private func removeShelf(_ item: CommunityShelfTitleDTO) async {
        await perform {
            try await service.removeShelfTitle(community.id, itemID: item.id)
        }
    }

    /// Opens a community poll whose options are the Up next shelf.
    private func startUpNextVote() async {
        let now = Date()
        let options = upNext.prefix(8).map {
            CreatePollOptionRequest(imdbID: $0.imdbID, title: $0.title, year: $0.year, poster: $0.posterURL)
        }
        do {
            _ = try await service.createPoll(
                community.id,
                question: "What should we watch next?",
                closesAt: now.addingTimeInterval(3 * 86_400),
                eventAt: now.addingTimeInterval(7 * 86_400),
                options: Array(options)
            )
            Haptics.success()
            Toasts.shared.show("The vote is open. Members can pick what's next.", icon: "chart.bar.xaxis")
            onPollCreated()
        } catch {
            Toasts.shared.showError(error)
        }
    }

    private func finishCurrent() async {
        do {
            structure = try await service.setCurrentlyWatching(community.id, imdbID: nil)
            Haptics.success()
        } catch {
            Toasts.shared.showError(error)
        }
    }
}

// MARK: - Catch-up sheet

/// "Where are you?" — asked once on joining (and reachable from the menu):
/// one tap marks everything the member has already seen, so they aren't
/// unlocking milestones one by one.
struct CatchUpSheet: View {
    let structure: CommunityStructureDTO
    /// The milestone they're caught up through; nil = just starting.
    let onPick: (UUID?) async -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var isWorking = false

    /// Only milestones that hide spoilers are worth asking about.
    private var choices: [CommunityMilestoneDTO] {
        structure.milestones.filter { $0.isSpoilerLocked && !$0.isUpcoming }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                Theme.backgroundGradient.ignoresSafeArea()
                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("How far into \(structure.currentlyWatching?.title ?? "it") are you?")
                            .font(.title3.weight(.black)).foregroundStyle(Theme.textPrimary)
                        Text("We'll open the discussions you're caught up on and keep the rest spoiler-free.")
                            .font(.subheadline).foregroundStyle(Theme.textSecondary)
                            .padding(.bottom, 6)
                        choiceRow("Just starting", subtitle: "Keep everything locked", icon: "play.fill") {
                            await pick(nil)
                        }
                        ForEach(choices) { milestone in
                            choiceRow("Through \(milestone.title)",
                                      subtitle: milestone.threads.count == 1 ? milestone.threads.first?.title : nil,
                                      icon: "checkmark") {
                                await pick(milestone.id)
                            }
                        }
                    }
                    .padding()
                }
            }
            .navigationTitle("Your progress")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Skip") { dismiss() }.foregroundStyle(Theme.textSecondary)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func choiceRow(
        _ title: String, subtitle: String?, icon: String, action: @escaping () async -> Void
    ) -> some View {
        Button { Task { await action() } } label: {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(Theme.gold)
                    .frame(width: 36, height: 36)
                    .background(Theme.gold.opacity(0.12), in: Circle())
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.textPrimary)
                    if let subtitle {
                        Text(subtitle)
                            .font(.caption).foregroundStyle(Theme.textSecondary).lineLimit(1)
                    }
                }
                Spacer()
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .cardStyle(cornerRadius: 14)
        }
        .buttonStyle(.plain)
        .disabled(isWorking)
    }

    private func pick(_ milestoneID: UUID?) async {
        isWorking = true
        defer { isWorking = false }
        await onPick(milestoneID)
        dismiss()
    }
}

// MARK: - Welcome note

/// The moderator's pinned note at the top of the community home. Dismissing
/// it is remembered per note, so an edited note shows again.
struct CommunityWelcomeBanner: View {
    let community: CommunityDTO
    @AppStorage("dismissedCommunityWelcomes") private var dismissedRaw = ""

    /// Identifies this exact note. A stable digest of the text, because
    /// `hashValue` changes on every launch.
    private var stableKey: String? {
        guard let message = community.welcomeMessage, !message.isEmpty else { return nil }
        let digest = message.unicodeScalars.reduce(UInt64(5381)) { ($0 &* 33) &+ UInt64($1.value) }
        return "\(community.id.uuidString):\(digest)"
    }

    var body: some View {
        if let message = community.welcomeMessage, let stableKey,
           !dismissedRaw.split(separator: "\n").contains(Substring(stableKey)) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "pin.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.violet)
                    .frame(width: 36, height: 36)
                    .background(Theme.violet.opacity(0.14), in: Circle())
                Text(message)
                    .font(.subheadline)
                    .foregroundStyle(Theme.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Button {
                    // Keep the list from growing forever: newest 50 dismissals.
                    let kept = dismissedRaw.split(separator: "\n").suffix(49).map(String.init)
                    withAnimation(.snappy(duration: 0.25)) {
                        dismissedRaw = (kept + [stableKey]).joined(separator: "\n")
                    }
                } label: {
                    Image(systemName: "xmark")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(Theme.textSecondary)
                        .frame(width: 28, height: 28)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Dismiss welcome note")
            }
            .clubCard()
        }
    }
}

// MARK: - Reactions

/// One-tap emoji reactions at the top of a thread, so lurkers can take part
/// without writing a comment. Loads and updates itself.
struct PostReactionsRow: View {
    let communityID: UUID
    let postID: UUID

    @State private var tallies: [PostReactionDTO] = []
    @State private var isWorking = false

    private let service = CommunityService()
    /// Mirrors the server's palette (it rejects anything else).
    private static let palette = ["😂", "😱", "😭", "🔥", "❤️", "🤯"]

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(Self.palette, id: \.self) { emoji in
                    let tally = tallies.first { $0.emoji == emoji }
                    let mine = tally?.mine ?? false
                    Button { Task { await toggle(emoji) } } label: {
                        HStack(spacing: 5) {
                            Text(emoji).font(.body)
                            if let count = tally?.count, count > 0 {
                                Text("\(count)")
                                    .font(.caption.weight(.bold))
                                    .monospacedDigit()
                                    .foregroundStyle(mine ? Theme.violet : Theme.textSecondary)
                            }
                        }
                        .padding(.horizontal, 11).padding(.vertical, 7)
                        .background(mine ? AnyShapeStyle(Theme.violet.opacity(0.16)) : AnyShapeStyle(Theme.fill),
                                    in: Capsule())
                        .overlay(Capsule().stroke(mine ? Theme.violet.opacity(0.6) : .clear, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .disabled(isWorking)
                    .accessibilityLabel("React \(emoji)\(tally.map { ", \($0.count)" } ?? "")")
                    .accessibilityAddTraits(mine ? .isSelected : [])
                }
            }
        }
        .task { tallies = (try? await service.reactions(communityID, postID: postID)) ?? [] }
    }

    private func toggle(_ emoji: String) async {
        isWorking = true
        defer { isWorking = false }
        do {
            let fresh = try await service.toggleReaction(communityID, postID: postID, emoji: emoji)
            withAnimation(.snappy(duration: 0.2)) { tallies = fresh }
            Haptics.light()
        } catch {
            Toasts.shared.showError(error)
        }
    }
}

// MARK: - Home nudge

/// Home-tab cards for milestones that just opened in the member's
/// communities. The host owns the list (and only shows this view when it's
/// non-empty) so an empty state takes up no room in the feed.
struct CommunityNudgeCards: View {
    @Binding var nudges: [CommunityNudgeDTO]
    /// Opens the community (by id).
    let onOpen: (UUID) -> Void

    private static let dismissedKey = "dismissedCommunityNudges"

    /// Recently opened milestones the member hasn't dismissed. Empty on any failure.
    static func load() async -> [CommunityNudgeDTO] {
        let all = (try? await CommunityService().nudges()) ?? []
        let dismissed = Set(UserDefaults.standard.stringArray(forKey: dismissedKey) ?? [])
        return all.filter { !dismissed.contains($0.milestoneID.uuidString) }
    }

    var body: some View {
        VStack(spacing: 10) {
            ForEach(nudges) { nudge in
                card(nudge)
            }
        }
    }

    private func dismiss(_ nudge: CommunityNudgeDTO) {
        // Keep the list from growing forever: newest 50 dismissals.
        let kept = (UserDefaults.standard.stringArray(forKey: Self.dismissedKey) ?? []).suffix(49)
        UserDefaults.standard.set(kept + [nudge.milestoneID.uuidString], forKey: Self.dismissedKey)
        withAnimation(.snappy(duration: 0.25)) {
            nudges.removeAll { $0.id == nudge.id }
        }
    }

    private func card(_ nudge: CommunityNudgeDTO) -> some View {
        HStack(spacing: 12) {
            Button { onOpen(nudge.communityID) } label: {
                HStack(spacing: 12) {
                    CachedAsyncImage(url: nudge.posterAsURL) { image in
                        image.resizable().scaledToFill()
                    } placeholder: {
                        Rectangle().fill(Theme.fill)
                            .overlay(Image(systemName: "theatermasks.fill").foregroundStyle(Theme.violet))
                    }
                    .frame(width: 44, height: 64)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Now open in \(nudge.communityName)")
                            .font(.caption2.weight(.heavy))
                            .textCase(.uppercase)
                            .foregroundStyle(Theme.violet)
                            .lineLimit(1)
                        Text([nudge.showTitle, nudge.milestoneTitle].compactMap { $0 }.joined(separator: " · "))
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(Theme.textPrimary)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                        Text("Watched it? Join the discussion.")
                            .font(.caption).foregroundStyle(Theme.textSecondary)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Button { dismiss(nudge) } label: {
                Image(systemName: "xmark")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(Theme.textSecondary)
                    .frame(width: 28, height: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Dismiss")
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            LinearGradient(colors: [Theme.violet.opacity(0.14), Theme.surface],
                           startPoint: .topLeading, endPoint: .bottomTrailing),
            in: RoundedRectangle(cornerRadius: 16, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(Theme.violet.opacity(0.35), lineWidth: 1)
        )
    }
}

// MARK: - Editor pieces

/// Inline "add a chat room" row: emoji + name + add button.
private struct AddChannelRow: View {
    let onAdd: (String, String?) async -> Void

    @State private var name = ""
    @State private var emoji = ""
    @State private var isWorking = false

    var body: some View {
        HStack(spacing: 8) {
            TextField("", text: $emoji, prompt: Text("💬").foregroundColor(.gray))
                .multilineTextAlignment(.center)
                .frame(width: 44)
                .padding(.vertical, 10)
                .background(Theme.fill, in: RoundedRectangle(cornerRadius: 10))
                .foregroundStyle(Theme.textPrimary)
                .accessibilityLabel("Room emoji")
            TextField("", text: $name, prompt: Text("Add a room — e.g. Episode talk").foregroundColor(.gray))
                .padding(.horizontal, 12).padding(.vertical, 10)
                .background(Theme.fill, in: RoundedRectangle(cornerRadius: 10))
                .foregroundStyle(Theme.textPrimary)
                .onSubmit { submit() }
            Button {
                submit()
            } label: {
                Group {
                    if isWorking { ProgressView().tint(Theme.onAccent).scaleEffect(0.7) }
                    else { Image(systemName: "plus").font(.body.weight(.semibold)) }
                }
                .frame(width: 36, height: 36)
                .background(canAdd ? AnyShapeStyle(Theme.accentGradient) : AnyShapeStyle(Theme.fill), in: Circle())
                .foregroundStyle(canAdd ? Theme.onAccent : Theme.textTertiary)
            }
            .buttonStyle(.plain)
            .disabled(!canAdd || isWorking)
            .accessibilityLabel("Add room")
        }
    }

    private var canAdd: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func submit() {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !isWorking else { return }
        let emojiValue = emoji.trimmingCharacters(in: .whitespaces)
        Task {
            isWorking = true
            defer { isWorking = false }
            await onAdd(trimmed, emojiValue.isEmpty ? nil : emojiValue)
            name = ""
            emoji = ""
        }
    }
}

/// Inline "add a milestone" card: title + optional date.
private struct AddMilestoneRow: View {
    let onAdd: (String, String?) async -> Void

    @State private var title = ""
    @State private var hasDate = false
    @State private var date = Date()
    @State private var isWorking = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            TextField("", text: $title,
                      prompt: Text("Add a milestone — e.g. Finale week").foregroundColor(.gray))
                .padding(.horizontal, 12).padding(.vertical, 10)
                .background(Theme.fill, in: RoundedRectangle(cornerRadius: 10))
                .foregroundStyle(Theme.textPrimary)
            HStack {
                Toggle(isOn: $hasDate) {
                    Text("Opens on").font(.caption).foregroundStyle(Theme.textSecondary)
                }
                .tint(Theme.gold)
                .fixedSize()
                if hasDate {
                    DatePicker("", selection: $date, displayedComponents: .date)
                        .labelsHidden()
                        .tint(Theme.gold)
                }
                Spacer()
                Button {
                    submit()
                } label: {
                    Group {
                        if isWorking { ProgressView().tint(Theme.onAccent).scaleEffect(0.7) }
                        else { Label("Add", systemImage: "plus").font(.caption.weight(.bold)) }
                    }
                    .padding(.horizontal, 14).padding(.vertical, 8)
                    .background(canAdd ? AnyShapeStyle(Theme.accentGradient) : AnyShapeStyle(Theme.fill),
                                in: Capsule())
                    .foregroundStyle(canAdd ? Theme.onAccent : Theme.textTertiary)
                }
                .buttonStyle(.plain)
                .disabled(!canAdd || isWorking)
            }
        }
        .clubCard()
    }

    private var canAdd: Bool {
        !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func submit() {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !isWorking else { return }
        let dateString = hasDate ? milestoneDateFormatter.string(from: date) : nil
        Task {
            isWorking = true
            defer { isWorking = false }
            await onAdd(trimmed, dateString)
            title = ""
            hasDate = false
        }
    }
}

// MARK: - Title search (shared by the pickers)

/// Search field + result list; calls back with the tapped title.
private struct TitleSearchList: View {
    let onPick: (MovieSummary) -> Void
    var isDisabled = false

    @State private var query = ""
    @State private var results: [MovieSummary] = []
    @State private var isSearching = false

    private let movies = MovieService()

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(Theme.textSecondary)
                TextField("", text: $query,
                          prompt: Text("Search movies & shows").foregroundColor(.gray))
                    .foregroundStyle(Theme.textPrimary)
                    .submitLabel(.search)
                    .onSubmit { Task { await search() } }
                if isSearching {
                    ProgressView().tint(Theme.textSecondary).scaleEffect(0.8)
                }
            }
            .padding(.horizontal, 12).padding(.vertical, 10)
            .background(Theme.fill, in: RoundedRectangle(cornerRadius: 12))

            ForEach(results) { movie in
                Button { onPick(movie) } label: {
                    HStack(spacing: 10) {
                        CachedAsyncImage(url: movie.posterURL) { image in
                            image.resizable().scaledToFill()
                        } placeholder: { Rectangle().fill(Theme.fill) }
                        .frame(width: 36, height: 52)
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(movie.title)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(Theme.textPrimary).lineLimit(1)
                            if let year = movie.year {
                                Text(year).font(.caption).foregroundStyle(Theme.textSecondary)
                            }
                        }
                        Spacer()
                    }
                    .padding(10)
                    .cardStyle(cornerRadius: 12)
                }
                .buttonStyle(.plain)
                .disabled(isDisabled)
            }
        }
    }

    private func search() async {
        let text = query.trimmingCharacters(in: .whitespaces)
        guard text.count >= 2 else { return }
        isSearching = true
        defer { isSearching = false }
        do {
            let response = try await movies.search(query: text)
            results = Array((response.search ?? []).prefix(8))
        } catch {
            Toasts.shared.showError(error)
        }
    }
}

/// Movie search → pick one title (used for "Up next").
private struct TitlePickerSheet: View {
    let title: String
    let onPick: (String) async -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var isSaving = false

    var body: some View {
        NavigationStack {
            ZStack {
                Theme.backgroundGradient.ignoresSafeArea()
                ScrollView {
                    TitleSearchList(onPick: { movie in
                        Task {
                            isSaving = true
                            defer { isSaving = false }
                            await onPick(movie.imdbID)
                            dismiss()
                        }
                    }, isDisabled: isSaving)
                    .padding()
                }
            }
            .navigationTitle(title)
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }.foregroundStyle(Theme.textSecondary)
                }
            }
        }
    }
}

// MARK: - Watch plan sheet

/// The one-decision setup: pick a title, answer at most three questions, and
/// the server builds the milestones and threads. Nothing here is required
/// beyond the title — every control starts on a sensible default.
struct WatchPlanSheet: View {
    let communityID: UUID
    var preselected: MovieSummary?
    /// The community already has milestones this plan will replace.
    let replacesMilestones: Bool
    let onDone: (CommunityStructureDTO) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var selected: MovieSummary?
    @State private var options: WatchPlanOptionsDTO?
    @State private var isLoadingOptions = false
    @State private var season = 1
    /// Episodes per milestone; 0 = the whole season in one.
    @State private var grouping = 1
    @State private var wholeCollection = false
    @State private var pace = "weekly"
    @State private var startDate = Date()
    @State private var isWorking = false

    private let service = CommunityService()

    var body: some View {
        NavigationStack {
            ZStack {
                Theme.backgroundGradient.ignoresSafeArea()
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        if let selected {
                            selectedCard(selected)
                            if let options {
                                planControls(options)
                            } else if isLoadingOptions {
                                ProgressView().tint(Theme.accent)
                                    .frame(maxWidth: .infinity).padding(.vertical, 24)
                            }
                        } else {
                            Text("Pick what the community is watching. We'll build the schedule from it.")
                                .font(.subheadline).foregroundStyle(Theme.textSecondary)
                            TitleSearchList(onPick: { movie in select(movie) })
                        }
                    }
                    .padding()
                }
            }
            .navigationTitle("Watch plan")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }.foregroundStyle(Theme.textSecondary)
                }
            }
            .onAppear {
                if selected == nil, let preselected { select(preselected) }
            }
        }
    }

    private func selectedCard(_ movie: MovieSummary) -> some View {
        HStack(spacing: 12) {
            CachedAsyncImage(url: movie.posterURL) { image in
                image.resizable().scaledToFill()
            } placeholder: { Rectangle().fill(Theme.fill) }
            .frame(width: 52, height: 76)
            .clipShape(RoundedRectangle(cornerRadius: 8))
            VStack(alignment: .leading, spacing: 3) {
                Text(movie.title)
                    .font(.headline).foregroundStyle(Theme.textPrimary).lineLimit(2)
                if let year = movie.year {
                    Text(year).font(.caption).foregroundStyle(Theme.textSecondary)
                }
            }
            Spacer()
            Button("Change") {
                selected = nil
                options = nil
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(Theme.gold)
            .disabled(isWorking)
        }
        .clubCard()
    }

    @ViewBuilder
    private func planControls(_ options: WatchPlanOptionsDTO) -> some View {
        if options.isSeries {
            if let total = options.totalSeasons, total > 1 {
                control("Season") {
                    Picker("Season", selection: $season) {
                        ForEach(1...total, id: \.self) { Text("Season \($0)").tag($0) }
                    }
                    .pickerStyle(.menu)
                    .tint(Theme.gold)
                }
            }
            control("A milestone for") {
                Picker("Milestone size", selection: $grouping) {
                    Text("Each episode").tag(1)
                    Text("Every 2").tag(2)
                    Text("Every 3").tag(3)
                    Text("Whole season").tag(0)
                }
                .pickerStyle(.segmented)
            }
        } else if let name = options.collectionName, let count = options.collectionCount {
            Toggle(isOn: $wholeCollection) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Watch the whole series")
                        .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.textPrimary)
                    Text("\(name) · \(count) films, one milestone each")
                        .font(.caption).foregroundStyle(Theme.textSecondary)
                }
            }
            .tint(Theme.gold)
            .clubCard()
        }

        control("Pace") {
            VStack(alignment: .leading, spacing: 10) {
                Picker("Pace", selection: $pace) {
                    Text("Weekly").tag("weekly")
                    Text("Daily").tag("daily")
                    Text("Air dates").tag("airDates")
                    Text("No dates").tag("none")
                }
                .pickerStyle(.segmented)
                if pace == "weekly" || pace == "daily" {
                    DatePicker("Kickoff", selection: $startDate, in: Date()..., displayedComponents: .date)
                        .font(.subheadline)
                        .foregroundStyle(Theme.textPrimary)
                        .tint(Theme.gold)
                }
                Text(paceCaption)
                    .font(.caption).foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }

        VStack(alignment: .leading, spacing: 10) {
            Text(summary(options))
                .font(.caption).foregroundStyle(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            Button { Task { await build(milestones: true) } } label: {
                Group {
                    if isWorking { ProgressView().tint(Theme.onAccent) }
                    else { Text("Build watch plan") }
                }
                .font(.headline).frame(maxWidth: .infinity).padding(.vertical, 13)
                .background(Theme.accentGradient, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .foregroundStyle(Theme.onAccent)
            }
            .buttonStyle(PressableButtonStyle())
            .disabled(isWorking)

            Button { Task { await build(milestones: false) } } label: {
                Text("Just set the title, no milestones")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.textSecondary)
                    .frame(maxWidth: .infinity).padding(.vertical, 8)
            }
            .buttonStyle(.plain)
            .disabled(isWorking)
        }
    }

    private func control<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.subheadline.weight(.bold)).foregroundStyle(Theme.textPrimary)
            content()
        }
        .clubCard()
    }

    private var paceCaption: String {
        switch pace {
        case "weekly": return "A new milestone opens for discussion every week."
        case "daily": return "A new milestone opens for discussion every day."
        case "airDates": return "Milestones open as episodes air. Anything already out is open right away."
        default: return "Everything is open from the start. Spoiler locks still apply."
        }
    }

    private func summary(_ options: WatchPlanOptionsDTO) -> String {
        var text = "You'll get a spoiler-free Kickoff, then spoiler-locked milestones with a thread "
        if options.isSeries {
            text += "for every episode."
        } else if wholeCollection {
            text += "for every film."
        } else {
            text = "You'll get a spoiler-free Kickoff and a spoiler-locked discussion for after the credits."
        }
        text += " Members unlock each one by marking it watched."
        if replacesMilestones {
            text += " This replaces the current milestones. Threads with comments move to the board."
        }
        return text
    }

    private func select(_ movie: MovieSummary) {
        selected = movie
        options = nil
        isLoadingOptions = true
        Task {
            defer { isLoadingOptions = false }
            do {
                let loaded = try await service.watchPlanOptions(communityID, imdbID: movie.imdbID)
                // Ignore a late answer for a title the moderator already changed.
                guard selected?.imdbID == movie.imdbID else { return }
                season = 1
                wholeCollection = false
                options = loaded
            } catch {
                selected = nil
                Toasts.shared.showError(error)
            }
        }
    }

    private func build(milestones: Bool) async {
        guard let options else { return }
        isWorking = true
        defer { isWorking = false }
        var plan = CreateWatchPlanRequest(imdbID: options.imdbID)
        plan.buildMilestones = milestones
        if options.isSeries {
            plan.season = season
            plan.episodesPerMilestone = grouping
        } else {
            plan.wholeCollection = wholeCollection
        }
        plan.pace = pace
        plan.startDate = milestoneDateFormatter.string(from: startDate)
        do {
            let updated = try await service.createWatchPlan(communityID, plan)
            Haptics.success()
            onDone(updated)
            dismiss()
        } catch {
            Toasts.shared.showError(error)
        }
    }
}

// MARK: - Header editor

/// Owner/moderator editor for the header: cover, tagline, about, and tags.
struct CommunityHeaderEditorSheet: View {
    let community: CommunityDTO
    let onSaved: (CommunityDTO) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var tagline: String
    @State private var about: String
    @State private var tags: [String]
    @State private var welcome: String
    @State private var showsModerator: Bool
    @State private var customTag = ""
    @State private var isSaving = false
    @State private var photoItem: PhotosPickerItem?
    /// A freshly cropped cover waiting to be saved (JPEG bytes).
    @State private var newCover: Data?
    @State private var removeCover = false
    #if canImport(UIKit)
    @State private var cropCandidate: AvatarCropCandidate?
    #endif

    private let service = CommunityService()
    private static let maxTags = 3
    private static let suggestedTags = [
        "Action", "Comedy", "Drama", "Horror", "Sci-Fi", "Fantasy", "Romance",
        "Thriller", "Animation", "Anime", "Documentary", "Classics", "Indie", "TV",
    ]

    init(community: CommunityDTO, onSaved: @escaping (CommunityDTO) -> Void) {
        self.community = community
        self.onSaved = onSaved
        _tagline = State(initialValue: community.tagline ?? "")
        _about = State(initialValue: community.description)
        _tags = State(initialValue: community.tags ?? [])
        _welcome = State(initialValue: community.welcomeMessage ?? "")
        _showsModerator = State(initialValue: community.showsModerator ?? true)
    }

    var body: some View {
        NavigationStack {
            ZStack {
                Theme.backgroundGradient.ignoresSafeArea()
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        coverSection
                        field("Tagline", caption: "\(tagline.count)/80 · one line under the name") {
                            TextField("", text: $tagline,
                                      prompt: Text("e.g. Weekly rewatches for horror diehards").foregroundColor(.gray))
                                .foregroundStyle(Theme.textPrimary)
                                .onChange(of: tagline) { tagline = String(tagline.prefix(80)) }
                        }
                        field("About", caption: "\(about.count)/300") {
                            TextField("", text: $about, axis: .vertical)
                                .lineLimit(3...6)
                                .foregroundStyle(Theme.textPrimary)
                                .onChange(of: about) { about = String(about.prefix(300)) }
                        }
                        tagsSection
                        field("Welcome note", caption: "\(welcome.count)/280 · pinned for members") {
                            TextField("", text: $welcome,
                                      prompt: Text("e.g. We watch one show at a time — jump in whenever!").foregroundColor(.gray),
                                      axis: .vertical)
                                .lineLimit(2...5)
                                .foregroundStyle(Theme.textPrimary)
                                .onChange(of: welcome) { welcome = String(welcome.prefix(280)) }
                        }
                        // It's the owner's name on the line, so only they see this.
                        if community.myRole == "owner" {
                            moderatorVisibilitySection
                        }
                    }
                    .padding()
                }
            }
            .navigationTitle("Edit header")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }.foregroundStyle(Theme.textSecondary)
                }
                ToolbarItem(placement: .confirmationAction) {
                    if isSaving {
                        ProgressView().tint(Theme.accent)
                    } else {
                        Button("Save") { Task { await save() } }
                            .foregroundStyle(Theme.accent)
                    }
                }
            }
            .onChange(of: photoItem) { _, newItem in
                guard let newItem else { return }
                #if canImport(UIKit)
                Task { await prepareCrop(newItem) }
                #endif
            }
            #if canImport(UIKit)
            .fullScreenCover(item: $cropCandidate) { candidate in
                AvatarCropView(image: candidate.image, isCircular: false, outputDimension: 900) { cropped in
                    // Stay comfortably under the server's cover size cap.
                    var data = cropped.jpegData(compressionQuality: 0.8)
                    if let size = data?.count, size > 500_000 {
                        data = cropped.jpegData(compressionQuality: 0.55)
                    }
                    newCover = data
                    removeCover = false
                }
            }
            #endif
        }
    }

    // MARK: Cover

    private var coverSection: some View {
        HStack(spacing: 14) {
            coverPreview
                .frame(width: 96, height: 96)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            VStack(alignment: .leading, spacing: 8) {
                Text("Cover")
                    .font(.subheadline.weight(.bold)).foregroundStyle(Theme.textPrimary)
                PhotosPicker(selection: $photoItem, matching: .images) {
                    Label("Choose photo", systemImage: "photo")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Theme.gold)
                        .padding(.horizontal, 12).padding(.vertical, 8)
                        .background(Theme.gold.opacity(0.12), in: Capsule())
                }
                if newCover != nil || (community.coverVersion != nil && !removeCover) {
                    Button {
                        newCover = nil
                        removeCover = true
                    } label: {
                        Text("Remove photo")
                            .font(.caption.weight(.semibold)).foregroundStyle(Theme.textSecondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            Spacer()
        }
        .clubCard()
    }

    @ViewBuilder
    private var coverPreview: some View {
        #if canImport(UIKit)
        if let newCover, let image = UIImage(data: newCover) {
            Image(uiImage: image).resizable().scaledToFill()
        } else if removeCover {
            CommunityArt.gradient(community.coverColorHex)
        } else {
            CommunityCoverBackground(community: community, iconSize: 40, iconOpacity: 0.22)
        }
        #else
        CommunityCoverBackground(community: community, iconSize: 40, iconOpacity: 0.22)
        #endif
    }

    #if canImport(UIKit)
    /// Loads the picked photo and hands it to the move-and-scale step.
    private func prepareCrop(_ item: PhotosPickerItem) async {
        defer { photoItem = nil }
        do {
            guard let data = try await item.loadTransferable(type: Data.self),
                  let image = UIImage(data: data) else {
                Toasts.shared.show("We couldn't read that image. Try a different photo.")
                return
            }
            // Cap the working copy so very large photos still pan and zoom smoothly.
            let longest = max(image.size.width, image.size.height)
            let limit: CGFloat = 2048
            var working = image
            if longest > limit {
                let ratio = limit / longest
                let target = CGSize(width: image.size.width * ratio, height: image.size.height * ratio)
                working = await image.byPreparingThumbnail(ofSize: target) ?? image
            }
            cropCandidate = AvatarCropCandidate(image: working)
        } catch {
            Toasts.shared.showError(error)
        }
    }
    #endif

    // MARK: Tags

    private var tagsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Tags")
                    .font(.subheadline.weight(.bold)).foregroundStyle(Theme.textPrimary)
                Spacer()
                Text("\(tags.count)/\(Self.maxTags)")
                    .font(.caption).foregroundStyle(Theme.textSecondary)
            }
            // Selected first (including custom ones), then the suggestions.
            let choices = tags + Self.suggestedTags.filter { suggestion in
                !tags.contains { $0.caseInsensitiveCompare(suggestion) == .orderedSame }
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(choices, id: \.self) { tag in
                        let isOn = tags.contains(tag)
                        Button { toggle(tag) } label: {
                            Text(tag)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(isOn ? Theme.onAccent : Theme.textPrimary)
                                .padding(.horizontal, 12).padding(.vertical, 8)
                                .background(isOn ? AnyShapeStyle(Theme.gold) : AnyShapeStyle(Theme.fill),
                                            in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .disabled(!isOn && tags.count >= Self.maxTags)
                        .opacity(!isOn && tags.count >= Self.maxTags ? 0.45 : 1)
                        .accessibilityAddTraits(isOn ? .isSelected : [])
                    }
                }
            }
            if tags.count < Self.maxTags {
                HStack(spacing: 8) {
                    TextField("", text: $customTag,
                              prompt: Text("Or add your own").foregroundColor(.gray))
                        .font(.subheadline)
                        .foregroundStyle(Theme.textPrimary)
                        .onSubmit { addCustomTag() }
                        .onChange(of: customTag) { customTag = String(customTag.prefix(20)) }
                    Button("Add") { addCustomTag() }
                        .font(.caption.weight(.bold))
                        .foregroundStyle(Theme.gold)
                        .disabled(customTag.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                .padding(.horizontal, 12).padding(.vertical, 9)
                .background(Theme.fill, in: RoundedRectangle(cornerRadius: 10))
            }
        }
        .clubCard()
    }

    // MARK: Moderator visibility

    private var moderatorVisibilitySection: some View {
        Toggle(isOn: $showsModerator) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Show me as moderator")
                    .font(.subheadline.weight(.bold)).foregroundStyle(Theme.textPrimary)
                Text(showsModerator
                     ? "Your name and photo appear under the community name."
                     : "The header won't say who moderates this community.")
                    .font(.caption).foregroundStyle(Theme.textSecondary)
            }
        }
        .tint(Theme.gold)
        .clubCard()
    }

    private func toggle(_ tag: String) {
        if let index = tags.firstIndex(of: tag) {
            tags.remove(at: index)
        } else if tags.count < Self.maxTags {
            tags.append(tag)
        }
    }

    private func addCustomTag() {
        let tag = customTag.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: ",", with: " ")
        guard !tag.isEmpty, tags.count < Self.maxTags,
              !tags.contains(where: { $0.caseInsensitiveCompare(tag) == .orderedSame }) else { return }
        tags.append(tag)
        customTag = ""
    }

    private func field<Content: View>(
        _ title: String, caption: String, @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(title)
                    .font(.subheadline.weight(.bold)).foregroundStyle(Theme.textPrimary)
                Spacer()
                Text(caption).font(.caption).foregroundStyle(Theme.textSecondary)
            }
            content()
                .padding(.horizontal, 12).padding(.vertical, 10)
                .background(Theme.fill, in: RoundedRectangle(cornerRadius: 10))
        }
        .clubCard()
    }

    private func save() async {
        isSaving = true
        defer { isSaving = false }
        var changes = UpdateCommunityRequest(
            tagline: tagline.trimmingCharacters(in: .whitespacesAndNewlines),
            description: about.trimmingCharacters(in: .whitespacesAndNewlines),
            tags: tags,
            welcomeMessage: welcome.trimmingCharacters(in: .whitespacesAndNewlines)
        )
        // Only sent when the owner actually flipped it.
        if showsModerator != (community.showsModerator ?? true) {
            changes.showsModerator = showsModerator
        }
        if let newCover {
            changes.coverImageBase64 = newCover.base64EncodedString()
        } else if removeCover, community.coverVersion != nil {
            changes.coverImageBase64 = ""
        }
        do {
            let updated = try await service.update(community.id, changes)
            Haptics.success()
            onSaved(updated)
            dismiss()
        } catch {
            Toasts.shared.showError(error)
        }
    }
}

// MARK: - Preview

#if DEBUG
private struct ClubPreviewHost: View {
    let isMember: Bool
    @State var isEditing: Bool
    var showsHeader = true
    @State private var structure = CommunityStructureDTO(
        channels: [
            CommunityChannelDTO(id: nil, name: "Lobby", emoji: "🛋️", sortOrder: -1, messageCount: 321, unreadCount: 12),
            CommunityChannelDTO(id: UUID(), name: "Intros", emoji: "👋", sortOrder: 0, messageCount: 401, unreadCount: 0),
            CommunityChannelDTO(id: UUID(), name: "Recs", emoji: "🍿", sortOrder: 1, messageCount: 413, unreadCount: 3),
            CommunityChannelDTO(id: UUID(), name: "Book vs show", emoji: "📚", sortOrder: 2, messageCount: 58),
        ],
        currentlyWatching: CurrentlyWatchingDTO(
            imdbID: "tt14688458", title: "Silo", year: "2023–", posterURL: nil, type: "series", season: 1
        ),
        milestones: [
            CommunityMilestoneDTO(
                id: UUID(), title: "Kickoff", date: "2026-12-14", sortOrder: 0,
                threads: [CommunityThreadDTO(postID: UUID(), title: "Hopes & predictions (no spoilers)", commentCount: 37)],
                spoilerLocked: false, watchedByMe: true, watchedCount: 31
            ),
            CommunityMilestoneDTO(
                id: UUID(), title: "Episodes 1–2", date: "2026-12-21", sortOrder: 1,
                threads: [
                    CommunityThreadDTO(postID: UUID(), title: "E1 · Freedom Day", commentCount: 9, newCount: 3),
                    CommunityThreadDTO(postID: UUID(), title: "E2 · Holston's Pick", commentCount: 0),
                ],
                season: 1, episodeStart: 1, episodeEnd: 2,
                spoilerLocked: true, watchedByMe: true, watchedCount: 24
            ),
            CommunityMilestoneDTO(
                id: UUID(), title: "Episodes 3–4", date: "2026-12-28", sortOrder: 2,
                threads: [CommunityThreadDTO(postID: UUID(), title: "E3 · Machines", commentCount: 4)],
                season: 1, episodeStart: 3, episodeEnd: 4,
                spoilerLocked: true, watchedByMe: false, watchedCount: 12
            ),
            CommunityMilestoneDTO(
                id: UUID(), title: "Episodes 5–6", date: "2027-01-04", sortOrder: 3,
                threads: [CommunityThreadDTO(postID: UUID(), title: "E5 · The Janitor's Boy", commentCount: 0)],
                season: 1, episodeStart: 5, episodeEnd: 6,
                spoilerLocked: true, watchedByMe: false, watchedCount: 0
            ),
        ],
        upNext: [CommunityShelfTitleDTO(id: UUID(), imdbID: "tt1", title: "Severance", year: "2022–", posterURL: nil)],
        watched: [CommunityShelfTitleDTO(id: UUID(), imdbID: "tt2", title: "Dark", year: "2017–2020", posterURL: nil)],
        memberCount: 40,
        canEdit: true
    )

    private var community: CommunityDTO {
        CommunityDTO(
            id: UUID(), name: "Silo Watchers", slug: "silo",
            description: "Theories, rewatches, and weekly episode talk for Silo fans.",
            category: "TV", coverColorHex: "2C3E50", coverImageURL: nil, isOfficial: true,
            status: "live", guidelines: "Be kind.", memberCount: 3900,
            isMember: isMember, myRole: isMember ? "owner" : nil, hasAcceptedGuidelines: isMember,
            tagline: "Weekly descent into the silo",
            tags: ["Sci-Fi", "Mystery", "TV"],
            lastActivityAt: Date().addingTimeInterval(-3600),
            moderatorName: "Sophia Altman",
            welcomeMessage: "We watch one show at a time, and it's normal to join midway through."
        )
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if showsHeader {
                        CommunityHeaderView(community: community)
                        CommunityPillsRow(community: community)
                        CommunityWelcomeBanner(community: community)
                    }
                    CommunityClubSections(
                        community: community, structure: $structure,
                        isEditing: $isEditing, onWatchTogether: { _ in }
                    )
                }
                .padding()
            }
            .background(Theme.backgroundGradient.ignoresSafeArea())
        }
    }
}

#Preview("Member") {
    ClubPreviewHost(isMember: true, isEditing: false).preferredColorScheme(.dark)
}

#Preview("Catch up") {
    CatchUpSheet(
        structure: CommunityStructureDTO(
            channels: [],
            currentlyWatching: CurrentlyWatchingDTO(imdbID: "tt1", title: "Silo", year: "2023–", posterURL: nil),
            milestones: [
                CommunityMilestoneDTO(id: UUID(), title: "Episodes 1–2", date: nil, sortOrder: 1, threads: [], spoilerLocked: true),
                CommunityMilestoneDTO(id: UUID(), title: "Episodes 3–4", date: nil, sortOrder: 2, threads: [], spoilerLocked: true),
            ],
            canEdit: false
        ),
        onPick: { _ in }
    )
    .preferredColorScheme(.dark)
}

#Preview("Sections") {
    ClubPreviewHost(isMember: true, isEditing: false, showsHeader: false).preferredColorScheme(.dark)
}

#Preview("Editing") {
    ClubPreviewHost(isMember: true, isEditing: true, showsHeader: false).preferredColorScheme(.dark)
}

#Preview("Not joined") {
    ClubPreviewHost(isMember: false, isEditing: false, showsHeader: false).preferredColorScheme(.light)
}
#endif
