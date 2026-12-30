import SwiftUI

enum HomeRoute: Hashable {
    case calendar(UUID), about, announcement(UUID), event(String)
}

/// Home owns one navigation stack. A club change resets both the stack and the feed.
struct CommunityHome: View {
    @Environment(ClubStore.self) private var store
    @Environment(\.brandTheme) private var theme
    @Environment(\.scenePhase) private var phase
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.horizontalSizeClass) private var width
    @Binding var path: [HomeRoute]
    /// Reviewing can switch clubs, which rebuilds this screen, so the sheet belongs to whoever shows it.
    let reviewLeadership: (Club) -> Void
    @State private var sheet: HomeSheet?
    @State private var posts: [ClubAnnouncement] = []
    @State private var polls: [CommunityPoll] = []
    @State private var errors: [String] = []
    @State private var announcementRequest = UUID()
    @State private var pollRequest = UUID()
    @State private var loaded = false
    @State private var pageWidth: CGFloat = 0

    /// Only a wide iPad window has its tabs in the same bar.
    private var clubNameWidth: CGFloat {
        guard UIDevice.current.userInterfaceIdiom == .pad, width == .regular, pageWidth > 0 else { return 150 }
        return ActiveClubMenu.nameWidth(besideTabsIn: pageWidth)
    }

    var body: some View {
        NavigationStack(path: $path) {
            feed
                .refreshable {
                    await store.refresh()
                    await reload()
                }
                .navigationTitle("Home").navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) { ActiveClubMenu(nameWidth: clubNameWidth) }
                    ToolbarItem(placement: .principal) {
                        CampuSyncMark(variant: .launch)
                            .frame(height: 28)
                            .accessibilityElement()
                            .accessibilityLabel("Home")
                            .accessibilityAddTraits(.isHeader)
                            .accessibilityIdentifier("home-logo")
                    }
                    ToolbarItemGroup(placement: .topBarTrailing) {
                        Button("Member pass", systemImage: "qrcode") { sheet = .pass }
                            .accessibilityIdentifier("home-member-pass")
                        if store.canPublishAnnouncements(in: store.club.id) {
                            Menu {
                                Button("New announcement", systemImage: "megaphone") { sheet = .announcement }
                                Button("New poll", systemImage: "chart.bar") { sheet = .poll }
                                if store.isAdmin {
                                    Button("Create event", systemImage: "calendar.badge.plus") { sheet = .event }
                                }
                            } label: { Label("Create post", systemImage: "plus") }
                            .accessibilityIdentifier("create-post")
                        }
                    }
                }
                .navigationDestination(for: HomeRoute.self) { route in
                    switch route {
                    case .calendar(let id):
                        EventsView { path.append(.event($0)) }.id(id)
                    case .about:
                        CommunityAbout()
                    case .announcement(let id):
                        if let post = posts.first(where: { $0.id == id }), !store.isDeleted(id.uuidString) {
                            AnnouncementDetail(post: post) { path.removeAll { $0 == route } }
                        } else {
                            AnnouncementBoard(club: store.club)
                        }
                    case .event(let id):
                        EventDetailView(eventID: id)
                    }
                }
                .sheet(item: $sheet) { item in
                    switch item {
                    case .pass: MemberPassView()
                    case .announcement:
                        AnnouncementComposer(club: store.club) { board in
                            announcementRequest = UUID()
                            posts = board.posts
                        }
                    case .poll:
                        PollComposer(club: store.club) { poll in
                            pollRequest = UUID()
                            polls.removeAll { $0.id == poll.id }
                            polls.insert(poll, at: 0)
                        }
                    case .event:
                        EventEditorView(event: nil) { path.append(.event($0)) }
                    }
                }
                .task { await reload() }
                .task(id: polls.map(\.closeDate)) {
                    // Results can change on another device while a member leaves Home open.
                    let deadlines = Set(polls.map(\.closeDate)).sorted().filter { $0 > .now }
                    for deadline in deadlines {
                        do { try await Task.sleep(for: .seconds(max(0, deadline.timeIntervalSinceNow) + 0.5)) }
                        catch { return }
                        await reload()
                    }
                }
                .onChange(of: phase) { _, newPhase in
                    if newPhase == .active { Task { await reload() } }
                }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { pageWidth = $0 }
    }

    private var feed: some View {
        TimelineView(.periodic(from: .now, by: 60)) { clock in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 16) {
                    heading
                    ClubLeadershipReminder(now: clock.date, review: reviewLeadership)
                    if !errors.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            ForEach(errors, id: \.self) { Text($0).font(.subheadline) }
                            Button("Try again") { Task { await reload() } }
                        }
                    }
                    let items = updates(at: clock.date)
                    if items.isEmpty && errors.isEmpty {
                        if loaded {
                            ContentUnavailableView("No updates yet", systemImage: "newspaper",
                                description: Text("Announcements, polls and upcoming events from " + store.club.name + " will appear here."))
                        } else {
                            ProgressView("Loading updates…").frame(maxWidth: .infinity)
                        }
                    }
                    ForEach(items) { item in
                        switch item {
                        case .announcement(let post):
                            PostActions(post: ClubPost(post, in: store.club)) { actions in
                                Button { path.append(.announcement(post.id)) } label: {
                                    AnnouncementCard(post: post)
                                }
                                .buttonStyle(.plain)
                                .contentShape(.contextMenuPreview, .rect(cornerRadius: 22))
                                .contextMenu { actions }
                                .accessibilityActions { actions }
                            }
                        case .poll(let poll):
                            PollCard(poll: poll) { result in
                                pollRequest = UUID()
                                if let index = polls.firstIndex(where: { $0.id == result.id }) { polls[index] = result }
                            }
                        case .event(let event):
                            FeedEventCard(event: event) { path.append(.event(event.id)) }
                        }
                    }
                }
                .padding(.horizontal, 18).padding(.bottom, 28).padding(.top, 4)
                .frame(maxWidth: 680).frame(maxWidth: .infinity)
            }
            .background(theme.canvas)
        }
    }

    private var heading: some View {
        let layout = typeSize > .xLarge
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(spacing: 10))
        return layout {
            HStack(spacing: 0) {
                Text("Updates").font(BrandTypography.largeTitle)
                    .foregroundStyle(theme.ink).accessibilityAddTraits(.isHeader)
                Button("About", systemImage: "info.circle") { path.append(.about) }
                    .labelStyle(.iconOnly).font(.title3).frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
                    .accessibilityIdentifier("community-about")
            }
            if typeSize <= .xLarge { Spacer(minLength: 0) }
            Button { path.append(.calendar(UUID())) } label: {
                Label("My events", systemImage: "calendar")
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 13).frame(minHeight: 44)
                    .background(theme.surface, in: Capsule())
            }
            .accessibilityIdentifier("my-events")
        }
    }

    private func updates(at date: Date) -> [FeedItem] {
        let registrations = Set(store.tickets.map(\.eventID))
        let events = store.events.filter { $0.endsAt > date && ($0.canceledAt == nil || registrations.contains($0.id)) }
        let posts = posts.filter { !store.isDeleted($0.id.uuidString) }
        let polls = polls.filter { !store.isDeleted($0.id.uuidString) }
        return (posts.map(FeedItem.announcement) + polls.map(FeedItem.poll) + events.map(FeedItem.event))
            .sorted { $0.date == $1.date ? $0.id < $1.id : $0.date > $1.date }
    }

    private func reload() async {
        let id = UUID()
        announcementRequest = id
        pollRequest = id
        let club = store.club.id
        var failures: [String] = []
        async let board = store.announcementBoard(club)
        async let feedPolls = store.polls(club)
        do {
            let fresh = try await board
            if announcementRequest == id, !Task.isCancelled { posts = fresh.posts }
        } catch {
            if announcementRequest == id { failures.append("Couldn’t refresh announcements.") }
        }
        do {
            let fresh = try await feedPolls
            if pollRequest == id, !Task.isCancelled { polls = fresh }
        } catch {
            if pollRequest == id { failures.append("Couldn’t refresh polls.") }
        }
        guard !Task.isCancelled, announcementRequest == id || pollRequest == id else { return }
        errors = failures
        loaded = true
    }
}

