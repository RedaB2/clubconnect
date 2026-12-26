import Foundation

// Blocking belongs to two people and counts in every club. Leaving, removing and attendance concern one club.
extension ClubStore {
    func isBlocked(_ id: String) -> Bool { state.blockedIDs?.contains(id) == true }

    /// The club is one that both people belong to.
    func block(_ person: NamedPerson, in clubID: String) async throws {
        try await serialized {
            guard person.id != self.me.id else { throw ClubFailure("Choose another member.") }
            if self.isPreview {
                try self.changeSample { library in
                    guard library.blocked?.contains(where: { $0.id == person.id }) != true else { return }
                    library.blocked = [person] + (library.blocked ?? [])
                }
            } else {
                _ = try await self.rpc("block_member", body: self.encode(["c": clubID, "person": person.id]))
                self.updateOpenClub { $0.blockedIDs = [person.id] + ($0.blockedIDs ?? []).filter { $0 != person.id } }
            }
        }
    }

    func unblock(_ id: String) async throws {
        try await serialized {
            if self.isPreview {
                try self.changeSample { $0.blocked?.removeAll { $0.id == id } }
            } else {
                _ = try await self.rpc("unblock_member", body: self.encode(["person": id]))
                self.updateOpenClub { $0.blockedIDs?.removeAll { $0 == id } }
            }
        }
    }

    func blockedPeople() async throws -> [NamedPerson] {
        if isPreview { return sampleBlocked }
        return try JSONDecoder().decode([NamedPerson].self, from: await rpc("blocked_members", body: Data("{}".utf8)))
    }

    /// Another club opens afterwards, or the first screen after sign-in when there is none.
    func leaveClub(_ id: String) async throws {
        try await serialized {
            guard self.phase == .community, self.club.id == id else { throw CancellationError() }
            guard !self.isClubOwner else { throw ClubFailure("Hand the club to someone else before you leave.") }
            let mailbox = MessageMailbox(self, clubID: id)
            if self.isPreview {
                try self.changeSample { $0.forget(id) }
                mailbox.clear()
            } else {
                _ = try await self.rpc("leave_club", body: self.encode(["c": id]))
                mailbox.clear()
                await self.loadMembership()
            }
        }
    }

    /// Only the owner can remove an admin, and nobody can remove the owner.
    func canRemove(_ member: Member) -> Bool {
        isAdmin && member.id != me.id && member.id != state.ownerID && members.contains { $0.id == member.id }
            && (isClubOwner || state.adminIDs?.contains(member.id) != true)
    }

    func remove(_ member: Member) async throws {
        let target = club.id
        try await serialized {
            guard self.club.id == target, self.canRemove(member) else { throw ClubFailure("You can’t remove this member.") }
            if self.isPreview {
                try MessageMailbox(self, clubID: target).removeFromSample(member.id)
                try self.changeSample { try $0.remove(member, from: target) }
            } else {
                _ = try await self.rpc("remove_member", body: self.encode(["c": target, "person": member.id]))
                self.updateOpenClub { $0.members.removeAll { $0.id == member.id } }
                // The removal is done. Fresh totals can wait for the next refresh if this fails.
                try? await self.loadClub(target)
            }
        }
    }

    func removedPeople() async throws -> [NamedPerson] {
        guard isAdmin else { throw ClubFailure("Organizer access required.") }
        if isPreview { return state.sampleRemoved ?? [] }
        return try JSONDecoder().decode([NamedPerson].self, from: await rpc("removed_members", body: encode(["c": club.id])))
    }

    func readmit(_ id: String) async throws {
        let target = club.id
        try await serialized {
            guard self.club.id == target, self.isAdmin else { throw ClubFailure("Organizer access required.") }
            if self.isPreview {
                try self.changeSample { $0.memberships[target]?.sampleRemoved?.removeAll { $0.id == id } }
            } else {
                _ = try await self.rpc("readmit_member", body: self.encode(["c": target, "person": id]))
            }
        }
    }

    func attendance(of eventID: String) -> EventAttendance? {
        guard isAdmin, let totals = state.attendance else { return nil }
        // The server leaves out events nobody has answered.
        return totals.first { $0.eventID == eventID } ?? EventAttendance(eventID: eventID, going: 0, checkedIn: 0)
    }

    func attendees(of eventID: String) async throws -> [EventAttendee] {
        guard isAdmin else { throw ClubFailure("Organizer access required.") }
        if isPreview { return state.sampleAttendees(of: eventID) }
        let target = club.id
        let data = try await rpc("event_attendees", body: encode(["c": target, "eid": eventID]))
        let people = try JSONDecoder().decode([EventAttendee].self, from: data)
        try Task.checkCancellation()
        // The event page shows the same totals as the list.
        if club.id == target {
            let totals = EventAttendance(eventID: eventID, going: people.count, checkedIn: people.filter(\.checkedIn).count)
            updateOpenClub { $0.attendance = ($0.attendance ?? []).filter { $0.eventID != eventID } + [totals] }
        }
        return people
    }
}

extension CommunityState {
    func sampleAttendees(of eventID: String) -> [EventAttendee] {
        let mine = tickets.filter { $0.eventID == eventID }.compactMap { ticket in
            members.first { $0.id == myID }.map { EventAttendee(id: $0.id, name: $0.name, checkedIn: ticket.checkedIn) }
        }
        return (mine + (sampleRSVPs?[eventID] ?? [])).sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
}

extension SampleClubs {
    mutating func forget(_ id: String) {
        memberships.removeValue(forKey: id)
        alumniApplications?.removeValue(forKey: id)
        otherOrganizers.removeValue(forKey: id)
    }

    mutating func remove(_ member: Member, from id: String) throws {
        guard var club = memberships[id] else { throw ClubFailure("Club unavailable.") }
        var roles = savedLeadership(for: club)
        roles.adminIDs.removeAll { $0 == member.id }
        roles.eBoardIDs?.removeAll { $0 == member.id }
        if let offer = roles.pendingTransfer, [offer.fromID, offer.toID].contains(member.id) { roles.pendingTransfer = nil }
        club.sampleLeadership = roles
        club.members.removeAll { $0.id == member.id }
        club.sampleRSVPs = club.sampleRSVPs?.mapValues { $0.filter { $0.id != member.id } }
        club.sampleRemoved = [NamedPerson(id: member.id, name: member.name)] + (club.sampleRemoved ?? [])
        memberships[id] = club
    }
}
