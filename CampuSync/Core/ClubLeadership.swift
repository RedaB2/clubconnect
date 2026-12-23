import Foundation

enum ClubRole: String, Codable {
    case owner, admin, eBoard, member

    var title: String {
        switch self {
        case .owner: "Owner"
        case .admin: "Admin"
        case .eBoard: "E-board"
        case .member: "Member"
        }
    }

    var managesClub: Bool { self == .owner || self == .admin }
}

struct OwnershipOffer: Codable, Equatable {
    let id: UUID
    let fromID: String
    let toID: String
}

struct ClubGovernance: Decodable {
    var ownerID: String?
    var adminIDs: [String]
    var eBoardIDs: [String]? = nil
    var eligibleIDs: [String]
    var pendingTransfer: OwnershipOffer?
    var canManage: Bool
    var canClose: Bool
}

enum LeadershipAction {
    case appoint(String), remove(String), setBoard(String, enabled: Bool), offer(String), cancel, respond(UUID, accept: Bool)

    var operation: String {
        switch self {
        case .appoint, .remove: "set_club_admin"
        case .setBoard: "set_club_eboard"
        case .offer: "invite_club_owner"
        case .cancel: "cancel_owner_transfer"
        case .respond: "respond_owner_transfer"
        }
    }

    func parameters(clubID: String) throws -> Data {
        var fields: [String: Any] = ["c": clubID]
        switch self {
        case .appoint(let member), .remove(let member):
            fields["member_id"] = member
            if case .appoint = self { fields["enabled"] = true } else { fields["enabled"] = false }
        case .setBoard(let member, let enabled):
            fields["member_id"] = member
            fields["enabled"] = enabled
        case .offer(let member): fields["successor"] = member
        case .cancel: break
        case .respond(let id, let accept):
            fields["transfer_id"] = id.uuidString
            fields["accept"] = accept
        }
        return try JSONSerialization.data(withJSONObject: fields)
    }
}

struct SampleLeadership: Codable {
    var ownerID: String?
    var adminIDs: [String]
    var pendingTransfer: OwnershipOffer?
    var eBoardIDs: [String]? = nil

    func governance(in state: CommunityState) -> ClubGovernance {
        let eligible = state.members.filter { $0.effectiveKind() == .student && $0.hasCompleteAcademicProfile() }.map(\.id)
        let mine = ownerID == state.myID
        return ClubGovernance(ownerID: ownerID, adminIDs: adminIDs.filter { eligible.contains($0) },
                              eBoardIDs: (eBoardIDs ?? []).filter { eligible.contains($0) && $0 != ownerID && !adminIDs.contains($0) },
                              eligibleIDs: eligible, pendingTransfer: pendingTransfer,
                              canManage: mine, canClose: mine && state.members.count == 1)
    }

