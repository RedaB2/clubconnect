import Foundation
import Network
import XCTest

/// A stand-in for the shared service on this Mac, so a test can sign in, go offline and come back.
/// Everyone in it is fictional.
final class LoopbackService: @unchecked Sendable {
    /// Mina Saab, who shares MENASA with whoever signs in.
    static let peer = "c0000000-0000-4000-8000-00000000ffff"
    struct Account { let email: String; let id: String; let name: String; var pass: String? }
    static let otherClub = "b2000000-0000-4000-8000-000000000001"
    static let recipientCount = 215
    static let event = "a1000000-0000-4000-8000-00000000000e"
    static let poll = "23ab0000-0000-4000-8000-00000000000e"
    static let code = "123456"

    var account: Account
    /// Whether the account already belongs to the clubs in the catalog.
    var joined = true
    /// Whether the account owns every club in the catalog.
    var ownsClubs = false
    /// Whether Mina has offered the account the club it isn't in right now.
    var offersOtherClub = false
    /// Whether MENASA has an event with an RSVP from Mina, and an open poll.
    var hasPosts = false
    private var left: Set<String> = []
    private var blocksMina = false
    private var vote: Int?
    private var removedMina = false
    private let queue = DispatchQueue(label: "loopback-service")
    private var listener: NWListener?
    private var requests: [(name: String, body: [String: Any])] = []
    private var queries: [String: String] = [:]
    private var refused: Set<String> = []
    private var failing: Set<String> = []
    private var loseNextReply = false
    private var refusedText: String?
    private var direct: [[String: Any]] = []
    private var chat: [[String: Any]] = []
    private var held: String?
    private var waiting: [(Bool) -> Void] = []
    private(set) var port: UInt16 = 0
    var url: String { "http://127.0.0.1:\(port)" }

    init(account: Account) { self.account = account }

    /// Call before launching the app. On a device the app talks to the live service whatever address it is
    /// given, so a test would email real people. It skips there.
    func start() throws {
        #if !targetEnvironment(simulator)
        throw XCTSkip("The stand-in service only works in the simulator.")
        #else
        let listener = try NWListener(using: .tcp, on: port == 0 ? .any : NWEndpoint.Port(rawValue: port)!)
        let ready = DispatchSemaphore(value: 0)
        listener.stateUpdateHandler = { if case .ready = $0 { ready.signal() } }
        listener.newConnectionHandler = { [weak self] connection in
            guard let self else { return }
            connection.start(queue: queue)
            receive(connection, Data())
        }
        listener.start(queue: queue)
        guard ready.wait(timeout: .now() + 5) == .success, let assigned = listener.port else { throw URLError(.cannotConnectToHost) }
        port = assigned.rawValue
        self.listener = listener
        #endif
    }

    /// The app now finds nothing at this address.
    func stop() {
        listener?.cancel()
        listener = nil
    }

    func refuse(_ name: String) { queue.sync { _ = refused.insert(name) } }
    /// Answers with a server error until `recover()`, as during an outage.
    func fail(_ name: String) { queue.sync { _ = failing.insert(name) } }
    func recover(losingNextReply: Bool = false) { queue.sync { failing = []; loseNextReply = losingNextReply } }
    /// Turns down any message with this text, every time it's sent.
    func refuse(text: String) { queue.sync { refusedText = text } }
    /// Mina writes to the signed-in person.
    func receive(_ body: String) { queue.sync { direct.append(message(UUID().uuidString.lowercased(), from: Self.peer, to: account.id, body)) } }
    func receiveInChat(_ body: String) {
        queue.sync {
            var entry = message(UUID().uuidString.lowercased(), from: Self.peer, to: nil, body)
            entry["clubID"] = "menasa"
            entry["senderName"] = "Mina Saab"
            chat.append(entry)
        }
    }
    /// What the service stored, which can differ from what was sent to it.
    func stored(_ body: String) -> [[String: Any]] { queue.sync { (direct + chat).filter { $0["body"] as? String == body } } }
    /// Another organizer takes the signed-in person out of this club.
    func removeAccount(from club: String) { queue.sync { _ = left.insert(club) } }
    /// Leaves requests with this name unanswered, like a very weak signal, until they are released.
    func hold(_ name: String) { queue.sync { held = name } }
    func release(failing: Bool = false) {
        queue.sync {
            held = nil
            waiting.forEach { $0(failing) }
            waiting = []
        }
    }
    func query(_ name: String) -> String? { queue.sync { queries[name] } }
    func calls(_ name: String) -> [[String: Any]] { queue.sync { requests.filter { $0.name == name }.map(\.body) } }

