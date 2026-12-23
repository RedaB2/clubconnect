import Foundation

struct CommunityPoll: Codable, Identifiable {
    struct Choice: Codable {
        let title: String
        var votes: Int
    }

    let id: UUID
    let clubID: String
    let question: String
    let postedAt: Double
    let endsAt: Double
    var choices: [Choice]
    var selection: Int?
    var mine: Bool? = nil

    var totalVotes: Int { choices.reduce(0) { $0 + $1.votes } }
    var closeDate: Date { Date(timeIntervalSince1970: endsAt) }

    static func sample(now: Date = .now) -> Self {
        Self(id: UUID(uuidString: "23ab0000-0000-4000-8000-000000000001")!,
             clubID: CommunityState.pilot.id,
             question: "What should we do for our next social?",
             postedAt: now.timeIntervalSince1970 - 600,
             endsAt: now.addingTimeInterval(3 * 86_400).timeIntervalSince1970,
             choices: [Choice(title: "Coffee at the Majlis", votes: 2),
                       Choice(title: "Movie night", votes: 1),
                       Choice(title: "Game night", votes: 1)])
    }
}

extension ClubStore {
    func polls(_ clubID: String) async throws -> [CommunityPoll] {
        guard phase == .community, club.id == clubID else { throw CancellationError() }
        if isPreview {
            return try await serialized {
                guard self.isPreview, self.club.id == clubID else { throw CancellationError() }
                if let polls = self.state.samplePolls { return polls }
                guard clubID == CommunityState.pilot.id else { return [] }
                // Keep the closing time fixed through refreshes and app restarts.
                var sample = self.state
                let seed = CommunityPoll.sample()
                sample.samplePolls = [seed]
                try self.persist(sample)
                return [seed]
            }
        }
        let data = try await rpc("club_polls", body: JSONEncoder().encode(["c": clubID]))
        return try JSONDecoder().decode([CommunityPoll].self, from: data)
    }

    func vote(in poll: CommunityPoll, selection: Int) async throws -> CommunityPoll {
        struct Vote: Encodable { let c: String; let pid: UUID; let selection: Int }
        return try await serialized {
            guard self.phase == .community, self.club.id == poll.clubID else { throw CancellationError() }
            if self.isPreview {
                var sample = self.state
                guard var polls = sample.samplePolls, let index = polls.firstIndex(where: { $0.id == poll.id }),
                      polls[index].closeDate > .now, polls[index].choices.indices.contains(selection) else {
                    throw ClubFailure("This poll has closed or is unavailable. Refresh the feed.")
                }
                if let previous = polls[index].selection { polls[index].choices[previous].votes -= 1 }
                polls[index].selection = selection
                polls[index].choices[selection].votes += 1
                sample.samplePolls = polls
                try self.persist(sample)
                return polls[index]
            }
            let vote = Vote(c: poll.clubID, pid: poll.id, selection: selection)
            let data = try await self.rpc("vote_poll", body: JSONEncoder().encode(vote))
            return try JSONDecoder().decode(CommunityPoll.self, from: data)
        }
    }

    func publishPoll(_ clubID: String, id: UUID, prompt: String, options: [String], days: Int) async throws -> CommunityPoll {
        struct Post: Encodable { let c: String; let pid: UUID; let prompt: String; let options: [String]; let days: Int }
        return try await serialized {
            guard self.club.id == clubID, self.canPublishAnnouncements(in: clubID) else {
                throw ClubFailure("Current club leadership or e-board membership required.")
            }
            if self.isPreview {
                var sample = self.state
                var polls = sample.samplePolls ?? (clubID == CommunityState.pilot.id ? [.sample()] : [])
                if let existing = polls.first(where: { $0.id == id }) { return existing }
                let now = Date.now.timeIntervalSince1970
                let poll = CommunityPoll(id: id, clubID: clubID, question: prompt, postedAt: now,
                                         endsAt: now + Double(days * 86_400),
                                         choices: options.map { .init(title: $0, votes: 0) }, mine: true)
                polls.insert(poll, at: 0)
                sample.samplePolls = Array(polls.prefix(50))
                try self.persist(sample)
                return poll
            }
            let post = Post(c: clubID, pid: id, prompt: prompt, options: options, days: days)
            let data = try await self.rpc("publish_poll", body: JSONEncoder().encode(post))
            return try JSONDecoder().decode(CommunityPoll.self, from: data)
        }
    }
}
