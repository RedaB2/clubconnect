import CryptoKit
import Foundation

struct DirectMessage: Codable, Identifiable, Hashable {
    let id: String
    let sender: String
    let recipient: String
    let body: String
    let sentAt: Date
    var readAt: Date?
}

struct CommunityMessage: Codable, Identifiable, Equatable {
    let id: String
    let clubID: String
    let sender: String
    let senderName: String
    var body: String
    let sentAt: Date
    /// "sender" or "board". The server has already replaced the text of a removed message.
    var removedBy: String? = nil

    var isRemoved: Bool { removedBy != nil }

    mutating func remove(byBoard: Bool) {
        removedBy = byBoard ? "board" : "sender"
        body = byBoard ? "Removed by the board" : "Message removed"
    }

    func text(mine: Bool) -> String {
        mine && removedBy == "sender" ? "You removed this message" : body
    }

    /// The same text with its author, for the inbox and VoiceOver.
    func attributedText(mine: Bool, separator: String) -> String {
        if mine && removedBy == "sender" { return text(mine: true) }
        return (mine ? "You" : senderName) + separator + body
    }
}

struct InboxConversation: Codable, Identifiable {
    let clubID: String
    let member: Member
    let latest: DirectMessage
    let unread: Int
    var id: String { clubID + "/" + member.id }

    static func precedes(_ lhs: Self, _ rhs: Self) -> Bool {
        if (lhs.unread > 0) != (rhs.unread > 0) { return lhs.unread > 0 }
        return (lhs.latest.sentAt, lhs.latest.id) > (rhs.latest.sentAt, rhs.latest.id)
    }
}

// Persist before sending. The caller reuses the message UUID until Postgres confirms it,
// including when the app exits after the write but before receiving the HTTP response.
@MainActor
struct MessageMailbox {
    let store: ClubStore
    let club: String
    let me: String
    let sample: Bool
    private let location: URL

    private struct Stored: Codable {
        var outgoing: [DirectMessage] = []
        var recipientNames: [String: String]?
        var sampleHistory: [DirectMessage] = []
        var sampleChat: [CommunityMessage]?
        var outgoingChat: [CommunityMessage]?
        // Unsent text by recipient, with communityDraft for the club chat.
        var drafts: [String: String]?
        // Why the server turned down an unsent message, by message ID. These wait for the sender to retry or remove them.
        var refusals: [String: String]?
    }

    init(_ store: ClubStore, clubID: String) {
        self.store = store
        club = clubID
        me = store.me.id
        sample = store.isPreview
        let folder = Self.accountLocation(sample ? store.sampleOwnerID : me, sample: sample)
        location = folder.appending(path: Self.key(club) + ".json")
    }

    private func checkScope() throws {
        try Task.checkCancellation()
        guard store.catalog.contains(where: { $0.id == club && $0.joined }), me == store.me.id, sample == store.isPreview, store.phase == .community else {
            throw CancellationError()
        }
    }

    private func load() throws -> Stored {
        do {
            return try JSONDecoder().decode(Stored.self, from: Data(contentsOf: location))
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            var empty = Stored()
            if sample, club == CommunityState.pilot.id, let peer = store.sampleMessageMembers(in: club).first(where: { $0.id == "demo-yasmin" && $0.id != me }) {
                empty.sampleHistory = [DirectMessage(id: "e624c0f0-c8e3-4ab3-80ee-c27dace7f066", sender: peer.id, recipient: me,
                    body: "Welcome! If you’re curious about working in tech after graduation, I’d be happy to chat.",
                    sentAt: Date(timeIntervalSince1970: 1_795_737_600), readAt: nil)]
            } else if sample, club == SampleClubs.film.id, store.sampleMessageMembers(in: club).contains(where: { $0.id == "demo-omar" && $0.id != me }) {
                empty.sampleHistory = [DirectMessage(id: "a53ab762-5ea0-472a-ac95-0be4ade9d702", sender: "demo-omar", recipient: me,
                    body: "Welcome to Campus Cinema! Do you have a film in mind for our next screening?",
                    sentAt: Date(timeIntervalSince1970: 1_795_824_000), readAt: nil)]
            }
            return empty
        }
    }

