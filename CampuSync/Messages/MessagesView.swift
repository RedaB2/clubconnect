import SwiftUI

struct MessageMemberButton: View {
    @Environment(ClubStore.self) private var store
    let member: Member
    var body: some View {
        NavigationLink { MessageThreadView(member: member, club: store.club) } label: { Label("Message", systemImage: "bubble.left") }
    }
}

// Navigation identity includes the club so the same person can appear in two separate threads.
private struct MessageDestination: Hashable {
    // A community chat has no individual recipient.
    var member: Member?
    var club: Club

    static func == (lhs: Self, rhs: Self) -> Bool { lhs.member?.id == rhs.member?.id && lhs.club.id == rhs.club.id }
    func hash(into hasher: inout Hasher) { hasher.combine(club.id); hasher.combine(member?.id) }
}

private extension Optional<MessageDestination> {
    var path: [MessageDestination] {
        get { map { [$0] } ?? [] }
        set { self = newValue.last }
    }
}

struct MessagesView: View {
    @Environment(ClubStore.self) private var store
    @State private var filter: String?

    private var clubs: [Club] { store.catalog.filter(\.joined).map(\.club).sorted { ($0.name,$0.id) < ($1.name,$1.id) } }

    var body: some View {
        MessageInboxContent(clubs: clubs, filter: $filter)
            .id([store.me.id, store.isPreview ? store.sampleOwnerID : "live", filter ?? "", clubs.map(\.id).joined(separator: "/")])
            .onChange(of: clubs.map(\.id)) { _, ids in
                if let filter, !ids.contains(filter) { self.filter = nil }
            }
    }
}

private struct MessageInboxContent: View {
    @Environment(ClubStore.self) private var store
    @Environment(\.brandTheme) private var theme
    @Environment(\.scenePhase) private var scene
    @Environment(\.horizontalSizeClass) private var width
    let clubs: [Club]
    @Binding var filter: String?
    @State private var page: [InboxConversation] = []
    @State private var rows: [InboxConversation] = []
    @State private var previews: [String: CommunityMessage] = [:]
    @State private var previewRequest = UUID()
    @State private var previewProblem: String?
    @State private var showAllChats = false
    @State private var older = false
    @State private var loading = true
    @State private var busy = false
    @State private var needsRefresh = false
    @State private var problem: String?
    @State private var composing = false
    @State private var query = ""
    @State private var selected: MessageDestination?
    // Portrait iPads otherwise open on an empty conversation with the inbox hidden.
    @State private var columns = NavigationSplitViewVisibility.all
    @State private var splitWidth: CGFloat = 0
    @State private var detailWidth: CGFloat = 0

    private var account: AccountMessageInbox { AccountMessageInbox(store: store, clubFilter: filter) }
    private var filterName: String { clubs.first { $0.id == filter }?.name ?? "All clubs" }
    private var visibleChats: [Club] {
        let term = query.communityTrimmed
        return clubs.filter { club in
            guard filter == nil || filter == club.id else { return false }
            let preview = previews[club.id]
            return term.isEmpty || club.name.localizedStandardContains(term)
                || preview?.senderName.localizedStandardContains(term) == true
                || preview?.body.localizedStandardContains(term) == true
        }.sorted { (previews[$0.id]?.sentAt ?? .distantPast) > (previews[$1.id]?.sentAt ?? .distantPast) }
    }
    private var visible: [InboxConversation] {
        let term = query.communityTrimmed
        return rows.filter { row in
            term.isEmpty || row.member.name.localizedStandardContains(term) || row.latest.body.localizedStandardContains(term)
                || clubs.first(where: { $0.id == row.clubID })?.name.localizedStandardContains(term) == true
        }
    }

