import SwiftUI

/// Something that others can report. Its author or the board can also delete a chat message, poll or announcement.
struct ClubPost {
    enum Kind: String {
        case message, poll, announcement, direct, profile
        /// What people call it.
        var noun: String { self == .direct ? "message" : rawValue }
    }
    let kind: Kind
    let id: String
    let clubID: String
    let mine: Bool
}

extension ClubPost {
    init(_ message: CommunityMessage, mine: Bool) {
        self.init(kind: .message, id: message.id, clubID: message.clubID, mine: mine)
    }
    init(_ poll: CommunityPoll) {
        self.init(kind: .poll, id: poll.id.uuidString, clubID: poll.clubID, mine: poll.mine == true)
    }
    init(_ announcement: ClubAnnouncement, in club: Club) {
        self.init(kind: .announcement, id: announcement.id.uuidString, clubID: club.id, mine: announcement.mine == true)
    }
}

extension ClubStore {
    /// The board can delete anything it could have posted. Everyone can delete their own chat messages.
    func canDelete(_ post: ClubPost) -> Bool {
        switch post.kind {
        case .direct, .profile: false
        case .message: post.mine || canPublishAnnouncements(in: post.clubID)
        case .poll, .announcement: canPublishAnnouncements(in: post.clubID)
        }
    }

    func report(_ post: ClubPost) async throws {
        guard !isPreview else { return }
        try await send("report_post", post)
    }

    func delete(_ post: ClubPost) async throws {
        try await serialized {
            guard self.canDelete(post) else { throw ClubFailure("You can’t delete this " + post.kind.noun + ".") }
            if self.isPreview { try self.deleteFromSample(post) }
            else { try await self.send("delete_post", post) }
            if post.kind != .message { self.deletedPosts.insert(post.id.lowercased()) }
        }
    }

    func isDeleted(_ id: String) -> Bool { deletedPosts.contains(id.lowercased()) }

    private func send(_ operation: String, _ post: ClubPost) async throws {
        _ = try await rpc(operation, body: JSONEncoder().encode(["c": post.clubID, "kind": post.kind.rawValue, "post_id": post.id]))
    }

    private func deleteFromSample(_ post: ClubPost) throws {
        if post.kind == .message {
            try MessageMailbox(self, clubID: post.clubID).removeFromSampleChat(post.id)
            return
        }
        guard club.id == post.clubID else { throw ClubFailure("Open this club again.") }
        var sample = state
        sample.samplePolls?.removeAll { $0.id.uuidString == post.id }
        sample.sampleAnnouncementBoard?.posts.removeAll { $0.id.uuidString == post.id }
        try persist(sample)
    }
}

/// Supplies the Report and Delete buttons for a post's menu, and presents what follows them.
struct PostActions<Content: View>: View {
    @Environment(ClubStore.self) private var store
    let post: ClubPost
    var onDelete: () -> Void = {}
    @ViewBuilder let content: (PostActionButtons) -> Content
    @State private var confirming = false
    @State private var reported = false
    @State private var problem: String?

    var body: some View {
        let name = post.kind.noun
        content(PostActionButtons(report: post.mine ? nil : report,
                                  delete: store.canDelete(post) ? { confirming = true } : nil))
            .confirmationDialog("Delete this \(name)?", isPresented: $confirming, titleVisibility: .visible) {
                Button("Delete \(name)", role: .destructive, action: delete)
                Button("Cancel", role: .cancel) {}
            } message: {
                Text(post.kind == .message ? "Everyone will see that a message was removed." : "It will be removed for everyone.")
            }
            .alert("Thanks for letting us know", isPresented: $reported) { Button("OK") {} } message: {
                Text(store.isPreview ? "This is the sample community, so no report was sent." : "We’ll take a look at this \(name).")
            }
            .alert("Something went wrong", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
                Button("OK") {}
            } message: { Text(problem ?? "") }
    }

    private func report() {
        perform { try await store.report(post); reported = true }
    }

    private func delete() {
        perform { try await store.delete(post); onDelete() }
    }

    private func perform(_ action: @escaping @MainActor () async throws -> Void) {
        Task {
            do { try await action() }
            catch is CancellationError { return }
            catch { problem = error.localizedDescription }
        }
    }
}

struct PostActionButtons: View {
    let report: (() -> Void)?
    let delete: (() -> Void)?
    var isEmpty: Bool { report == nil && delete == nil }

    var body: some View {
        if let report { Button("Report", systemImage: "exclamationmark.bubble", action: report) }
        if let delete { Button("Delete", systemImage: "trash", role: .destructive, action: delete).tint(.red) }
    }
}
