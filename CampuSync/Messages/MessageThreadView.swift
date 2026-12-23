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
    @State private var draft = ""
    @State private var older = false
    @State private var loading = true
    @State private var updating = false
    @State private var needsRefresh = false
    @State private var problem: String?
    @State private var scrollTarget: ConversationScrollTarget?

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
            }
            .scrollDismissesKeyboard(.interactively)
            .background(theme.canvas)
            .startsAtNewestMessage()
            .scrolls(reader, to: $scrollTarget)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            MessageComposer(draft: $draft, recipientLabel: "Message to \(member.name)", problem: problem,
                            retry: { Task { await refresh() } }, send: { Task { await send() } })
        }
        .navigationTitle(member.name)
        .modifier(ThreadClubSubtitle(memberName: member.name, clubName: club.name))
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { if draft.isEmpty { draft = MessageMailbox(store, clubID: club.id).draft(for: member.id) } }
        .onDisappear { MessageMailbox(store, clubID: club.id).saveDraft(draft, for: member.id) }
        .onChange(of: scene) { _, phase in if phase != .active { MessageMailbox(store, clubID: club.id).saveDraft(draft, for: member.id) } }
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
                MemberProfile(member: member)
                    .navigationTitle("Member profile").navigationBarTitleDisplayMode(.inline)
                    .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { showingProfile = false } } }
            }
        }
        .task(id: "\(club.id)/\(store.me.id)/\(member.id)/\(scene == .active)") {
            guard scene == .active else { return }
            await MessageLiveUpdates(store: store, club: club.id).listen {
                await refresh()
                await refreshInbox?()
                return problem == nil && queue.isEmpty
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
        let status = waiting ? "Queued" : (mine && message.id == messages.last?.id ? (message.readAt == nil ? "Sent" : "Read") : "")
        return MessageBubble(text: message.body, sentAt: message.sentAt, mine: mine, status: status)
            .contextMenu {
                if waiting && !updating && problem != nil {
                    Button("Remove from outbox", role: .destructive) {
                        do {
                            let mailbox = MessageMailbox(store, clubID: club.id)
                            try mailbox.removeFromOutbox(message.id)
                            queue = try mailbox.pending(member.id)
                        } catch { problem = error.localizedDescription }
                    }
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("\(mine ? "You" : member.name), \(message.body), \(message.sentAt.formatted()), \(status)")
    }

    private func send() async {
        guard !draft.communityTrimmed.isEmpty else { return }
        do {
            let mailbox = MessageMailbox(store, clubID: club.id)
            try mailbox.enqueue(draft, to: member)
            draft = ""
            queue = try mailbox.pending(member.id)
            scrollTarget = queue.last.map { .init(id: $0.id) }
            await refresh()
            await refreshInbox?()
        } catch { problem = error.localizedDescription }
    }

    private func refresh() async {
        if updating { needsRefresh = true; return }
        updating = true
        defer { loading = false; finishLoading() }
        let mailbox = MessageMailbox(store, clubID: club.id)
        do {
            queue = try mailbox.pending(member.id)
            var deliveryProblem: String?
            do { try await mailbox.deliverPending(to: member.id) }
            catch is CancellationError { return }
            catch { deliveryProblem = error.localizedDescription }
            let page = try await mailbox.history(member.id)
            try Task.checkCancellation()
            let originalLast = messages.last?.id
            let pageIDs = Set(page.map(\.id))
            if messages.count >= 40, messages.contains(where: { pageIDs.contains($0.id) }) {
                messages = messages.filter { !pageIDs.contains($0.id) } + page
            } else {
                messages = page
                older = page.count == 40
            }
            queue = try mailbox.pending(member.id)
            if let last = page.last, originalLast != last.id { scrollTarget = .init(id: last.id) }
            if let last = page.last(where: { $0.recipient == mailbox.me && $0.readAt == nil }) {
                try await mailbox.markRead(member.id, through: last)
            }
            problem = deliveryProblem
        } catch is CancellationError { return }
        catch { if !Task.isCancelled { problem = error.localizedDescription } }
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