    private func save(_ state: Stored) throws {
        let directory = location.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var folder = directory
        var settings = URLResourceValues()
        settings.isExcludedFromBackup = true
        try folder.setResourceValues(settings)
        try JSONEncoder().encode(state).write(to: location, options: [.atomic, .completeFileProtection])
    }

    private static func key(_ text: String) -> String {
        SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    private static let messageDirectory: URL = {
        let files = FileManager.default
        let current = URL.applicationSupportDirectory.appending(path: "CampuSyncMessages")
        let previous = URL.applicationSupportDirectory.appending(path: "ClubConnectMessages")
        guard files.fileExists(atPath: previous.path), !files.fileExists(atPath: current.path) else { return current }
        // Move the whole outbox atomically so pending messages retain their UUIDs across the update.
        do {
            try files.moveItem(at: previous, to: current)
            return current
        } catch {
            return previous
        }
    }()

    private static func accountLocation(_ id: String, sample: Bool) -> URL {
        messageDirectory.appending(path: key((sample ? "sample/" : "live/") + id))
    }

    #if DEBUG
    static func resetSampleForTesting(_ id: String) {
        try? FileManager.default.removeItem(at: accountLocation(id, sample: true))
    }
    #endif

    static func clearAccount(_ id: String) {
        try? FileManager.default.removeItem(at: accountLocation(id, sample: false))
        try? FileManager.default.removeItem(at: accountLocation(id, sample: true))
    }

    /// Drops drafts, unsent messages and sample history after leaving a club. Coming back starts fresh.
    func clear() { try? FileManager.default.removeItem(at: location) }

    /// Someone who is removed from a sample club takes their messages along, as in a live one.
    func removeFromSample(_ person: String) throws {
        let chat = try sampleChat()
        var state = try load()
        state.sampleChat = chat.filter { $0.sender != person }
        state.sampleHistory.removeAll { $0.sender == person || $0.recipient == person }
        try save(state)
    }

    private func call<T: Decodable>(_ name: String, _ fields: [String: String], as: T.Type) async throws -> T {
        try checkScope()
        var body = fields
        body["c"] = club
        let data = try await store.rpc(name, body: JSONEncoder().encode(body))
        try checkScope()
        return try Self.decode(T.self, from: data)
    }

    static func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { d in
            let raw = try d.singleValueContainer().decode(String.self)
            for fractional in [true, false] {
                if let date = try? Date.ISO8601FormatStyle(includingFractionalSeconds: fractional).parse(raw) { return date }
            }
            throw ClubFailure("A message timestamp could not be read.")
        }
        return try decoder.decode(type, from: data)
    }

    func pending(_ peer: String? = nil) throws -> [DirectMessage] {
        try checkScope()
        return try load().outgoing.filter { peer == nil || $0.recipient == peer }
    }

    func pendingWithNames() throws -> [(DirectMessage, String?)] {
        try checkScope()
        let state = try load()
        return state.outgoing.map { ($0, state.recipientNames?[$0.recipient]) }
    }

    static let communityDraft = "community"

    func draft(for recipient: String) -> String {
        guard (try? checkScope()) != nil else { return "" }
        return (try? load())?.drafts?[recipient] ?? ""
    }

    func saveDraft(_ text: String, for recipient: String) {
        guard (try? checkScope()) != nil, var state = try? load() else { return }
        let text = text.communityTrimmed.isEmpty ? nil : text
        guard state.drafts?[recipient] != text else { return }
        state.drafts = state.drafts ?? [:]
        state.drafts?[recipient] = text
        try? save(state)
    }

    func enqueue(_ text: String, to member: Member) throws {
        try checkScope()
        let peer = member.id
        let body = text.communityTrimmed
        guard !body.isEmpty, body.unicodeScalars.count <= 4000 else { throw ClubFailure("Enter a message of up to 4,000 characters.") }
        guard peer != me, !sample || store.sampleMessageMembers(in: club).contains(where: { $0.id == peer }) else { throw ClubFailure("Choose another member of this club.") }
        let message = DirectMessage(id: UUID().uuidString.lowercased(), sender: me, recipient: peer, body: body, sentAt: .now)
        var state = try load()
        state.drafts?[peer] = nil
        if sample { state.sampleHistory.append(message) }
        else {
            state.outgoing.append(message)
            var names = state.recipientNames ?? [:]
            names[peer] = member.name
            state.recipientNames = names
        }
        try save(state)
    }