    private func receive(_ connection: NWConnection, _ received: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { [weak self] data, _, done, error in
            guard let self, error == nil else { return connection.cancel() }
            let bytes = received + (data ?? Data())
            guard let split = bytes.range(of: Data("\r\n\r\n".utf8)) else {
                return done ? connection.cancel() : receive(connection, bytes)
            }
            let head = String(decoding: bytes[..<split.lowerBound], as: UTF8.self).components(separatedBy: "\r\n")
            let length = head.first { $0.lowercased().hasPrefix("content-length:") }
                .flatMap { Int($0.split(separator: ":")[1].trimmingCharacters(in: .whitespaces)) } ?? 0
            let body = bytes[split.upperBound...]
            guard body.count >= length else { return done ? connection.cancel() : receive(connection, bytes) }
            let target = head[0].split(separator: " ")[1].split(separator: "?")
            let path = target[0]
            let name = String(path.split(separator: "/").last ?? "")
            let input = (try? JSONSerialization.jsonObject(with: body)) as? [String: Any] ?? [:]
            requests.append((name, input))
            if target.count > 1 { queries[name] = String(target[1]) }
            let answer = { (failing: Bool) in
                let (status, reply) = failing || self.failing.contains(name) ? (500, ["message": "Unavailable"]) : self.respond(to: name, input)
                if self.loseNextReply, name.hasPrefix("send_") {
                    self.loseNextReply = false
                    return connection.cancel()
                }
                let content = try! JSONSerialization.data(withJSONObject: reply, options: .fragmentsAllowed)
                let headers = "HTTP/1.1 \(status) Reply\r\nContent-Type: application/json\r\nContent-Length: \(content.count)\r\nConnection: close\r\n\r\n"
                connection.send(content: Data(headers.utf8) + content, completion: .contentProcessed { _ in connection.cancel() })
            }
            if name == held { waiting.append(answer) } else { answer(false) }
        }
    }

