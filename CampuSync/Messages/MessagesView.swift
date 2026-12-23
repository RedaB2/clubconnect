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
    @State private var compactColumn = NavigationSplitViewColumn.sidebar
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
        NavigationSplitView(columnVisibility: $columns, preferredCompactColumn: $compactColumn) {
            List(selection: $selected) {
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
        } detail: {
            Group {
                if let selected {
                    if let member = selected.member {
                        MessageThreadView(member: member, club: selected.club) { await reload() }
                            .id(selected)
                    } else {
                        CommunityChatView(club: selected.club) { latest in
                            previewRequest = UUID()
                            previews[selected.club.id] = latest
                        }
                        .brandScope(selected.club)
                        .id(selected)
                    }
                } else {
                    ContentUnavailableView("Your conversations", systemImage: "bubble.left.and.bubble.right",
                        description: Text("Select a conversation or write to a club member."))
                        .frame(maxWidth: .infinity, maxHeight: .infinity).background(theme.canvas)
                }
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { detailWidth = $0 }
        }
        .navigationSplitViewStyle(.balanced)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { splitWidth = $0 }
        .onChange(of: columns) { _, visible in
            // The system can collapse the inbox while the tab loads, leaving nothing to choose from.
            if visible != .all, selected == nil { columns = .all }
        }
        .onChange(of: selected) { _, next in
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
        .sheet(isPresented: $composing) {
            RecipientPicker(clubs: clubs, initialClubID: filter) { member, club in
                composing = false
                selected = MessageDestination(member: member, club: club)
                compactColumn = .detail
            }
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
        let author = latest.sender == store.me.id ? "You" : latest.senderName
        return "\(author): \(latest.body)"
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
    @State private var members: [Member] = []
    @State private var loadedClubID: String?
    @State private var problem: String?
    @State private var query = ""

    init(clubs: [Club], initialClubID: String?, select: @escaping (Member, Club) -> Void) {
        self.clubs = clubs
        self.select = select
        _clubID = State(initialValue: initialClubID ?? clubs.first?.id ?? "")
    }

    var body: some View {
        NavigationStack {
            let club = clubs.first { $0.id == clubID }
            let search = query.communityTrimmed
            let visible = members.filter {
                $0.id != store.me.id && (search.isEmpty || $0.name.localizedStandardContains(search) || $0.major.localizedStandardContains(search))
            }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
            List {
                if clubs.count > 1 {
                    Section {
                        Picker("Club", selection: $clubID) { ForEach(clubs) { Text($0.name).tag($0.id) } }
                            .accessibilityIdentifier("message-recipient-club")
                    }.listRowBackground(theme.surface)
                }
                if loadedClubID != clubID {
                    ProgressView("Loading members").listRowBackground(Color.clear)
                } else if let problem {
                    Text(problem).listRowBackground(theme.surface)
                    Button("Try again") { Task { await loadMembers(in: clubID) } }
                } else if visible.isEmpty {
                    if search.isEmpty {
                        ContentUnavailableView("No other members yet", systemImage: "person.2",
                            description: Text("You can message other people once they join this club.")).listRowBackground(Color.clear)
                    } else { ContentUnavailableView.search(text: search).listRowBackground(Color.clear) }
                } else if let club {
                    Section {
                        ForEach(visible) { member in
                            Button { select(member, club) } label: { DirectoryPersonRow(member: member) }
                                .accessibilityLabel(member.name).listRowBackground(theme.surface)
                        }
                    } header: { SocialSectionHeading(title: "\(club.name) members", count: visible.count) }
                }
            }
            .listStyle(.insetGrouped)
            .brandListBackground()
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Name or major")
            .navigationTitle("New message")
            .navigationBarTitleDisplayMode(.large)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
            .task(id: clubID) { await loadMembers(in: clubID) }
        }
    }

    private func loadMembers(in id: String) async {
        loadedClubID = nil
        problem = nil
        do {
            let fresh: [Member]
            if store.isPreview { fresh = store.sampleMessageMembers(in: id) }
            else if store.club.id == id { fresh = store.members }
            else {
                let data = try await store.rpc("message_recipients", body: JSONEncoder().encode(["c": id]))
                fresh = try JSONDecoder().decode([Member].self, from: data)
            }
            try Task.checkCancellation()
            guard id == clubID else { return }
            members = fresh
            loadedClubID = id
        } catch {
            guard !Task.isCancelled, id == clubID else { return }
            problem = error.localizedDescription
            loadedClubID = id
        }
    }
}