    func refusals() throws -> [String: String] {
        try checkScope()
        return try load().refusals ?? [:]
    }

    private func markRefused(_ id: String, _ error: Error) throws {
        try checkScope()
        var state = try load()
        state.refusals = (state.refusals ?? [:]).merging([id: error.localizedDescription]) { $1 }
        try save(state)
    }

    /// Lets refused messages be sent again after someone asks for it.
    func retryRefused(_ ids: [String]) throws {
        try checkScope()
        var state = try load()
        guard state.refusals?.isEmpty == false else { return }
        ids.forEach { state.refusals?[$0] = nil }
        try save(state)
    }

    /// The sender gave up on this message. One that is on its way could still arrive.
    func discard(_ id: String) throws {
        guard !store.sendingMessages.contains(id) else { throw ClubFailure("This message is being sent.") }
        try removeFromOutbox(id)
        try removeFromChatOutbox(id)
    }

    private func sending<T: Decodable>(_ id: String, _ name: String, _ fields: [String: String], as type: T.Type) async throws {
        store.sendingMessages.insert(id)
        defer { store.sendingMessages.remove(id) }
        let _: T = try await call(name, fields, as: type)
    }

    private func removeFromOutbox(_ id: String) throws {
        try checkScope()
        var state = try load()
        state.outgoing.removeAll { $0.id == id }
        state.refusals?[id] = nil
        let recipients = Set(state.outgoing.map(\.recipient))
        state.recipientNames = state.recipientNames?.filter { recipients.contains($0.key) }
        try save(state)
    }

    func deliverPending(to peer: String? = nil) async throws {
        var failedPeers = Set<String>()
        var firstError: Error?
        // Look again after each one. Others may have been written, removed or refused in the meantime.
        while let queued = try pending(peer).first(where: { try !failedPeers.contains($0.recipient) && refusals()[$0.id] == nil }) {
            // Another screen is already sending it. That one continues with the rest of the conversation.
            if store.sendingMessages.contains(queued.id) { failedPeers.insert(queued.recipient); continue }
            do {
                try await sending(queued.id, "send_message",
                    ["peer": queued.recipient, "message_id": queued.id, "content": queued.body], as: DirectMessage.self)
                try removeFromOutbox(queued.id)
            } catch is CancellationError {
                throw CancellationError()
            } catch where ClubStore.isRefusal(error) {
                try markRefused(queued.id, error)
            } catch {
                // Preserve delivery order within a thread without blocking unrelated recipients.
                failedPeers.insert(queued.recipient)
                if firstError == nil { firstError = error }
            }
        }
        if let firstError { throw firstError }
    }

    func sampleInbox() throws -> [InboxConversation] {
        try checkScope()
        let messages = try load().sampleHistory
        let members = Dictionary(uniqueKeysWithValues: store.sampleMessageMembers(in: club).map { ($0.id, $0) })
        return Dictionary(grouping: messages) { $0.sender == me ? $0.recipient : $0.sender }.compactMap { peer, entries in
            guard let member = members[peer], let latest = entries.max(by: { ($0.sentAt,$0.id) < ($1.sentAt,$1.id) }) else { return nil }
            return InboxConversation(clubID: club, member: member, latest: latest,
                                     unread: entries.filter { $0.recipient == me && $0.readAt == nil }.count)
        }
    }

    func history(_ peer: String, cursor: String? = nil) async throws -> [DirectMessage] {
        try checkScope()
        if sample {
            let messages = try load().sampleHistory.filter { $0.sender == peer || $0.recipient == peer }.sorted { $0.sentAt < $1.sentAt }
            let end = cursor.flatMap { id in messages.firstIndex { $0.id == id } } ?? messages.endIndex
            return Array(messages[..<end].suffix(40))
        }
        var params = ["peer": peer]
        params["cursor_id"] = cursor
        return try await call("message_history", params, as: [DirectMessage].self)
    }

