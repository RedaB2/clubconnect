import SwiftUI
import UserNotifications

struct ClubAnnouncement: Codable, Identifiable {
    var id: UUID
    var title: String
    var body: String
    var postedAt: Double
    var mine: Bool?
}

struct AnnouncementBoardData: Codable {
    var pushEnabled = true
    var posts: [ClubAnnouncement] = []
}

/// A club's announcements remain available even when push is muted or iOS permission is denied.
struct AnnouncementBoard: View {
    @Environment(ClubStore.self) private var store
    @Environment(\.brandTheme) private var theme
    @Environment(\.scenePhase) private var scene
    let club: Club
    @State private var board: AnnouncementBoardData?
    @State private var composing = false
    @State private var saving = false
    @State private var problem: String?
    @State private var latestRequest = UUID()

    var body: some View {
        List {
            if let board {
                Section {
                    Toggle("Push alerts for this club", isOn: Binding(get: { board.pushEnabled }, set: setPreference))
                    .disabled(saving)
                    .accessibilityIdentifier("announcement-push-toggle")
                    if !store.isPreview { AnnouncementPermissionRow() }
                } header: { Text("Notifications") } footer: {
                    Text(store.isPreview ? "In the sample community, preferences are saved on this device. No pushes are sent." :
                         "Announcements stay here when push alerts are off.")
                }.listRowBackground(theme.surface)
                Section {
                    let posts = board.posts.filter { !store.isDeleted($0.id.uuidString) }
                    if posts.isEmpty {
                        Text("No announcements yet").foregroundStyle(.secondary)
                    }
                    ForEach(posts) { post in
                        PostActions(post: ClubPost(post, in: club)) { actions in
                            let menu = Group {
                                Button("Copy", systemImage: "doc.on.doc") { UIPasteboard.general.string = post.title + "\n\n" + post.body }
                                actions
                            }
                            VStack(alignment: .leading, spacing: 8) {
                                Text(post.title).font(.headline)
                                Text(post.body)
                                Text(Date(timeIntervalSince1970: post.postedAt).formatted(date: .abbreviated, time: .shortened))
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            .padding(.vertical, 4)
                            .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                            .contextMenu { menu }
                            .accessibilityElement(children: .combine)
                            .accessibilityActions { menu }
                        }
                    }
                } header: { Text(club.name) }.listRowBackground(theme.surface)
            } else if problem == nil {
                ProgressView("Loading announcements…").listRowBackground(theme.surface)
            }
            if let problem {
                Section {
                    Text(problem).foregroundStyle(.secondary)
                    Button("Try again") { Task { await reload() } }
                }.listRowBackground(theme.surface)
            }
        }
        .brandListBackground()
        .navigationTitle("Announcements")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if store.canPublishAnnouncements(in: club.id) {
                ToolbarItem(placement: .primaryAction) {
                    Button { composing = true } label: { Label("Post announcement", systemImage: "square.and.pencil") }
                        .accessibilityIdentifier("compose-announcement")
                }
            }
        }
        .sheet(isPresented: $composing) {
            AnnouncementComposer(club: club) { updated in latestRequest = UUID(); board = updated; problem = nil }
        }
        .refreshable { await reload() }
        .task(id: club.id) { await reload() }
        .onChange(of: scene) { _, phase in if phase == .active { Task { await reload() } } }
    }

    private func reload() async {
        guard !saving else { return }
        let key = UUID()
        latestRequest = key
        do {
            let fresh = try await store.announcementBoard(club.id)
            guard !Task.isCancelled, latestRequest == key else { return }
            board = fresh
            problem = nil
        } catch {
            guard !Task.isCancelled, latestRequest == key else { return }
            problem = error.localizedDescription
        }
    }

    private func setPreference(_ enabled: Bool) {
        guard !saving, let previous = board else { return }
        latestRequest = UUID()
        board?.pushEnabled = enabled
        saving = true
        Task {
            defer { saving = false }
            do {
                board = try await store.setAnnouncementPush(club.id, enabled: enabled)
                problem = nil
            } catch {
                board = previous
                problem = error.localizedDescription
            }
        }
    }
}