    var body: some View {
        Group {
            if width == .compact {
                // A collapsed split view tells a reopened conversation that it has left the screen, so it never loads.
                NavigationStack(path: $selected.path) {
                    inbox.navigationDestination(for: MessageDestination.self) { conversation($0) }
                }
            } else {
                NavigationSplitView(columnVisibility: $columns) { inbox } detail: {
                    Group {
                        if let selected { conversation(selected) } else {
                            ContentUnavailableView("Your conversations", systemImage: "bubble.left.and.bubble.right",
                                description: Text("Select a conversation or write to a club member."))
                                .frame(maxWidth: .infinity, maxHeight: .infinity).background(theme.canvas)
                        }
                    }
                    .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { detailWidth = $0 }
                }
                .navigationSplitViewStyle(.balanced)
            }
        }
        // The split view leaves the area around the iPad tab bar to whatever is behind it.
        .background(theme.canvas.ignoresSafeArea())
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { splitWidth = $0 }
        .onChange(of: columns) { _, visible in
            // The system can collapse the inbox while the tab loads, leaving nothing to choose from.
            if visible != .all, selected == nil { columns = .all }
        }
        .onChange(of: selected) { _, next in
            if next == nil { columns = .all }
            // Narrow iPad windows lay the inbox over the conversation. Move it aside once one is chosen.
            if next != nil, detailWidth > splitWidth - 200 { columns = .detailOnly }
        }
        .task(id: scene == .active) {
            guard scene == .active else { return }
            await MessageLiveUpdates(store: store).listen {
                await reload()
                return problem == nil
            }
        }
        .onChange(of: store.state.blockedIDs) {
            Task { await reloadChats(); await reload() }
        }
        .sheet(isPresented: $composing) {
            RecipientPicker(clubs: clubs, initialClubID: filter) { member, club in
                composing = false
                selected = MessageDestination(member: member, club: club)
            }
        }
    }

    @ViewBuilder private func conversation(_ destination: MessageDestination) -> some View {
        if let member = destination.member {
            MessageThreadView(member: member, club: destination.club) { await reload() }
                .id(destination)
        } else {
            CommunityChatView(club: destination.club) { latest in
                previewRequest = UUID()
                previews[destination.club.id] = latest
            }
            .brandScope(destination.club)
            .id(destination)
        }
    }

