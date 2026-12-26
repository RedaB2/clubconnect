import Foundation

struct ClubListing: Identifiable, Codable, Hashable {
    var club: Club
    var memberCount: Int? = nil
    var joined: Bool
    var isAdmin: Bool
    var canJoin: Bool
    var pendingRequestCount: Int? = nil
    var isOwner: Bool?
    var isEBoard: Bool? = nil
    var incomingOwnership: Bool?
    var outgoingOwnership: Bool?
    var needsSuccession: Bool?
    var id: String { club.id }
    var role: ClubRole { isOwner == true ? .owner : isAdmin ? .admin : isEBoard == true ? .eBoard : .member }
}

struct SampleClubs: Codable {
    var memberships: [String: CommunityState]
    var alumniApplications: [String: [AlumniApplication]]? = nil
    var activeID: String
    var otherOrganizers: [String: Set<String>] = [:]
    var blocked: [NamedPerson]? = nil

    static let film = Club(id: "campus-cinema", name: "Campus Cinema", fullName: "Campus Cinema Society",
                           about: "Student screenings and conversations about film.", accentHex: "#395E72")
    var catalog: [ClubListing] {
        var entries = memberships.values.map { state in
            let queue = alumniApplications?[state.club.id] ?? (state.club.id == CommunityState.pilot.id ? [.sample()] : [])
            let roles = leadership(for: state)
            let owned = roles.ownerID == state.myID
            let student = roles.eligibleIDs.contains(state.myID)
            let operational = student && (owned || roles.adminIDs.contains(state.myID))
            return ClubListing(club: state.club, memberCount: state.members.count, joined: true, isAdmin: operational, canJoin: state.club.admissionsOpen ?? true,
                               pendingRequestCount: operational ? queue.filter { $0.status == .pending }.count : nil,
                               isOwner: owned, isEBoard: roles.eBoardIDs?.contains(state.myID), incomingOwnership: roles.pendingTransfer?.toID == state.myID,
                               outgoingOwnership: roles.pendingTransfer?.fromID == state.myID, needsSuccession: owned && !student)
        }
        if memberships[Self.film.id] == nil {
            entries.append(.init(club: Self.film, memberCount: 1, joined: false, isAdmin: false, canJoin: true))
        }
        return entries.sorted { $0.club.name < $1.club.name }
    }
}