    func markRead(_ peer: String, through message: DirectMessage) async throws {
        try checkScope()
        if sample {
            var state = try load()
            for i in state.sampleHistory.indices where state.sampleHistory[i].sender == peer && state.sampleHistory[i].readAt == nil && state.sampleHistory[i].sentAt <= message.sentAt {
                state.sampleHistory[i].readAt = .now
            }
            try save(state)
        } else {
            _ = try await store.rpc("read_messages", body: JSONEncoder().encode(["c": club, "peer": peer, "through_id": message.id]))
        }
    }
}

extension MessageMailbox {
    func chatHistory(before cursor: String? = nil) async throws -> [CommunityMessage] {
        try checkScope()
        if sample {
            let messages = try visibleSampleChat()
            let end = cursor.flatMap { id in messages.firstIndex { $0.id == id } } ?? messages.endIndex
            return Array(messages[..<end].suffix(40))
        }
        var fields: [String: String] = [:]
        fields["cursor_id"] = cursor
        return try await call("community_chat_history", fields, as: [CommunityMessage].self)
    }

    func pendingChat() throws -> [CommunityMessage] {
        try checkScope()
        return try load().outgoingChat ?? []
    }

    func enqueueChat(_ text: String) throws {
        try checkScope()
        let body = text.communityTrimmed
        guard !body.isEmpty, body.unicodeScalars.count <= 4000 else {
            throw ClubFailure("Enter a message of up to 4,000 characters.")
        }
        let message = CommunityMessage(id: UUID().uuidString.lowercased(), clubID: club, sender: me,
                                       senderName: store.me.name, body: body, sentAt: .now)
        let history = sample ? try sampleChat() : []
        var state = try load()
        state.drafts?[Self.communityDraft] = nil
        if sample { state.sampleChat = history + [message] }
        else { state.outgoingChat = (state.outgoingChat ?? []) + [message] }
        try save(state)
    }

    private func removeFromChatOutbox(_ id: String) throws {
        try checkScope()
        var state = try load()
        state.outgoingChat?.removeAll { $0.id == id }
        state.refusals?[id] = nil
        try save(state)
    }

    func removeFromSampleChat(_ id: String) throws {
        var history = try sampleChat()
        guard let index = history.firstIndex(where: { $0.id == id }), !history[index].isRemoved else { return }
        history[index].remove(byBoard: history[index].sender != me)
        var state = try load()
        state.sampleChat = history
        try save(state)
    }

    func deliverPendingChat() async throws {
        // Stop at the first failure to preserve the order in which messages were written.
        // A message the server refuses can never be sent, so the ones after it don't wait for it.
        while let queued = try pendingChat().first(where: { try refusals()[$0.id] == nil }) {
            if store.sendingMessages.contains(queued.id) { return }
            do {
                try await sending(queued.id, "send_community_message",
                    ["content": queued.body, "message_id": queued.id], as: CommunityMessage.self)
                try removeFromChatOutbox(queued.id)
            } catch where ClubStore.isRefusal(error) {
                try markRefused(queued.id, error)
            }
        }
    }

    fileprivate func visibleSampleChat() throws -> [CommunityMessage] {
        try sampleChat().filter { !store.isBlocked($0.sender) }
    }

    // Older sample outboxes don't contain this key. Seed only once so times stay put across launches.
    fileprivate func sampleChat() throws -> [CommunityMessage] {
        try checkScope()
        guard sample else { throw CancellationError() }
        var state = try load()
        if let saved = state.sampleChat { return saved }
        var messages: [CommunityMessage] = []
        let now = Date()
        func add(_ sender: String, _ minutesAgo: Double, _ body: String) {
            guard let member = store.sampleMessageMembers(in: club).first(where: { $0.id == sender }) else { return }
            messages.append(CommunityMessage(id: UUID().uuidString, clubID: club, sender: sender, senderName: member.name,
                                             body: body, sentAt: now.addingTimeInterval(-60 * minutesAgo)))
        }
        if club == CommunityState.pilot.id {
            add("demo-lina", 38, "Anyone going to Coffee at the Majlis for the first time?")
            add("demo-omar", 32, "I am! Want to meet outside Student Union and walk over together?")
            add("demo-lina", 9, "Yes! I’ll bring a deck of cards, too.")
        } else if club == SampleClubs.film.id {
            add("demo-omar", 45, "What should we screen outdoors next month?")
        }
        state.sampleChat = messages
        try save(state)
        return messages
    }
}