    private var inbox: some View {
        Group {
            if width == .compact { List { inboxRows } } else { List(selection: $selected) { inboxRows } }
        }
        .listStyle(.insetGrouped)
        .brandListBackground()
        .navigationTitle("Messages")
        .navigationBarTitleDisplayMode(.large)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Menu {
                    Picker("Filter by club", selection: $filter) {
                        Text("All clubs").tag(nil as String?)
                        ForEach(clubs) { Text($0.name).tag(Optional($0.id)) }
                    }
                } label: { Label(filterName, systemImage: "line.3.horizontal.decrease.circle").labelStyle(.titleAndIcon) }
                .accessibilityLabel("Filter by club, " + filterName)
                .accessibilityIdentifier("inbox-club-filter")
            }
            ToolbarItem(placement: .primaryAction) {
                Button("New message", systemImage: "square.and.pencil") { composing = true }
            }
        }
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Name, club or latest message")
        .navigationSplitViewColumnWidth(min: 300, ideal: 380, max: 520)
        .refreshable { await reloadChats(); await reload() }
        .task(id: scene == .active) {
            guard scene == .active else { return }
            // One bounded request for all previews, without opening a socket per club.
            while !Task.isCancelled {
                await reloadChats()
                guard !store.isPreview else { return }
                do { try await Task.sleep(for: .seconds(30)) } catch { return }
            }
        }
    }

    @ViewBuilder private var inboxRows: some View {
        let chats = visibleChats
        if !chats.isEmpty || previewProblem != nil { chatSection(chats) }
        if let problem {
            Section {
                Label(problem, systemImage: "exclamationmark.circle")
                Button("Try again") { Task { await reload() } }
            }.listRowBackground(theme.surface)
        }
        let filtered = visible
        let unread = filtered.filter { $0.unread > 0 }
        if !unread.isEmpty {
            Section {
                let byClub = Dictionary(grouping: unread, by: \.clubID)
                ForEach(clubs) { club in
                    if let conversations = byClub[club.id] { conversationRows(conversations, showClub: true) }
                }
            } header: { heading("Direct messages") }
        }
        let read = Dictionary(grouping: filtered.filter { $0.unread == 0 }, by: \.clubID)
        ForEach(clubs) { club in
            if let conversations = read[club.id] {
                Section { conversationRows(conversations, showClub: false) } header: {
                    heading(unread.isEmpty && (clubs.count == 1 || filter != nil) ? "Direct messages" : club.name)
                }
            }
        }
        if filtered.isEmpty {
            if loading { ProgressView("Loading messages").listRowBackground(Color.clear) }
            else if !query.communityTrimmed.isEmpty && chats.isEmpty { ContentUnavailableView.search(text: query).listRowBackground(Color.clear) }
            else if problem == nil && query.communityTrimmed.isEmpty {
                ContentUnavailableView("No direct messages yet", systemImage: "bubble.left.and.bubble.right",
                    description: Text(filter == nil ? "Start a conversation with someone in your clubs." : "Start a conversation in " + filterName + "."))
                    .listRowBackground(Color.clear)
            }
        }
        if older {
            Button("Earlier conversations") { Task { await loadOlder() } }
                .disabled(busy).listRowBackground(theme.surface)
        }
    }

    private func heading(_ title: String) -> some View {
        Text(title).font(BrandTypography.title3).foregroundStyle(theme.ink).textCase(nil)
    }

    private func chatSection(_ chats: [Club]) -> some View {
        Section {
            ForEach(showAllChats || !query.communityTrimmed.isEmpty ? chats : Array(chats.prefix(3))) { club in
                let destination = MessageDestination(member: nil, club: club)
                NavigationLink(value: destination) {
                    CommunityChatRow(club: club, latest: previews[club.id])
                }
                .listRowBackground(selected == destination ? theme.wash : theme.surface)
                .accessibilityIdentifier("community-chat-" + club.id)
            }
            if chats.count > 3 && query.communityTrimmed.isEmpty {
                Button(showAllChats ? "Show fewer chats" : "Show all \(chats.count) chats") {
                    withAnimation { showAllChats.toggle() }
                }.listRowBackground(theme.surface)
            }
            if let previewProblem {
                Text(previewProblem).font(.footnote).listRowBackground(theme.surface)
                Button("Retry chat previews") { Task { await reloadChats() } }.listRowBackground(theme.surface)
            }
        } header: { heading("Community chats") }
    }

    private func reloadChats() async {
        let request = UUID()
        previewRequest = request
        do {
            let fresh = try await account.chatPreviews()
            guard request == previewRequest else { return }
            previews = Dictionary(uniqueKeysWithValues: fresh.map { ($0.clubID, $0) })
            previewProblem = nil
        } catch is CancellationError { return }
        catch {
            guard !Task.isCancelled, request == previewRequest else { return }
            previewProblem = error.localizedDescription
        }
    }

    @ViewBuilder private func conversationRows(_ rows: [InboxConversation], showClub: Bool) -> some View {
        ForEach(rows) { row in
            if let club = clubs.first(where: { $0.id == row.clubID }) {
                let destination = MessageDestination(member: row.member, club: club)
                NavigationLink(value: destination) {
                    ConversationRow(member: row.member, thread: row, mine: row.latest.sender == store.me.id, clubName: showClub ? club.name : nil)
                }
                .listRowBackground(selected == destination ? theme.wash : theme.surface)
                .accessibilityIdentifier("conversation-" + row.clubID + "-" + row.member.id)
            }
        }
    }

    private func reload() async {
        guard !busy else { needsRefresh = true; return }
        busy = true
        defer { loading = false; finishLoading() }
        let source = account
        do {
            rows = try source.includingPending(page)
            var deliveryProblem: String?
            do { try await source.deliverPending() }
            catch is CancellationError { return }
            catch { deliveryProblem = error.localizedDescription }
            var fresh: [InboxConversation] = []
            var batch: [InboxConversation]
            // Reconcile all previously opened pages. A read can move a row out of
            // the first page, so retaining old pages without refetching loses ordering.
            repeat {
                batch = try await source.page(after: fresh.last)
                fresh.append(contentsOf: batch)
            } while batch.count == 40 && fresh.count < page.count
            try Task.checkCancellation()
            page = fresh
            older = batch.count == 40
            rows = try source.includingPending(page)
            problem = deliveryProblem
        } catch is CancellationError { return }
        catch { if !Task.isCancelled { problem = error.localizedDescription } }
    }

    private func loadOlder() async {
        guard !busy, let cursor = page.last else { return }
        busy = true
        defer { finishLoading() }
        do {
            let batch = try await account.page(after: cursor)
            let known = Set(page.map(\.id))
            page.append(contentsOf: batch.filter { !known.contains($0.id) })
            older = batch.count == 40
            rows = try account.includingPending(page)
            problem = nil
        } catch is CancellationError { return }
        catch { problem = error.localizedDescription }
    }

    private func finishLoading() {
        busy = false
        if needsRefresh {
            needsRefresh = false
            Task { await reload() }
        }
    }
}