    private func respond(to name: String, _ input: [String: Any]) -> (Int, Any) {
        if refused.contains(name) { return (403, ["code": "42501", "message": "Not available to this account."]) }
        switch name {
        case "otp": return (200, [:] as [String: Any])
        case "verify" where input["token"] as? String != Self.code:
            return (403, ["error_code": "otp_expired", "msg": "Token has expired or is invalid"])
        case "verify", "token":
            return (200, ["access_token": "fixture", "refresh_token": "fixture", "expires_in": 3600,
                          "user": ["email": account.email, "email_confirmed_at": "2026-01-01T00:00:00Z",
                                   "app_metadata": ["provider": "email"]]])
        case "club_catalog": return (200, catalog)
        case "alumni_workspace":
            // Someone who belongs to no club yet has no profile either.
            guard joined else { return (200, ["profile": NSNull(), "applications": [], "catalog": catalog]) }
            var profile = academic([person(account.id, account.name)])[0]
            profile["kind"] = "alumni"
            profile["graduationYear"] = 2020
            profile["classStanding"] = nil
            return (200, ["profile": profile, "applications": [], "catalog": catalog])
        case "club_governance":
            let id = input["c"] as? String ?? ""
            var roles: [String: Any] = ["ownerID": ownsClubs ? account.id : Self.peer, "adminIDs": [], "eBoardIDs": [],
                                        "eligibleIDs": [account.id, Self.peer], "canManage": ownsClubs, "canClose": false]
            if offersOtherClub, id == Self.otherClub {
                roles["pendingTransfer"] = ["id": "d1000000-0000-4000-8000-000000000001", "fromID": Self.peer, "toID": account.id]
            }
            return (200, roles)
        case "snapshot", "enroll_student":
            let id = input["c"] as? String ?? "menasa"
            if name == "enroll_student" { left.remove(id) }
            let people = [person(account.id, account.name)] + (removedMina ? [] : [person(Self.peer, "Mina Saab")])
            var reply: [String: Any] = ["club": club(id, id == "menasa" ? "MENASA" : "Rooftop Astronomy"), "events": [], "tickets": [],
                                        "members": academic(people), "myID": account.id, "isAdmin": ownsClubs,
                                        "role": ownsClubs ? "owner" : "member", "ownerID": ownsClubs ? account.id : Self.peer,
                                        "adminIDs": [], "blockedIDs": blocksMina ? [Self.peer] : []]
            if hasPosts, id == "menasa" {
                let start = Date.now.addingTimeInterval(-600)
                reply["events"] = [["id": Self.event, "title": "Meteor watch", "summary": "Bring a blanket.", "location": "Observatory Hill",
                                    "startsAt": start.ISO8601Format(), "endsAt": start.addingTimeInterval(7200).ISO8601Format(),
                                    "category": "Social"]]
                if ownsClubs, !removedMina { reply["attendance"] = [["eventID": Self.event, "going": 1, "checkedIn": 1]] }
            }
            return (200, reply)
        case "event_attendees":
            return (200, removedMina ? [] : [["id": Self.peer, "name": "Mina Saab", "checkedIn": true]])
        case "report_post": return (200, NSNull())
        case "block_member", "unblock_member":
            blocksMina = name == "block_member"
            return (200, NSNull())
        case "blocked_members": return (200, blocksMina ? [person(Self.peer, "Mina Saab")] : [])
        case "leave_club":
            left.insert(input["c"] as? String ?? "")
            return (200, NSNull())
        case "remove_member", "readmit_member":
            removedMina = name == "remove_member"
            return (200, NSNull())
        case "removed_members": return (200, removedMina ? [person(Self.peer, "Mina Saab")] : [])
        case "my_member_pass":
            guard let pass = account.pass else { return (500, ["message": "Unavailable"]) }
            return (200, ["code": pass, "name": account.name])
        case "message_recipient_page":
            let search = (input["search"] as? String ?? "").lowercased()
            let everyone = (1...Self.recipientCount).map {
                person(String(format: "c0000000-0000-4000-8000-%012d", $0), String(format: "Stargazer %03d", $0))
            }.filter { search.isEmpty || $0["name"]!.lowercased().contains(search) }
            let start = everyone.firstIndex { $0["id"] == input["after_id"] as? String }.map { $0 + 1 } ?? 0
            return (200, ["total": everyone.count, "members": academic(Array(everyone[start...].prefix(40)))])
        case "announcement_board": return (200, ["pushEnabled": true, "posts": []])
        case "send_message", "send_community_message":
            let id = input["message_id"] as? String ?? "", body = input["content"] as? String ?? ""
            if body == refusedText { return (400, ["code": "22023", "message": "This message can’t be delivered."]) }
            if let known = (direct + chat).first(where: { $0["id"] as? String == id }) { return (200, known) }
            var entry = message(id, from: account.id, to: input["peer"] as? String, body)
            if name == "send_message" { direct.append(entry) } else {
                entry["clubID"] = input["c"]
                entry["senderName"] = account.name
                chat.append(entry)
            }
            return (200, entry)
        case "message_history", "community_chat_history":
            let all = name == "message_history" ? direct : visibleChat
            let end = all.firstIndex { $0["id"] as? String == input["cursor_id"] as? String } ?? all.endIndex
            return (200, Array(all[..<end].suffix(40)))
        case "read_messages":
            guard let last = direct.firstIndex(where: { $0["id"] as? String == input["through_id"] as? String }) else {
                return (400, ["code": "22023", "message": "Conversation position is unavailable."])
            }
            for i in direct.indices[...last] where direct[i]["recipient"] as? String == account.id && direct[i]["readAt"] == nil {
                direct[i]["readAt"] = timestamp()
            }
            return (200, NSNull())
        case "account_message_inbox":
            guard !blocksMina, let latest = direct.last, input["cursor_id"] as? String == nil else { return (200, []) }
            let unread = direct.filter { $0["recipient"] as? String == account.id && $0["readAt"] == nil }.count
            return (200, [["clubID": "menasa", "member": academic([person(Self.peer, "Mina Saab")])[0], "latest": latest, "unread": unread]])
        case "community_chat_previews": return (200, Array(visibleChat.suffix(1)))
        case "club_polls": return (200, hasPosts && input["c"] as? String == "menasa" ? [poll] : [])
        case "vote_poll":
            vote = input["selection"] as? Int
            return (200, poll)
        default: return (404, ["message": "Not part of this fixture."])
        }
    }