// The local outbox stays in its original account/club file. Displaying or filtering
// the combined inbox never changes the active club in ClubStore.
@MainActor
struct AccountMessageInbox {
    let store: ClubStore
    let clubFilter: String?

    private var clubIDs: [String] {
        store.catalog.filter { $0.joined && (clubFilter == nil || $0.id == clubFilter) }.map(\.id)
    }

    func chatPreviews() async throws -> [CommunityMessage] {
        if store.isPreview {
            return try clubIDs.compactMap { try MessageMailbox(store, clubID: $0).visibleSampleChat().last }
        }
        let me = store.me.id
        var request: [String: String] = [:]
        request["filter_club"] = clubFilter
        let data = try await store.rpc("community_chat_previews", body: JSONEncoder().encode(request))
        try Task.checkCancellation()
        guard store.phase == .community, !store.isPreview, store.me.id == me else { throw CancellationError() }
        let joined = Set(clubIDs)
        return try MessageMailbox.decode([CommunityMessage].self, from: data).filter { joined.contains($0.clubID) }
    }

    func page(after cursor: InboxConversation? = nil) async throws -> [InboxConversation] {
        try Task.checkCancellation()
        if store.isPreview {
            let rows = try clubIDs.flatMap { try MessageMailbox(store, clubID: $0).sampleInbox() }.filter { !store.isBlocked($0.member.id) }.sorted(by: InboxConversation.precedes)
            let offset = cursor.flatMap { anchor in rows.firstIndex { $0.id == anchor.id } }.map { $0 + 1 } ?? 0
            return Array(rows.dropFirst(offset).prefix(40))
        }
        struct Request: Encodable {
            let filter_club: String?
            let cursor_id: String?
            let cursor_unread: Bool?
        }
        let me = store.me.id
        let request = Request(filter_club: clubFilter, cursor_id: cursor?.latest.id, cursor_unread: cursor.map { $0.unread > 0 })
        let data = try await store.rpc("account_message_inbox", body: JSONEncoder().encode(request))
        try Task.checkCancellation()
        guard store.phase == .community, !store.isPreview, store.me.id == me else { throw CancellationError() }
        return try MessageMailbox.decode([InboxConversation].self, from: data)
    }

    func deliverPending() async throws {
        var firstProblem: Error?
        for clubID in clubIDs {
            let mailbox = MessageMailbox(store, clubID: clubID)
            for deliver in [{ try await mailbox.deliverPending() }, { try await mailbox.deliverPendingChat() }] {
                do { try await deliver() }
                catch is CancellationError { throw CancellationError() }
                catch { if firstProblem == nil { firstProblem = error } }
            }
        }
        if let firstProblem { throw firstProblem }
    }

    func includingPending(_ page: [InboxConversation]) throws -> [InboxConversation] {
        var rows: [String: InboxConversation] = [:]
        for row in page { rows[row.id] = row }
        for clubID in clubIDs {
            let mailbox = MessageMailbox(store, clubID: clubID)
            for (message, savedName) in try mailbox.pendingWithNames() {
                let key = clubID + "/" + message.recipient
                let previous = rows[key]
                guard previous.map({ $0.latest.sentAt < message.sentAt }) ?? true else { continue }
                let activeMember = store.club.id == clubID ? store.members.first { $0.id == message.recipient } : nil
                let member = previous?.member ?? activeMember ?? Member(id: message.recipient, name: savedName ?? "Club member", kind: .student)
                rows[key] = InboxConversation(clubID: clubID, member: member, latest: message, unread: previous?.unread ?? 0)
            }
        }
        // An unsent message, or a page loaded before the block, would bring the conversation back.
        return rows.values.filter { !store.isBlocked($0.member.id) }.sorted(by: InboxConversation.precedes)
    }
}