/// Gives names the full row width at accessibility text sizes.
private struct InboxRowLayout<Content: View>: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    @ViewBuilder var content: () -> Content

    var body: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(alignment: .top, spacing: 13))
        layout { content() }
    }
}

private struct CommunityChatRow: View {
    @Environment(ClubStore.self) private var store
    let club: Club
    let latest: CommunityMessage?

    private var subtitle: String {
        guard let latest else { return "Chat with everyone in \(club.name)" }
        return latest.attributedText(mine: latest.sender == store.me.id, separator: ": ")
    }

    var body: some View {
        InboxRowLayout {
            ClubBadge(club: club, side: 48)
            InboxSummary(name: club.name, date: latest?.sentAt, subtitle: subtitle)
        }
        .padding(.vertical, 7)
    }
}

private struct ConversationRow: View {
    let member: Member
    let thread: InboxConversation
    let mine: Bool
    let clubName: String?

    var body: some View {
        InboxRowLayout {
            MemberPortrait(name: member.name, imageData: member.photoData, diameter: 48)
            InboxSummary(name: member.name, date: thread.latest.sentAt, subtitle: (mine ? "You: " : "") + thread.latest.body,
                         clubName: clubName, unread: thread.unread)
        }
        .padding(.vertical, 7)
    }
}

private struct InboxSummary: View {
    @Environment(\.brandTheme) private var theme
    @Environment(\.dynamicTypeSize) private var typeSize
    let name: String
    let date: Date?
    let subtitle: String
    var clubName: String? = nil
    var unread = 0

    private func timestamp(_ date: Date) -> String {
        if Calendar.current.isDateInToday(date) { return date.formatted(date: .omitted, time: .shortened) }
        if Calendar.current.isDateInYesterday(date) { return String(localized: "Yesterday") }
        return date.formatted(.dateTime.month(.abbreviated).day().year())
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 3))
                : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 7))
            layout {
                Text(name).font(.headline).foregroundStyle(theme.ink)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if let date { Text(timestamp(date)).font(.caption).foregroundStyle(theme.ink.opacity(0.72)) }
            }
            if let clubName { Text(clubName).font(.caption.weight(.semibold)).foregroundStyle(theme.ink.opacity(0.76)) }
            Text(subtitle)
                .font(.subheadline)
                .foregroundStyle(theme.ink.opacity(unread > 0 ? 0.94 : 0.76))
                .lineLimit(typeSize.isAccessibilitySize ? 4 : 2)
            if unread > 0 {
                HStack(spacing: 5) {
                    Circle().fill(theme.accent).frame(width: 6, height: 6)
                    Text("\(unread) unread").font(.caption.weight(.semibold)).foregroundStyle(theme.accent)
                }
            }
        }
    }
}

private struct RecipientPicker: View {
    @Environment(ClubStore.self) private var store
    @Environment(\.brandTheme) private var theme
    @Environment(\.dismiss) private var dismiss
    let clubs: [Club]
    let select: (Member, Club) -> Void
    @State private var clubID: String
    @State private var directory: RecipientListing?
    @State private var found: RecipientListing?
    @State private var problem: String?
    @State private var attempt = 0
    @State private var loadingMore: Request?
    @State private var query = ""

    init(clubs: [Club], initialClubID: String?, select: @escaping (Member, Club) -> Void) {
        self.clubs = clubs
        self.select = select
        _clubID = State(initialValue: initialClubID ?? clubs.first?.id ?? "")
    }