    mutating func apply(_ action: LeadershipAction, in state: CommunityState) throws {
        let current = governance(in: state)
        adminIDs = current.adminIDs
        eBoardIDs = current.eBoardIDs
        if case .respond(let id, let accept) = action {
            guard let offer = pendingTransfer, offer.id == id, offer.toID == state.myID, offer.fromID == ownerID else {
                throw ClubFailure("This offer is no longer available.")
            }
            if accept {
                guard current.eligibleIDs.contains(state.myID) else { throw ClubFailure("Ownership requires a current student.") }
                ownerID = state.myID
                adminIDs.removeAll { $0 == state.myID }
                eBoardIDs?.removeAll { $0 == state.myID }
            }
            pendingTransfer = nil
            return
        }
        guard current.canManage else { throw ClubFailure("Only the club owner can manage leadership.") }
        switch action {
        case .appoint(let id):
            guard current.eligibleIDs.contains(state.myID), current.eligibleIDs.contains(id), id != ownerID else {
                throw ClubFailure("Choose another current student as admin.")
            }
            if adminIDs.contains(id) { return }
            guard adminIDs.count < 2 else { throw ClubFailure("A club can have up to two additional admins.") }
            adminIDs.append(id)
            eBoardIDs?.removeAll { $0 == id }
        case .remove(let id):
            guard current.eligibleIDs.contains(state.myID) else { throw ClubFailure("Choose your successor to manage this club.") }
            adminIDs.removeAll { $0 == id }
        case .setBoard(let id, let enabled):
            guard current.eligibleIDs.contains(state.myID) else { throw ClubFailure("Choose a student successor to manage appointments.") }
            if enabled {
                guard current.eligibleIDs.contains(id), id != ownerID, !adminIDs.contains(id) else {
                    throw ClubFailure("Choose a current student member who is not already an owner or admin.")
                }
                if eBoardIDs?.contains(id) != true { eBoardIDs = (eBoardIDs ?? []) + [id] }
            } else { eBoardIDs?.removeAll { $0 == id } }
        case .offer(let id):
            guard current.eligibleIDs.contains(id), id != ownerID else { throw ClubFailure("Choose another current student as owner.") }
            if let pendingTransfer {
                if pendingTransfer.toID == id { return }
                throw ClubFailure("Cancel the current offer before inviting someone else.")
            }
            pendingTransfer = OwnershipOffer(id: UUID(), fromID: state.myID, toID: id)
        case .cancel: pendingTransfer = nil
        case .respond: break
        }
    }
}

extension SampleClubs {
    // Academic profiles are shared across clubs. Graduation ends all admin appointments.
    // Ownership stays with the outgoing owner until an eligible member accepts.
    mutating func updateMembership(_ sample: CommunityState, previousProfile: Member) -> CommunityState {
        var revised = sample
        revised.sampleLeadership = savedLeadership(for: sample)
        memberships[sample.club.id] = revised
        activeID = sample.club.id
        if let profile = sample.members.first(where: { $0.id == sample.myID }) {
            let endingAdminTerm = previousProfile.effectiveKind() == .alumni || profile.effectiveKind() == .alumni
            for id in Array(memberships.keys) {
                guard var membership = memberships[id],
                      let index = membership.members.firstIndex(where: { $0.id == profile.id }) else { continue }
                if endingAdminTerm {
                    var roles = savedLeadership(for: membership)
                    roles.adminIDs.removeAll { $0 == profile.id }
                    roles.eBoardIDs?.removeAll { $0 == profile.id }
                    membership.sampleLeadership = roles
                }
                membership.members[index] = profile
                memberships[id] = membership
                if id == sample.club.id { revised = membership }
            }
        }
        return revised
    }

    // Older sample libraries only stored an organizer flag and prior handoffs.
    func savedLeadership(for state: CommunityState) -> SampleLeadership {
        if let saved = state.sampleLeadership { return saved }
        let prior = (otherOrganizers[state.club.id] ?? []).sorted()
        let other = prior.first ?? state.members.first { $0.id != state.myID && $0.effectiveKind() == .student }?.id
        return SampleLeadership(ownerID: state.isAdmin ? state.myID : other,
                                adminIDs: state.isAdmin ? Array(prior.prefix(2)) : Array(prior.dropFirst().prefix(2)))
    }

    func titledMember(_ member: Member, in state: CommunityState) -> Member {
        var result = member
        let visible = member.id == state.myID ? Array(memberships.values) : [state]
        result.eBoardClubs = visible.filter { leadership(for: $0).eBoardIDs?.contains(member.id) == true }
            .map(\.club.name).sorted()
        return result
    }

    func leadership(for state: CommunityState) -> ClubGovernance {
        savedLeadership(for: state).governance(in: state)
    }
}

extension Member {
    var graduationCutoff: Date? {
        guard let graduationYear, let graduationTerm else { return nil }
        let fall = graduationTerm == .fall
        return GraduationTerm.campusCalendar.date(from: DateComponents(year: graduationYear + (fall ? 1 : 0),
                                                                       month: fall ? 1 : 6, day: 1))
    }
}