private enum HomeSheet: String, Identifiable {
    case pass, announcement, poll, event
    var id: Self { self }
}

private enum FeedItem: Identifiable {
    case announcement(ClubAnnouncement), poll(CommunityPoll), event(ClubEvent)

    var id: String {
        switch self {
        case .announcement(let post): "announcement-" + post.id.uuidString
        case .poll(let poll): "poll-" + poll.id.uuidString
        case .event(let event): "event-" + event.id
        }
    }

    var date: Date {
        switch self {
        case .announcement(let post): Date(timeIntervalSince1970: post.postedAt)
        case .poll(let poll): Date(timeIntervalSince1970: poll.postedAt)
        case .event(let event): event.canceledAt ?? event.postedAt ?? .distantPast
        }
    }
}

private struct AnnouncementCard: View {
    @Environment(\.brandTheme) private var theme
    @Environment(\.dynamicTypeSize) private var typeSize
    let post: ClubAnnouncement

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            let heading = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                : AnyLayout(HStackLayout())
            heading {
                Label("Board update", systemImage: "megaphone.fill")
                    .font(.subheadline.weight(.semibold)).foregroundStyle(theme.accent)
                if !typeSize.isAccessibilitySize { Spacer() }
                Text(Date(timeIntervalSince1970: post.postedAt).formatted(.relative(presentation: .named)))
                    .font(.caption).foregroundStyle(.secondary)
                if !typeSize.isAccessibilitySize {
                    Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
                }
            }
            Text(post.title).font(BrandTypography.title3)
            Text(post.body).font(.callout).lineLimit(4)
        }
        .foregroundStyle(theme.ink)
        .frame(maxWidth: .infinity, alignment: .leading).padding(18)
        .background(theme.surface, in: .rect(cornerRadius: 22))
        .contentShape(.rect(cornerRadius: 22))
    }
}