    private struct Request: Equatable { let clubID: String; let search: String; let attempt: Int }
    private var request: Request { Request(clubID: clubID, search: query.communityTrimmed, attempt: attempt) }

    /// Matches among the people already loaded show immediately, until the full search answers.
    private func shown(for request: Request) -> RecipientListing? {
        if let found, found.clubID == request.clubID, request.search.hasPrefix(found.search) {
            return request.search == found.search ? found : found.narrowed(to: request.search)
        }
        guard let directory, directory.clubID == request.clubID else { return nil }
        return request.search.isEmpty ? directory : directory.narrowed(to: request.search)
    }

    var body: some View {
        NavigationStack {
            let club = clubs.first { $0.id == clubID }
            let current = request
            let listing = shown(for: current)
            let visible = listing?.members ?? []
            List {
                if clubs.count > 1 {
                    Section {
                        Picker("Club", selection: $clubID) { ForEach(clubs) { Text($0.name).tag($0.id) } }
                            .accessibilityIdentifier("message-recipient-club")
                    }.listRowBackground(theme.surface)
                }
                if let club, !visible.isEmpty {
                    Section {
                        ForEach(visible) { member in
                            Button { select(member, club) } label: { DirectoryPersonRow(member: member) }
                                .accessibilityLabel(member.name).listRowBackground(theme.surface)
                                .onAppear {
                                    if member.id == visible.suffix(12).first?.id { Task { await loadMore() } }
                                }
                        }
                    } header: { SocialSectionHeading(title: "\(club.name) members", count: listing?.total ?? visible.count) }
                }
                if let problem {
                    Text(problem).listRowBackground(theme.surface)
                    Button("Try again") {
                        self.problem = nil
                        if listing?.isComplete == false, listing?.isPartial == false { Task { await loadMore() } } else { attempt += 1 }
                    }
                } else if visible.isEmpty, listing?.isPartial != false {
                    ProgressView("Loading members").listRowBackground(Color.clear)
                } else if visible.isEmpty {
                    if current.search.isEmpty {
                        ContentUnavailableView("No other members yet", systemImage: "person.2",
                            description: Text("You can message other people once they join this club.")).listRowBackground(Color.clear)
                    } else { ContentUnavailableView.search(text: current.search).listRowBackground(Color.clear) }
                } else if listing?.isComplete == false {
                    ProgressView().frame(maxWidth: .infinity).listRowBackground(Color.clear)
                        .accessibilityLabel("Loading more members")
                        .task(id: listing?.position) { await loadMore() }
                }
            }
            .listStyle(.insetGrouped)
            .brandListBackground()
            .scrollDismissesKeyboard(.immediately)
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Name or major")
            .navigationTitle("New message")
            .navigationBarTitleDisplayMode(.large)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
            .task(id: current) { await load(current) }
        }
    }

    private func load(_ current: Request) async {
        problem = nil
        // Clearing the search returns to the pages that were already open.
        if current.search.isEmpty { found = nil }
        if let listing = shown(for: current), !listing.isPartial { return }
        do {
            if !current.search.isEmpty, !store.hasFullRoster(of: current.clubID) { try await Task.sleep(for: .milliseconds(250)) }
            let page = try await store.messageRecipients(in: current.clubID, matching: current.search)
            guard current == request else { return }
            let listing = RecipientListing(clubID: current.clubID, search: current.search, page: page)
            if current.search.isEmpty { directory = listing } else { found = listing }
        } catch {
            guard !Task.isCancelled, current == request else { return }
            problem = error.localizedDescription
        }
    }

    private func loadMore() async {
        let current = request
        guard loadingMore != current, problem == nil, var listing = shown(for: current), !listing.isPartial, !listing.isComplete else { return }
        loadingMore = current
        defer { if loadingMore == current { loadingMore = nil } }
        do {
            let page = try await store.messageRecipients(in: current.clubID, matching: current.search, after: listing.members.last)
            guard current == request else { return }
            listing.append(page)
            if current.search.isEmpty { directory = listing } else { found = listing }
        } catch {
            guard !Task.isCancelled, current == request else { return }
            problem = error.localizedDescription
        }
    }
}
