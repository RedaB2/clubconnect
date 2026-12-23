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
    @State private var draft = ""
    @State private var sending = false
    @State private var failedPost: (id: String, problem: String)?
    @State private var readProblem: String?
    @State private var readID = UUID()
    @State private var scrollTarget: String?

    private var mailbox: MessageMailbox { MessageMailbox(store, clubID: club.id) }

    var body: some View {
        ScrollViewReader { reader in
            ScrollView {
                LazyVStack(spacing: 12) {
                    if hasEarlier {
                        Button("Load earlier messages") { Task { await loadEarlier() } }
                            .disabled(loadingEarlier).padding(8)
                    }
                    if messages.isEmpty {
                        if loading {
                            ProgressView("Loading chat…")
                        } else if readProblem == nil {
                            ContentUnavailableView("Start the conversation", systemImage: "bubble.left.and.bubble.right",
                                                   description: Text("Share a message with everyone in \(club.name)."))
                        }
                    }
                    let transcript = messages
                    ForEach(Array(transcript.enumerated()), id: \.element.id) { index, message in
                        if index == 0 || !Calendar.current.isDate(message.sentAt, inSameDayAs: transcript[index - 1].sentAt) {
                            MessageDayDivider(date: message.sentAt)
                        }
                        let mine = message.sender == store.me.id
                        MessageBubble(text: message.body, sentAt: message.sentAt, mine: mine, senderName: message.senderName)
                            .accessibilityElement(children: .combine)
                            .accessibilityLabel("\(mine ? "You" : message.senderName), \(message.body), \(message.sentAt.formatted())")
                            .id(message.id)
                    }
                }
                .padding(18).frame(maxWidth: 710).frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(theme.canvas)
            .onChange(of: scrollTarget) { _, id in
                if let id { reader.scrollTo(id, anchor: .bottom) }
            }
            .refreshable { await refresh() }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            MessageComposer(draft: $draft, recipientLabel: "Message everyone in \(club.name)", isCommunity: true,
                            sending: sending, problem: failedPost?.problem ?? readProblem, retry: {
                Task { if failedPost != nil { await send() } else { await refresh() } }
            }, send: { Task { await send() } })
            .onChange(of: draft) { failedPost = nil }
        }
        .navigationTitle(club.name)
        .modifier(ThreadClubSubtitle(memberName: club.name, clubName: "Community chat"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(width == .compact ? .hidden : .automatic, for: .tabBar)
        .task(id: scene == .active) {
            guard scene == .active else { return }
            await MessageLiveUpdates(store: store, club: club.id, communityChat: true).listen {
                await refresh()
                return readProblem == nil
            }
        }
    }

    private func send() async {
        guard !sending, !draft.communityTrimmed.isEmpty else { return }
        let id = failedPost?.id ?? UUID().uuidString.lowercased()
        sending = true
        do {
            let posted = try await mailbox.postToChat(draft, id: id)
            sending = false
            failedPost = nil
            draft = ""
            if !messages.contains(where: { $0.id == posted.id }) {
                messages.append(posted)
                scrollTarget = posted.id
                onLatest(posted)
            }
            // Reconcile concurrent sends and supersede an older in-flight history response.
            await refresh()
        } catch is CancellationError { sending = false }
        catch {
            sending = false
            if messages.contains(where: { $0.id == id }) {
                draft = ""
            } else {
                failedPost = (id, error.localizedDescription)
            }
        }
    }

    private func refresh() async {
        let request = UUID()
        readID = request
        do {
            let page = try await mailbox.chatHistory()
            guard readID == request else { return }
            let previousLast = messages.last?.id
            if page.count == 40, let first = page.first,
               let boundary = messages.firstIndex(where: { $0.id == first.id }) {
                messages = Array(messages[..<boundary]) + page
            } else {
                messages = page
                hasEarlier = page.count == 40
            }
            if let post = failedPost, messages.contains(where: { $0.id == post.id }) {
                draft = ""
                failedPost = nil
            }
            if previousLast != messages.last?.id { scrollTarget = messages.last?.id }
            onLatest(messages.last)
            readProblem = nil
        } catch is CancellationError { return }
        catch {
            guard !Task.isCancelled, readID == request else { return }
            readProblem = error.localizedDescription
        }
        loading = false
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
            readProblem = nil
        } catch is CancellationError { return }
        catch { readProblem = error.localizedDescription }
    }
}
