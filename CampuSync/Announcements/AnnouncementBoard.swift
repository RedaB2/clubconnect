import SwiftUI
import UserNotifications

struct ClubAnnouncement: Codable, Identifiable {
    var id: UUID
    var title: String
    var body: String
    var postedAt: Double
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
                    if board.posts.isEmpty {
                        Text("No announcements yet").foregroundStyle(.secondary)
                    }
                    ForEach(board.posts) { post in
                        VStack(alignment: .leading, spacing: 8) {
                            Text(post.title).font(.headline)
                            Text(post.body).textSelection(.enabled)
                            Text(Date(timeIntervalSince1970: post.postedAt).formatted(date: .abbreviated, time: .shortened))
                                .font(.caption).foregroundStyle(.secondary)
                        }.padding(.vertical, 4)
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
            board = nil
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
    @Environment(\.brandTheme) private var theme
    let club: Club
    let onPost: (AnnouncementBoardData) -> Void
    @State private var postID = UUID()
    @State private var title = ""
    @State private var message = ""
    @State private var saving = false
    @State private var problem: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Title", text: $title)
                    TextField("Message", text: $message, axis: .vertical).lineLimit(3...10)
                } header: { Text("Post to " + club.name) } footer: {
                    Text("All club members can read this announcement. Members who allow alerts can also receive a notification.")
                }.listRowBackground(theme.surface)
                if let problem { Text(problem).foregroundStyle(.red) }
            }.brandListBackground()
            .navigationTitle("New announcement").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() }.disabled(saving) }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Post") {
                        saving = true
                        Task {
                            defer { saving = false }
                            do {
                                let fresh = try await store.publishAnnouncement(club.id, id: postID, title: title, message: message)
                                onPost(fresh)
                                dismiss()
                            } catch { problem = error.localizedDescription }
                        }
                    }
                    .disabled(saving || !(1...100).contains(title.communityTrimmed.count) || !(1...2000).contains(message.communityTrimmed.count))
                }
            }.disabled(saving)
        }.interactiveDismissDisabled(saving)
    }
}

struct AnnouncementDetail: View {
    @Environment(ClubStore.self) private var store
    @Environment(\.brandTheme) private var theme
    let post: ClubAnnouncement

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text(post.title).font(BrandTypography.title).accessibilityAddTraits(.isHeader)
                Label(store.club.name + " board", systemImage: "megaphone.fill")
                    .font(.headline).foregroundStyle(theme.accent)
                Text(Date(timeIntervalSince1970: post.postedAt).formatted(date: .abbreviated, time: .shortened))
                    .font(.subheadline).foregroundStyle(.secondary)
                Text(post.body).textSelection(.enabled).lineSpacing(3)
                Divider()
                NavigationLink {
                    AnnouncementBoard(club: store.club)
                } label: {
                    Label("All announcements and alerts", systemImage: "bell")
                        .frame(minHeight: 44)
                }
            }
            .padding(22).frame(maxWidth: 640, alignment: .leading)
            .background(theme.surface, in: .rect(cornerRadius: 22)).padding()
        }
        .frame(maxWidth: .infinity).background(theme.canvas)
        .navigationTitle("Board update").navigationBarTitleDisplayMode(.inline)
    }
}