struct AnnouncementComposer: View {
    @Environment(ClubStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let club: Club
    let onPost: (AnnouncementBoardData) -> Void
    @State private var postID = UUID()
    @State private var title = ""
    @State private var message = ""
    @State private var saving = false
    @State private var needs = AccountNeeds<Place>()
    @FocusState private var typing: Place?
    private var edited: Bool { !title.communityTrimmed.isEmpty || !message.communityTrimmed.isEmpty }

    private enum Place { case title, message }

    private var missing: [AccountNeed<Place>] {
        var needs: [AccountNeed<Place>] = []
        let title = title.communityTrimmed, message = message.communityTrimmed
        if title.isEmpty { needs.append(.init(.title, "Add a title first.", typing: .title)) }
        if title.unicodeScalars.count > 100 {
            needs.append(.init(.title, "Use a title of up to 100 characters.", typing: .title, isPressing: true))
        }
        if message.isEmpty { needs.append(.init(.message, "Write your message first.", typing: .message)) }
        if message.unicodeScalars.count > 2000 {
            needs.append(.init(.message, "Use a message of up to 2,000 characters.", typing: .message, isPressing: true))
        }
        return needs
    }

    var body: some View {
        let need = needs.shown(missing)
        NavigationStack {
            AccountPage(title: "New announcement",
                        detail: "Everyone in \(club.name) can read it. Members who allow alerts can also get a notification.",
                        reply: needs.failure.map { .problem($0) }, typing: typing, need: need,
                        attempt: needs.attempt, isBusy: saving) {
                VStack(alignment: .leading, spacing: 18) {
                    AccountTextField(label: "Title", text: $title, place: .title, focus: $typing, prompt: "What’s the news?", need: need)
                        .submitLabel(.next).onSubmit { typing = .message }
                    AccountTextField(label: "Message", text: $message, place: .message, focus: $typing,
                                     prompt: "Say what members should know", need: need, lines: 4...10)
                }
                .padding(.top, 24)
            } actions: {
                AccountAction("Post", busyTitle: saving ? "Posting…" : nil, action: post)
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { DiscardingCancelButton(hasChanges: edited).disabled(saving) }
            }
            .onChange(of: title + message) { needs.failure = nil }
        }.keepsUnsavedChanges(edited, saving: saving)
    }

    private func post() {
        guard !saving else { return }
        if let need = needs.ask(missing) { typing = need.typing; return }
        saving = true
        typing = nil
        Task {
            defer { saving = false }
            do {
                let fresh = try await store.publishAnnouncement(club.id, id: postID, title: title, message: message)
                onPost(fresh)
                dismiss()
            } catch { await recover(from: error) }
        }
    }

    // The post may have been saved even though its response was lost. Finish when it matches the draft.
    private func recover(from error: Error) async {
        guard let board = try? await store.announcementBoard(club.id),
              let posted = board.posts.first(where: { $0.id == postID }) else {
            needs.failure = error.localizedDescription
            return
        }
        onPost(board)
        if posted.title == title.communityTrimmed && posted.body == message.communityTrimmed { dismiss() }
        else {
            postID = UUID()
            needs.failure = "Your earlier version was already posted. Post again to share this one as a separate announcement."
        }
    }
}

struct AnnouncementDetail: View {
    @Environment(ClubStore.self) private var store
    @Environment(\.brandTheme) private var theme
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.verticalSizeClass) private var verticalSize
    @ScaledMetric(relativeTo: .subheadline) private var labelHeight: CGFloat = 34
    let post: ClubAnnouncement
    let onDelete: () -> Void

    var body: some View {
        GeometryReader { container in
            let inset = container.safeAreaInsets.top
            let available = container.size.height + inset
            let compact = verticalSize == .compact || typeSize.isAccessibilitySize
            let height = compact ? min(200, available * 0.36) : min(380, available * 0.36)
            ScrollView {
                VStack(spacing: 0) {
                    ClubCover(club: store.club).dissolvingArtwork()
                        .frame(height: height).padding(.top, -inset)
                    message
                        .padding(.top, -(height * 0.12 + labelHeight)).padding(.bottom, 24)
                }
            }
            .scrollClipDisabled()
            .softTopEdge()
        }
        .background(theme.canvas.ignoresSafeArea())
        .navigationTitle("Board update").navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                PostActions(post: ClubPost(post, in: store.club), onDelete: onDelete) { actions in
                    if !actions.isEmpty {
                        Menu { actions } label: { Label("More", systemImage: "ellipsis") }
                            .accessibilityIdentifier("announcement-more")
                    }
                }
            }
        }
    }

    private var message: some View {
        VStack(alignment: .leading, spacing: 24) {
            VStack(alignment: .leading, spacing: 10) {
                Label("From the board", systemImage: "megaphone.fill")
                    .font(.subheadline.weight(.semibold)).foregroundStyle(theme.accent)
                    .padding(.horizontal, 13).padding(.vertical, 6).frame(minHeight: labelHeight)
                    .background(theme.surface, in: .rect(cornerRadius: 22))
                Text(post.title).font(BrandTypography.largeTitle).foregroundStyle(theme.ink)
                    // One step past this, longer words no longer fit on a line and break.
                    .dynamicTypeSize(...DynamicTypeSize.accessibility3)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                HStack(spacing: 8) {
                    if !typeSize.isAccessibilitySize { ClubBadge(club: store.club, side: 24) }
                    Text(store.club.name + " · " + Date(timeIntervalSince1970: post.postedAt).formatted(date: .abbreviated, time: .shortened))
                }
                .font(.subheadline.weight(.semibold)).foregroundStyle(theme.accent)
            }
            Text(post.body).font(.title3).lineSpacing(5).foregroundStyle(theme.ink.opacity(0.9))
                .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
            NavigationLink {
                AnnouncementBoard(club: store.club)
            } label: {
                HStack {
                    Label("All announcements and alerts", systemImage: "bell")
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.forward").font(.caption.weight(.semibold)).accessibilityHidden(true)
                }
                .font(.subheadline.weight(.semibold)).foregroundStyle(theme.accent)
                .padding(.horizontal, 16).padding(.vertical, 10).frame(maxWidth: .infinity, minHeight: 52)
                .background(theme.surface, in: .rect(cornerRadius: 18))
            }.buttonStyle(.plain)
            UpcomingClubEvents(now: .now)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 20).frame(maxWidth: 640).frame(maxWidth: .infinity)
    }
}
