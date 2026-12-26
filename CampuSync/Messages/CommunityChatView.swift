import SwiftUI

struct CommunityChatView: View {
    @Environment(ClubStore.self) private var store
    @Environment(\.brandTheme) private var theme
    @Environment(\.scenePhase) private var scene
    @Environment(\.horizontalSizeClass) private var width
    let club: Club
    let onLatest: (CommunityMessage?) -> Void
    @State private var messages: [CommunityMessage] = []
    @State private var hasEarlier = false
    @State private var loading = true
    @State private var loadingEarlier = false
    @State private var queue: [CommunityMessage] = []
    @State private var refusals: [String: String] = [:]
    @State private var draft = ""
    @State private var updating = false
    @State private var needsRefresh = false
    @State private var problem: String?
    @State private var scrollTarget: ConversationScrollTarget?
    @State private var atBottom = true
    @State private var hasNewMessages = false
    /// The message whose sender someone is about to block.
    @State private var blocking: String?

    private var mailbox: MessageMailbox { MessageMailbox(store, clubID: club.id) }
    private var rows: [CommunityMessage] {
        let confirmed = Set(messages.map(\.id))
        // The server leaves out blocked people too. This also covers messages that had already loaded.
        return messages.filter { !store.isBlocked($0.sender) } + queue.filter { !confirmed.contains($0.id) }
    }

