import SwiftUI

struct MessageThreadView: View {
    @Environment(\.brandTheme) private var theme
    @Environment(ClubStore.self) private var store
    @Environment(\.scenePhase) private var scene
    @Environment(\.horizontalSizeClass) private var width
    let member: Member
    let club: Club
    var refreshInbox: (() async -> Void)? = nil
    @State private var showingProfile = false
    @State private var messages: [DirectMessage] = []
    @State private var queue: [DirectMessage] = []
    @State private var refusals: [String: String] = [:]
    @State private var draft = ""
    @State private var older = false
    @State private var loading = true
    @State private var updating = false
    @State private var needsRefresh = false
    @State private var problem: String?
    @State private var scrollTarget: ConversationScrollTarget?
    @State private var atBottom = true
    @State private var hasNewMessages = false
    @State private var onScreen = false
    @State private var readThrough: String?
    @State private var unavailable: String?

    var body: some View {
        ScrollViewReader { reader in
            ScrollView {
                let transcript = rows
                LazyVStack(spacing: 12) {
                    if older { Button("Load earlier messages") { Task { await loadOlder() } }.padding(8) }
                    if loading && transcript.isEmpty { ProgressView().accessibilityLabel("Loading conversation") }
                    else if transcript.isEmpty && problem == nil {
                        ContentUnavailableView {
                            MemberPortrait(name: member.name, imageData: member.photoData, diameter: 72)
                            Text("Start the conversation")
                        } description: {
                            Text("Send a private message to \(member.name).")
                        }
                    }
                    ForEach(Array(transcript.enumerated()), id: \.element.id) { index, message in
                        // One row per message. As separate rows, scrolling to a day's first message stops at its date.
                        VStack(spacing: 12) {
                            if index == 0 || !Calendar.current.isDate(message.sentAt, inSameDayAs: transcript[index - 1].sentAt) {
                                MessageDayDivider(date: message.sentAt)
                            }
                            bubble(message)
                        }.id(message.id)
                    }
                }
                .padding(.horizontal, 18).padding(.vertical, 18)
                .frame(maxWidth: 710)
                .frame(maxWidth: .infinity)
                .tracksEnd($atBottom, stay: showNewest) {
                    hasNewMessages = false
                    // If this fails, the next update tries again.
                    Task { try? await markRead() }
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .background(theme.canvas)
            .startsAtNewestMessage()
            .scrolls(reader, to: $scrollTarget)
            .offersNewMessages($hasNewMessages, show: showNewest)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if store.isBlocked(member.id) {
                BlockedNotice(member: member)
                    .frame(maxWidth: 710).padding(.horizontal, 14).padding(.vertical, 7)
                    .frame(maxWidth: .infinity).background(theme.canvas)
            } else {
                MessageComposer(draft: $draft, recipientLabel: "Message to \(member.name)", problem: problem ?? unavailable ?? refusal,
                                retry: problem == nil && unavailable != nil ? nil : retry, send: { Task { await send() } })
            }
        }
        .navigationTitle(member.name)
        .modifier(ThreadClubSubtitle(memberName: member.name, clubName: club.name))
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            onScreen = true
            if draft.isEmpty { draft = MessageMailbox(store, clubID: club.id).draft(for: member.id) }
        }
        .onDisappear { onScreen = false }
        // Rotating a large iPhone replaces this view, so the draft is saved as it is written.
        .onChange(of: draft) { _, text in MessageMailbox(store, clubID: club.id).saveDraft(text, for: member.id) }
        .toolbar(width == .compact ? .hidden : .automatic, for: .tabBar)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { showingProfile = true } label: {
                    MemberPortrait(name: member.name, imageData: member.photoData, diameter: 32)
                        .frame(minWidth: 44, minHeight: 44)
                }
                .accessibilityLabel("View profile of " + member.name)
            }
        }
        .sheet(isPresented: $showingProfile) {
            NavigationStack {
                MemberProfile(member: member, club: club)
                    .navigationTitle("Member profile").navigationBarTitleDisplayMode(.inline)
                    .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { showingProfile = false } } }
            }
        }
        .task(id: "\(club.id)/\(store.me.id)/\(member.id)/\(scene == .active)") {
            guard scene == .active else { return }
            unavailable = nil
            await MessageLiveUpdates(store: store, club: club.id).listen {
                await refresh()
                await refreshInbox?()
                return problem == nil && queue.allSatisfy { refusals[$0.id] != nil }
            }
        }
    }

    private var rows: [DirectMessage] {
        let confirmed = Set(messages.map(\.id))
        return messages + queue.filter { !confirmed.contains($0.id) }
    }

    private func bubble(_ message: DirectMessage) -> some View {
        let mine = message.sender == store.me.id
        let waiting = queue.contains { $0.id == message.id }
        let refused = waiting && refusals[message.id] != nil
        let status = refused ? "Not sent" : waiting ? "Queued" : (mine && message.id == messages.last?.id ? (message.readAt == nil ? "Sent" : "Read") : "")
        let post = ClubPost(kind: .direct, id: message.id, clubID: club.id, mine: mine)
        return PostActions(post: post) { actions in
            let menu = Group {
                Button("Copy", systemImage: "doc.on.doc") { UIPasteboard.general.string = message.body }
                if !waiting { actions }
                else if refused || (!updating && problem != nil && !store.sendingMessages.contains(message.id)) {
                    Button("Remove from outbox", role: .destructive) {
                        do {
                            let mailbox = MessageMailbox(store, clubID: club.id)
                            try mailbox.discard(message.id)
                            queue = try mailbox.pending(member.id)
                        } catch { problem = error.localizedDescription }
                    }
                }
            }
            MessageBubble(text: message.body, sentAt: message.sentAt, mine: mine, status: status, actions: menu)
                .accessibilityElement(children: .combine)
                .accessibilityActions { menu }
                .accessibilityLabel("\(mine ? "You" : member.name), \(message.body), \(message.sentAt.formatted()), \(status)")
        }
    }

    private func send() async {
        guard !draft.communityTrimmed.isEmpty else { return }
        do {
            let mailbox = MessageMailbox(store, clubID: club.id)
            try mailbox.enqueue(draft, to: member)
            draft = ""
            queue = try mailbox.pending(member.id)
            atBottom = true
            scrollTarget = queue.last.map { .init(id: $0.id) }
            await refresh()
            await refreshInbox?()
        } catch { problem = error.localizedDescription }
    }

    private func showNewest() { scrollTarget = rows.last.map { .init(id: $0.id) } }

    /// Why a message of yours wasn't sent, shown when nothing else is wrong.
    private var refusal: String? { queue.lazy.compactMap { refusals[$0.id] }.first }

    private func retry() {
        // Only the messages this error is about. Another problem doesn't change what the server refused.
        if problem == nil, let refusal {
            do { try MessageMailbox(store, clubID: club.id).retryRefused(queue.filter { refusals[$0.id] == refusal }.map(\.id)) }
            catch { problem = error.localizedDescription }
        }
        Task {
            await refresh()
            // The inbox shows the same problem.
            await refreshInbox?()
        }
    }

    private func refresh() async {
        if updating { needsRefresh = true; return }
        updating = true
        defer { loading = false; finishLoading() }
        let mailbox = MessageMailbox(store, clubID: club.id)
        do {
            let shown = Set(rows.map(\.id))
            queue = try mailbox.pending(member.id)
            var deliveryProblem: String?
            do { try await mailbox.deliverPending(to: member.id) }
            catch is CancellationError { return }
            catch { deliveryProblem = error.localizedDescription }
            // Say so before the history arrives. Someone who left the club has none.
            refusals = try mailbox.refusals()
            guard unavailable == nil else { return }
            let page = try await mailbox.history(member.id)
            try Task.checkCancellation()
            let firstLoad = messages.isEmpty, known = shown.union(rows.map(\.id)), oldest = messages.first?.sentAt ?? .distantPast
            let pageIDs = Set(page.map(\.id))
            if messages.count >= 40, messages.contains(where: { pageIDs.contains($0.id) }) {
                messages = messages.filter { !pageIDs.contains($0.id) } + page
            } else {
                messages = page
                older = page.count == 40
            }
            queue = try mailbox.pending(member.id)
            // Your own delayed or unsent messages can come after something new.
            if let last = rows.last, page.contains(where: { !known.contains($0.id) && $0.sentAt > oldest }) {
                // Don't pull someone away from the history they're reading.
                if atBottom || firstLoad { scrollTarget = .init(id: last.id) } else { hasNewMessages = true }
            }
            problem = deliveryProblem
            try await markRead()
        } catch is CancellationError { return }
        catch where ClubStore.isRefusal(error) {
            // This person is no longer in the club. Ask again only when the conversation is next opened.
            unavailable = error.localizedDescription
            problem = nil
        } catch { if !Task.isCancelled { problem = error.localizedDescription } }
    }

    /// Only for messages someone can see: at the end of an open conversation, with the app in front.
    /// An update that began here can finish after the conversation closed or the app went to the background.
    private func markRead() async throws {
        guard onScreen, atBottom, UIApplication.shared.applicationState == .active,
              let last = messages.last(where: { $0.recipient == store.me.id && $0.readAt == nil }), last.id != readThrough else { return }
        let previous = readThrough
        readThrough = last.id
        do { try await MessageMailbox(store, clubID: club.id).markRead(member.id, through: last) }
        catch {
            readThrough = previous
            throw error
        }
    }

    private func finishLoading() {
        updating = false
        if needsRefresh {
            needsRefresh = false
            Task { await refresh() }
        }
    }

    private func loadOlder() async {
        guard !updating, let first = messages.first else { return }
        updating = true
        defer { finishLoading() }
        do {
            let page = try await MessageMailbox(store, clubID: club.id).history(member.id, cursor: first.id)
            messages.insert(contentsOf: page, at: 0)
            older = page.count == 40
            scrollTarget = .init(id: first.id, anchor: .top)
        } catch { problem = error.localizedDescription }
    }
}