private struct FeedEventCard: View {
    @Environment(ClubStore.self) private var store
    @Environment(\.brandTheme) private var theme
    @Environment(\.dynamicTypeSize) private var typeSize
    let event: ClubEvent
    let open: () -> Void
    @State private var reserving = false
    @State private var showRSVP = false
    private var ticket: EventTicket? { store.tickets.first { $0.eventID == event.id } }

    var body: some View {
        VStack(spacing: 0) {
            if let art = event.bundledArtwork, !typeSize.isAccessibilitySize {
                Button(action: open) {
                    Rectangle().fill(theme.wash).frame(height: 156)
                        .overlay { Image(art).resizable().scaledToFill().allowsHitTesting(false) }
                        .clipped()
                        .contentShape(Rectangle())
                        .overlay(alignment: .topLeading) { EventDateTile(date: event.startsAt, onImage: true).padding(14) }
                }.buttonStyle(.plain).accessibilityHidden(true)
            }
            let layout = typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
                : AnyLayout(HStackLayout(spacing: 12))
            layout {
                Button(action: open) {
                    VStack(alignment: .leading, spacing: 5) {
                        if event.canceledAt != nil {
                            Label("Canceled", systemImage: "calendar.badge.minus").font(.subheadline.weight(.semibold))
                        }
                        Text(event.title).font(BrandTypography.title3)
                        Text(event.startsAt.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day().hour().minute()))
                            .font(.subheadline.weight(.medium)).foregroundStyle(theme.accent)
                        Text(event.location).font(.subheadline).foregroundStyle(theme.ink.opacity(0.74))
                    }
                    .foregroundStyle(theme.ink).frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityIdentifier("event-" + event.id)

                if event.canceledAt == nil {
                    if let ticket {
                        Button(ticket.checkedIn ? "Checked in" : "Going", systemImage: "checkmark") { showRSVP = true }
                            .buttonStyle(.bordered).buttonBorderShape(.capsule)
                    } else {
                        Button("RSVP") {
                            reserving = true
                            Task {
                                defer { reserving = false }
                                do {
                                    try await store.setRSVP(eventID: event.id, attending: true)
                                    showRSVP = true
                                } catch { store.notice = error.localizedDescription }
                            }
                        }.buttonStyle(.borderedProminent).buttonBorderShape(.capsule)
                        .disabled(reserving).accessibilityIdentifier("feed-rsvp-" + event.id)
                    }
                }
            }.padding(16)
        }
        .background(theme.surface).clipShape(.rect(cornerRadius: 22))
        .sheet(isPresented: $showRSVP) { EventRSVPView(eventID: event.id) }
    }
}