    private var poll: [String: Any] {
        let now = Date.now.timeIntervalSince1970
        var poll: [String: Any] = ["id": Self.poll, "clubID": "menasa", "question": "Where should we watch from?", "postedAt": now - 60,
                                   "endsAt": now + 86_400]
        poll["choices"] = ["The hill", "The roof"].enumerated().map { ["title": $1, "votes": $0 == vote ? 1 : 0] }
        poll["selection"] = vote
        return poll
    }
    private var visibleChat: [[String: Any]] { chat.filter { !blocksMina || $0["sender"] as? String != Self.peer } }
    private var catalog: [[String: Any]] {
        [("menasa", "MENASA"), (Self.otherClub, "Rooftop Astronomy")].map {
            ["club": club($0.0, $0.1), "joined": joined && !left.contains($0.0), "isAdmin": ownsClubs, "canJoin": true, "memberCount": 2,
             "isOwner": ownsClubs, "incomingOwnership": offersOtherClub && $0.0 == Self.otherClub]
        }
    }
    private func club(_ id: String, _ name: String) -> [String: String] {
        ["id": id, "name": name, "fullName": name, "about": "", "accentHex": "#974A30"]
    }
    private func person(_ id: String, _ name: String) -> [String: String] { ["id": id, "name": name] }
    private func timestamp() -> String {
        let format = ISO8601DateFormatter()
        format.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return format.string(from: .now)
    }
    private func message(_ id: String, from sender: String, to recipient: String?, _ body: String) -> [String: Any] {
        var entry = ["id": id, "sender": sender, "body": body, "sentAt": timestamp()]
        entry["recipient"] = recipient
        return entry
    }
    private func academic(_ people: [[String: String]]) -> [[String: Any]] {
        let year = Calendar.current.component(.year, from: .now) + 2
        return people.map {
            ["id": $0["id"]!, "name": $0["name"]!, "kind": "student", "major": "", "interests": [], "experience": "", "bio": "",
             "graduationTerm": "spring", "graduationYear": year, "classStanding": "junior"]
        }
    }
}

extension XCUIApplication {
    @MainActor func signIn(to service: LoopbackService) {
        launchEnvironment["CAMPUSYNC_LOCAL_API_URL"] = service.url
        // Start in the same club, whichever one an earlier test left open.
        let settings = ["-campusync.active-club", "menasa", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        launchArguments = ["-CampuSyncFreshDemo"] + settings
        launch()
        let address = textFields["account-email"]
        XCTAssertTrue(address.waitForExistence(timeout: 12))
        address.tap()
        address.typeText(service.account.email)
        buttons["I already have a code"].tap()
        let code = textFields["account-otp"]
        XCTAssertTrue(code.waitForExistence(timeout: 5))
        code.typeText(LoopbackService.code)
        XCTAssertTrue(buttons["home-member-pass"].firstMatch.waitForExistence(timeout: 12), debugDescription)
        launchArguments = settings
    }
}