    var body: some View {
        ScrollViewReader { reader in
            ScrollView {
                LazyVStack(spacing: 12) {
                    if hasEarlier {
                        Button("Load earlier messages") { Task { await loadEarlier() } }
                            .disabled(loadingEarlier).padding(8)
                    }
                    let transcript = rows
                    if transcript.isEmpty {
                        if loading {
                            ProgressView("Loading chat…")
                        } else if problem == nil {
                            ContentUnavailableView("Start the conversation", systemImage: "bubble.left.and.bubble.right",
                                                   description: Text("Share a message with everyone in \(club.name)."))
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
                .padding(18).frame(maxWidth: 710).frame(maxWidth: .infinity)
                .tracksEnd($atBottom, stay: showNewest) { hasNewMessages = false }
            }
            .scrollDismissesKeyboard(.interactively)
            .background(theme.canvas)
            .startsAtNewestMessage()
            .scrolls(reader, to: $scrollTarget)
            .offersNewMessages($hasNewMessages, show: showNewest)
            .refreshable { await refresh() }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            MessageComposer(draft: $draft, recipientLabel: "Message everyone in \(club.name)", isCommunity: true,
                            problem: problem ?? refusal, retry: retry, send: send)
        }
        .navigationTitle(club.name)
        .modifier(ThreadClubSubtitle(memberName: club.name, clubName: "Community chat"))
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { if draft.isEmpty { draft = mailbox.draft(for: MessageMailbox.communityDraft) } }
        .onChange(of: draft) { _, text in mailbox.saveDraft(text, for: MessageMailbox.communityDraft) }
        .toolbar(width == .compact ? .hidden : .automatic, for: .tabBar)
        .task(id: scene == .active) {
            guard scene == .active else { return }
            await MessageLiveUpdates(store: store, club: club.id, communityChat: true).listen {
                await refresh()
                return problem == nil && queue.allSatisfy { refusals[$0.id] != nil }
            }
        }
    }

    private func bubble(_ message: CommunityMessage) -> some View {
        let mine = message.sender == store.me.id
        let waiting = queue.contains { $0.id == message.id }
        let refused = waiting && refusals[message.id] != nil
        let status = refused ? "Not sent" : waiting ? "Queued" : ""
        return PostActions(post: ClubPost(message, mine: mine), onDelete: { removed(message.id, mine: mine) }) { actions in
            let menu = Group {
                if !message.isRemoved {
                    Button("Copy", systemImage: "doc.on.doc") { UIPasteboard.general.string = message.body }
                    if !waiting {
                        actions
                        if !mine { Button("Block \(message.senderName)", systemImage: "hand.raised") { blocking = message.id } }
                    }
                    else if refused || (!updating && problem != nil && !store.sendingMessages.contains(message.id)) {
                        Button("Remove from outbox", role: .destructive) {
                            do {
                                try mailbox.discard(message.id)
                                queue = try mailbox.pendingChat()
                            } catch { problem = error.localizedDescription }
                        }
                    }
                }
            }
            MessageBubble(text: message.text(mine: mine), sentAt: message.sentAt, mine: mine, senderName: message.senderName,
                          status: status, isRemoved: message.isRemoved, actions: menu)
                .accessibilityElement(children: .combine)
                .accessibilityActions { menu }
                .accessibilityLabel("\(message.attributedText(mine: mine, separator: ", ")), \(message.sentAt.formatted())\(waiting ? ", " + status : "")")
                .asksToBlock(NamedPerson(id: message.sender, name: message.senderName), in: club.id,
                             isPresented: Binding(get: { blocking == message.id }, set: { if !$0 { blocking = nil } })) { problem = $0 }
        }
    }

    private func removed(_ id: String, mine: Bool) {
        if let index = messages.firstIndex(where: { $0.id == id }) { messages[index].remove(byBoard: !mine) }
        // The keyboard returns after the menu closes and would cover the newest message.
        if rows.last?.id == id { scrollTarget = .init(id: id) }
        Task { await refresh() }
    }

    // The outbox keeps the message and its ID until the server confirms it, so a retry can't post twice.
    private func send() {
        guard !draft.communityTrimmed.isEmpty else { return }
        do {
            try mailbox.enqueueChat(draft)
            draft = ""
            queue = try mailbox.pendingChat()
            atBottom = true
            scrollTarget = queue.last.map { .init(id: $0.id) }
            Task { await refresh() }
        } catch { problem = error.localizedDescription }
    }

    private func showNewest() { scrollTarget = rows.last.map { .init(id: $0.id) } }

    /// Why a message of yours wasn't sent, shown when nothing else is wrong.
    private var refusal: String? { queue.lazy.compactMap { refusals[$0.id] }.first }

    private func retry() {
        // Only the messages this error is about. Another problem doesn't change what the server refused.
        if problem == nil, let refusal {
            do { try mailbox.retryRefused(queue.filter { refusals[$0.id] == refusal }.map(\.id)) }
            catch { problem = error.localizedDescription }
        }
        Task { await refresh() }
    }

    private func refresh() async {
        if updating { needsRefresh = true; return }
        updating = true
        defer { loading = false; finishUpdating() }
        let mailbox = mailbox
        do {
            let shown = Set(rows.map(\.id))
            queue = try mailbox.pendingChat()
            var deliveryProblem: String?
            do { try await mailbox.deliverPendingChat() }
            catch is CancellationError { return }
            catch { deliveryProblem = error.localizedDescription }
            // Say so before the history arrives, which can take longer or fail.
            refusals = try mailbox.refusals()
            var page = try await mailbox.chatHistory()
            var more = page.count == 40
            // Fetch the earlier pages on screen again too, since any message in them may have been removed.
            while more, let first = page.first, let oldest = messages.first,
                  first.sentAt > oldest.sentAt, messages.contains(where: { $0.id == first.id }) {
                let earlier = try await mailbox.chatHistory(before: first.id)
                page = earlier + page
                more = earlier.count == 40
            }
            try Task.checkCancellation()
            let firstLoad = messages.isEmpty, known = shown.union(rows.map(\.id)), oldest = messages.first?.sentAt ?? .distantPast
            messages = page
            hasEarlier = more
            queue = try mailbox.pendingChat()
            // Your own delayed or unsent messages can come after something new.
            if let last = rows.last, page.contains(where: { !known.contains($0.id) && $0.sentAt > oldest }) {
                // Don't pull someone away from the history they're reading.
                if atBottom || firstLoad { scrollTarget = .init(id: last.id) } else { hasNewMessages = true }
            }
            onLatest(messages.last { !store.isBlocked($0.sender) })
            problem = deliveryProblem
        } catch is CancellationError { return }
        catch { if !Task.isCancelled { problem = error.localizedDescription } }
    }

    private func finishUpdating() {
        updating = false
        if needsRefresh {
            needsRefresh = false
            Task { await refresh() }
        }
    }

    private func loadEarlier() async {
        guard let first = messages.first, !loadingEarlier else { return }
        loadingEarlier = true
        defer { loadingEarlier = false }
        do {
            let page = try await mailbox.chatHistory(before: first.id)
            guard messages.first?.id == first.id else { return }
            messages.insert(contentsOf: page, at: 0)
            hasEarlier = page.count == 40
            scrollTarget = .init(id: first.id, anchor: .top)
        } catch is CancellationError { return }
        catch { problem = error.localizedDescription }
    }
}
