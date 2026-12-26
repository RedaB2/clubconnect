import Foundation
import Observation

@MainActor @Observable
final class ClubStore {
    enum Phase { case loading, welcome, enrollment, alumniClubs, community, reconnect }
    private(set) var phase = Phase.loading
    private(set) var isPreview = false
    private(set) var state = CommunityState.sample()
    var notice: String?
    /// Hides deleted polls and announcements at once, even if a refresh that started earlier still returns them.
    var deletedPosts: Set<String> = []
    /// IDs of messages on their way to the server, whichever screen is sending them.
    var sendingMessages: Set<String> = []
    var showAccountDeleted = false
    var suggestedName = ""
    private(set) var alumniProfile: Member?
    private(set) var alumniApplications: [AlumniApplication] = []
    private(set) var catalog: [ClubListing] = []
    var enrollmentClubID = "menasa"
    private(set) var completingProfile = false
    /// Whether the last failed load looked like the connection rather than the service.
    private(set) var isOffline = false
    private(set) var viewingAsMember = false
    private var sampleClubs: SampleClubs?
    private let auth = PilotAuth()
    private var accessGeneration = UUID()
    @ObservationIgnored private var pending: Task<Void, Never>?
    @ObservationIgnored private let defaults = UserDefaults.standard
    private let demoKey = "campusync.sample.v1"
    private var campusAccountID: String?
    var sampleOwnerID: String { (auth.hasSession ? campusAccountID : nil) ?? "demo-organizer" }
    private var libraryKey: String { "campusync.sample.clubs.v2." + sampleOwnerID }
    private let modeKey = "campusync.mode"
    private let activeKey = "campusync.active-club"

    var enrollmentClubName: String { catalog.first { $0.id == enrollmentClubID }?.club.name ?? "MENASA" }
    var isClubOwner: Bool {
        state.role.map { $0 == .owner } ?? (catalog.first(where: { $0.id == club.id })?.isOwner == true)
    }
    var hasOrganizerRole: Bool { state.isAdmin && me.effectiveKind() != .alumni }
    var hasCampusSession: Bool { auth.hasSession }
    var isAlumniAccount: Bool { auth.isAlumniAccount }
    var club: Club { state.club }
    var members: [Member] { state.members }
    var me: Member { members.first { $0.id == state.myID } ?? Member(id: state.myID, name: "Member", kind: .student) }
    var isAdmin: Bool { hasOrganizerRole && !viewingAsMember }
    func canPublishAnnouncements(in id: String) -> Bool {
        guard phase == .community, me.effectiveKind() == .student,
              let entry = catalog.first(where: { $0.id == id && $0.joined }) else { return false }
        if club.id == id { return !viewingAsMember && (isAdmin || entry.isEBoard == true) }
        return entry.isEBoard == true || (entry.isAdmin && !defaults.bool(forKey: roleViewKey(for: id)))
    }
    var events: [ClubEvent] { state.events }
    func upcomingEvents(at now: Date) -> [ClubEvent] {
        events.filter { $0.canceledAt == nil && $0.endsAt > now }.sorted { ($0.startsAt, $0.id) < ($1.startsAt, $1.id) }
    }
    var tickets: [EventTicket] { state.tickets }
    var inviteURL: URL { PilotConfiguration.invitePage.appending(queryItems: [.init(name: "club", value: club.id)]) }
    func eventURL(_ id: String) -> URL {
        let items = [URLQueryItem(name: "event", value: id)] + (isPreview ? [.init(name: "sample", value: "1")] : [])
        return inviteURL.appending(queryItems: items)
    }

    func start() async {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-CampuSyncFreshDemo") {
            if campusAccountID == nil {
                MessageMailbox.resetSampleForTesting(sampleOwnerID)
                defaults.removeObject(forKey: demoKey)
                defaults.removeObject(forKey: libraryKey)
            }
            defaults.removeObject(forKey: "campusync.incoming-link")
            for key in defaults.dictionaryRepresentation().keys where key.hasPrefix("campusync.member-view.demo-organizer.") {
                defaults.removeObject(forKey: key)
            }
            if !auth.hasSession { defaults.removeObject(forKey: modeKey) }
            phase = .welcome
            return
        }
        #endif
        guard auth.hasSession else {
            phase = .welcome
            if defaults.string(forKey: modeKey) == "sample" { openSample() }
            return
        }
        loadedPass = auth.savedPass()
        await loadMembership()
        if phase == .community, defaults.string(forKey: modeKey) == "sample" { openSample() }
    }

    func openSample() {
        guard !isAlumniAccount, auth.hasSession ? phase == .community : phase == .welcome else { return }
        accessGeneration = UUID()
        let saved = defaults.data(forKey: libraryKey).flatMap { try? JSONDecoder().decode(SampleClubs.self, from: $0) }
        let old = (campusAccountID == nil ? defaults.data(forKey: demoKey) : nil).flatMap { try? JSONDecoder().decode(CommunityState.self, from: $0) }
        let pilot = old ?? .sample()
        var library = saved ?? SampleClubs(memberships: [pilot.club.id: pilot], activeID: pilot.club.id)
        #if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        if saved == nil, let index = pilot.members.firstIndex(where: { $0.id == pilot.myID }) {
            let calendar = GraduationTerm.campusCalendar
            let year = calendar.component(.year, from: .now)
            if arguments.contains("-CampuSyncGraduatedOwner") {
                library.memberships[pilot.club.id]?.members[index].graduationYear = year - 1
            } else if arguments.contains("-CampuSyncGraduatingOwner") {
                let term: GraduationTerm = calendar.component(.month, from: .now) < 6 ? .spring : .fall
                library.memberships[pilot.club.id]?.members[index].graduationYear = year
                library.memberships[pilot.club.id]?.members[index].graduationTerm = term
            }
        }
        if saved == nil, arguments.contains("-CampuSyncLargeSample") {
            library.memberships[pilot.club.id]?.members += Member.longSampleRoster
        }
        if saved == nil, arguments.contains("-CampuSyncEBoardMember") {
            library.memberships[pilot.club.id]?.sampleLeadership = SampleLeadership(ownerID: "demo-omar", adminIDs: [], eBoardIDs: [pilot.myID])
        }
        if saved == nil, ProcessInfo.processInfo.arguments.contains("-CampuSyncIncomingOwnerOffer") {
            var incoming = pilot
            incoming.club = SampleClubs.film
            incoming.isAdmin = false
            incoming.sampleLeadership = SampleLeadership(ownerID: "demo-omar", adminIDs: [], pendingTransfer:
                OwnershipOffer(id: UUID(), fromID: "demo-omar", toID: pilot.myID))
            library.memberships[incoming.club.id] = incoming
        }
        #endif
        sampleClubs = library
        defaults.set("sample", forKey: modeKey)
        isPreview = true
        catalog = library.catalog
        activate(library.memberships[library.activeID] ?? pilot)
        phase = .community
    }

    func requestCode(email: String) async throws { try await auth.requestCode(email: email) }

    /// `onVerified` runs before the membership loads, while the sign-in screen is still showing.
    func verifyCode(email: String, code: String, onVerified: () async -> Void) async throws {
        try await auth.verifyCode(email: email, code: code)
        await onVerified()
        await enterVerifiedSession()
    }

    private func enterVerifiedSession() async {
        accessGeneration = UUID()
        isPreview = false
        sampleClubs = nil
        loadedPass = auth.savedPass()
        defaults.removeObject(forKey: modeKey)
        await loadMembership()
    }

    /// Trying again from the reconnect screen keeps it in place, so its button can show the progress.
    func loadMembership(showingProgress: Bool = true) async {
        let generation = accessGeneration
        if showingProgress { phase = .loading }
        do {
            try await reloadCatalog()
            let joined = catalog.filter(\.joined)
            let remembered = defaults.string(forKey: activeKey)
            guard let selected = joined.first(where: { $0.id == remembered }) ?? joined.first else {
                if !catalog.contains(where: { $0.id == enrollmentClubID }) { enrollmentClubID = catalog.first?.id ?? "menasa" }
                completingProfile = false
                phase = isAlumniAccount && alumniProfile != nil ? .alumniClubs : .enrollment
                if phase == .alumniClubs { keepPassOffline() } else { forgetPass() }
                return
            }
            try await loadClub(selected.id)
            completingProfile = !me.hasCompleteAcademicProfile()
            enrollmentClubID = selected.id
            suggestedName = me.name
            phase = completingProfile ? .enrollment : .community
            keepPassOffline()
        } catch {
            guard generation == accessGeneration else { return }
            isOffline = (error as? URLError).map { $0.code != .badServerResponse } ?? false
            phase = auth.hasSession ? .reconnect : .welcome
            // The reconnect screen says what happened, so an alert on top of it would only repeat it.
            notice = auth.hasSession ? nil : error.localizedDescription
        }
    }

    private struct Enrollment: Encodable {
        let c: String
        let display_name: String
        let graduation_term: GraduationTerm
        let graduation_year: Int
        let class_standing: ClassStanding?
    }

    func join(name: String, graduationTerm: GraduationTerm, graduationYear: Int, classStanding: ClassStanding?) async throws {
        let body = Enrollment(c: enrollmentClubID, display_name: name, graduation_term: graduationTerm,
                              graduation_year: graduationYear, class_standing: classStanding)
        try await readLiveState("enroll_student", body: encode(body))
        finishEnrollment()
    }

    func createFirstClub(_ title: String, name: String, graduationTerm: GraduationTerm, graduationYear: Int, classStanding: ClassStanding?) async throws {
        struct Details: Encodable {
            let name: String; let graduationTerm: GraduationTerm; let graduationYear: Int; let classStanding: ClassStanding?
        }
        struct Creation: Encodable { let c: String; let title: String; let first_profile: Details }
        let detail = Details(name: name, graduationTerm: graduationTerm, graduationYear: graduationYear, classStanding: classStanding)
        let body = Creation(c: creationID(for: title), title: title, first_profile: detail)
        try await readLiveState("create_campus_club", body: encode(body))
        finishEnrollment()
    }

    private func finishEnrollment() {
        pendingCreation = nil
        completingProfile = false
        phase = .community
        keepPassOffline()
    }

    func reloadCatalog() async throws {
        if isAlumniAccount {
            let data = try await rpc("alumni_workspace", body: Data("{}".utf8))
            let workspace = try Self.alumniDecoder().decode(AlumniWorkspace.self, from: data)
            alumniProfile = workspace.profile
            alumniApplications = workspace.applications
            catalog = workspace.catalog
            return
        }
        let data = try await rpc("club_catalog", body: Data("{}".utf8))
        catalog = try JSONDecoder().decode([ClubListing].self, from: data)
    }

    func loadClub(_ id: String) async throws {
        try await readLiveState("snapshot", body: encode(["c": id]))
    }

    private func activate(_ fresh: CommunityState) {
        state = fresh
        if isPreview, let library = sampleClubs {
            let leadership = library.savedLeadership(for: fresh)
            let details = leadership.governance(in: fresh)
            state.members = fresh.members.map { library.titledMember($0, in: fresh) }
            state.isEBoard = details.eBoardIDs?.contains(fresh.myID)
            state.sampleLeadership = leadership
            state.role = details.ownerID == fresh.myID ? .owner : details.adminIDs.contains(fresh.myID) ? .admin :
                state.isEBoard == true ? .eBoard : .member
            state.isAdmin = details.eligibleIDs.contains(fresh.myID) && state.role?.managesClub == true
            state.ownerID = details.ownerID
            state.adminIDs = details.adminIDs
            state.blockedIDs = library.blocked?.map(\.id)
            state.attendance = state.isAdmin ? fresh.events.map { event in
                let people = state.sampleAttendees(of: event.id)
                return EventAttendance(eventID: event.id, going: people.count, checkedIn: people.filter(\.checkedIn).count)
            } : nil
        } else if fresh.isEBoard == true {
            // Older clients decode only the original three role strings. The snapshot carries the appointment separately.
            state.role = .eBoard
        }
        let id = fresh.club.id
        if !isPreview { campusAccountID = fresh.myID }
        viewingAsMember = hasOrganizerRole && defaults.bool(forKey: roleViewKey)
        if !isPreview { defaults.set(id, forKey: activeKey) }
        let listing = (isPreview ? sampleClubs?.catalog : catalog)?.first { $0.id == id }
        let owned = state.role.map { $0 == .owner } ?? (listing?.isOwner == true)
        let entry = ClubListing(club: fresh.club, memberCount: fresh.members.count, joined: true, isAdmin: state.isAdmin, canJoin: fresh.club.admissionsOpen ?? listing?.canJoin ?? true,
                                pendingRequestCount: state.isAdmin ? listing?.pendingRequestCount : nil,
                                isOwner: owned, isEBoard: state.isEBoard ?? listing?.isEBoard,
                                incomingOwnership: listing?.incomingOwnership, outgoingOwnership: listing?.outgoingOwnership,
                                needsSuccession: owned && me.effectiveKind() == .alumni)
        if let index = catalog.firstIndex(where: { $0.id == id }) { catalog[index] = entry }
        else { catalog.append(entry) }
    }

    private var roleViewKey: String { roleViewKey(for: club.id) }
    private func roleViewKey(for id: String) -> String {
        "campusync.member-view." + (isPreview ? sampleOwnerID + ".sample" : state.myID) + "." + id
    }
    func setMemberView(_ value: Bool) {
        viewingAsMember = value && hasOrganizerRole
        defaults.set(viewingAsMember, forKey: roleViewKey)
    }

    /// Stops when its caller does, so a screen closed early can't change the club later.
    func selectClub(_ id: String) async throws {
        try await serialized(stopsWithCaller: true) {
            if self.state.club.id == id { return }
            guard self.catalog.contains(where: { $0.id == id && $0.joined }) else { throw ClubFailure("Join this club first.") }
            if self.isPreview {
                guard let next = self.sampleClubs?.memberships[id] else { throw ClubFailure("Club unavailable.") }
                try self.persist(next)
            } else { try await self.loadClub(id) }
        }
    }

    func joinAdditionalClub(_ id: String) async throws {
        try await serialized {
            if self.isPreview {
                guard let entry = self.catalog.first(where: { $0.id == id }) else { throw ClubFailure("Club unavailable.") }
                if let existing = self.sampleClubs?.memberships[id] { try self.persist(existing); return }
                let organizer = CommunityState.sample().members.first { $0.id == "demo-omar" }
                let next = CommunityState(club: entry.club, members: [self.me] + [organizer].compactMap { $0 },
                                          events: [], tickets: [], myID: self.me.id, isAdmin: false)
                try self.persist(next)
            } else { try await self.readLiveState("join_additional", body: self.encode(["c":id])) }
        }
    }

    // Kept on the device so a member can reopen their code at the door without a signal.
    private(set) var loadedPass: MemberPass?
    // Someone returning to the sample community isn't waiting for their own club.
    var offersPassWhileLoading: Bool { loadedPass != nil && defaults.string(forKey: modeKey) != "sample" }
    private var pendingCreation: (name: String, id: String)?
    private func creationID(for name: String) -> String {
        if let pendingCreation, pendingCreation.name == name { return pendingCreation.id }
        let id = UUID().uuidString.lowercased()
        pendingCreation = (name,id)
        return id
    }

    func createClub(name: String) async throws {
        try await serialized {
            guard self.me.effectiveKind() == .student else { throw ClubFailure("Only current USC students can create a club.") }
            let id = self.creationID(for: name)
            if self.isPreview {
                let club = Club(id: id, name: name, fullName: name, about: "",
                                accentHex: Club.defaultPrimaryHex, secondaryHex: Club.defaultSecondaryHex)
                try self.persist(CommunityState(club: club, members: [self.me], events: [], tickets: [], myID: self.me.id, isAdmin: true))
            } else { try await self.readLiveState("create_campus_club", body: self.encode(["c":id, "title":name])) }
            self.pendingCreation = nil
        }
    }

    func stepDown(in id: String) async throws {
        try await serialized {
            guard self.phase == .community, self.club.id == id else { throw CancellationError() }
            guard self.hasOrganizerRole, !self.isClubOwner else { throw ClubFailure("Transfer ownership before stepping down.") }
            if let library = self.sampleClubs, self.isPreview {
                var sample = self.state
                var leadership = library.savedLeadership(for: sample)
                leadership.adminIDs.removeAll { $0 == sample.myID }
                sample.sampleLeadership = leadership
                try self.persist(sample)
            } else {
                try await self.readLiveState("step_down", body: self.encode(["c": id]))
            }
            self.setMemberView(false)
        }
    }

    func governance(for id: String) async throws -> ClubGovernance {
        try await serialized {
            guard self.phase == .community, self.club.id == id else { throw CancellationError() }
            if let library = self.sampleClubs, self.isPreview { return library.leadership(for: self.state) }
            try await self.reloadCatalog()
            try await self.loadClub(id)
            let data = try await self.rpc("club_governance", body: self.encode(["c": id]))
            return try JSONDecoder().decode(ClubGovernance.self, from: data)
        }
    }

    func updateLeadership(_ action: LeadershipAction, clubID: String) async throws -> ClubGovernance {
        try await serialized {
            guard self.phase == .community, self.club.id == clubID else { throw CancellationError() }
            if let library = self.sampleClubs, self.isPreview {
                var sample = self.state
                var leadership = library.savedLeadership(for: sample)
                try leadership.apply(action, in: sample)
                sample.sampleLeadership = leadership
                try self.persist(sample)
                return leadership.governance(in: sample)
            }
            let data = try await self.rpc(action.operation, body: action.parameters(clubID: clubID))
            let result = try JSONDecoder().decode(ClubGovernance.self, from: data)
            try await self.reloadCatalog()
            try await self.loadClub(clubID)
            return result
        }
    }

    func closeOwnedClub(_ id: String) async throws {
        try await serialized {
            guard self.phase == .community, self.club.id == id else { throw CancellationError() }
            if self.isPreview {
                try self.changeSample { library in
                    guard library.leadership(for: self.state).canClose else { throw ClubFailure("Only a sole member can close their club.") }
                    library.forget(id)
                }
            } else {
                _ = try await self.rpc("close_owned_club", body: self.encode(["c": id]))
                await self.loadMembership()
            }
        }
    }

    var sampleBlocked: [NamedPerson] { sampleClubs?.blocked ?? [] }

    func sampleMessageMembers(in id: String) -> [Member] {
        guard isPreview, let library = sampleClubs, let clubState = library.memberships[id] else { return [] }
        return clubState.members.map { library.titledMember($0, in: clubState) }
    }

    func authToken() async throws -> String { try await auth.accessToken() }
    func rpc(_ name: String, body: Data) async throws -> Data {
        try await request("rest/v1/rpc/" + name, body: body)
    }

    func refresh() async {
        guard phase == .community, !isPreview else { return }
        do {
            try await serialized {
                guard self.phase == .community, !self.isPreview else { return }
                try await self.reloadCatalog()
                guard self.catalog.contains(where: { $0.id == self.club.id && $0.joined }) else {
                    self.notice = "You’re no longer a member of " + self.club.name + "."
                    // Immediately gate the old club before choosing another membership.
                    self.phase = .loading
                    await self.loadMembership()
                    return
                }
                try await self.loadClub(self.club.id)
            }
        } catch is CancellationError {
            return
        } catch let error as ServerError where error.code == "42501" {
            await loadMembership()
        } catch {
            if !auth.hasSession { reset() }
            notice = error.localizedDescription
        }
    }

    func leaveSession() async throws {
        try await serialized {
            if self.isPreview && self.auth.hasSession {
                await self.enterVerifiedSession()
            } else {
                if !self.isPreview {
                    await AnnouncementPush.shared.signingOut(self)
                    try await self.auth.signOut()
                }
                self.reset()
            }
        }
    }

    private func reset() {
        accessGeneration = UUID()
        defaults.removeObject(forKey: modeKey)
        isPreview = false
        state = .sample()
        campusAccountID = nil
        sampleClubs = nil
        suggestedName = ""
        enrollmentClubID = "menasa"
        completingProfile = false
        pendingCreation = nil
        loadedPass = nil
        catalog = []
        alumniProfile = nil
        alumniApplications = []
        viewingAsMember = false
        phase = .welcome
    }

    func deleteAccount() async throws {
        try await serialized {
            guard !self.isPreview else { throw ClubFailure("Sign in to manage your account.") }
            _ = try await self.request("rest/v1/rpc/delete_account", body: Data("{}".utf8))
            MessageMailbox.clearAccount(self.alumniProfile?.id ?? self.me.id)
            self.defaults.removeObject(forKey: self.libraryKey)
            try await self.auth.signOut()
            self.reset()
            self.showAccountDeleted = true
        }
    }

    func claimOrganizer(_ invitation: String) async throws {
        try await change("claim_organizer", ["invite": invitation]) { _ in throw ClubFailure("Sign in to redeem an invitation.") }
    }

    func saveProfile(_ member: Member) async throws {
        guard member.id == state.myID else { throw ClubFailure("You can edit your own profile.") }
        if isAlumniAccount { try await saveAlumniProfile(member); return }
        if isPreview && me.effectiveKind() == .alumni && member.effectiveKind() == .student && catalog.contains(where: { $0.isOwner == true }) {
            throw ClubFailure("Complete the ownership handoff before changing a completed graduation term to a future term.")
        }
        try await change("save_profile", ["entry": member]) { sample in
            guard let index = sample.members.firstIndex(where: { $0.id == member.id }) else { throw ClubFailure("Profile unavailable.") }
            sample.members[index] = member
        }
    }

    func reopenAdmissions(for id: String) async throws {
        try await serialized {
            guard self.phase == .community, self.club.id == id else { throw CancellationError() }
            guard self.isClubOwner, !self.viewingAsMember else { throw ClubFailure("Club ownership required.") }
            if self.isPreview {
                var sample = self.state
                sample.club.admissionsOpen = true
                try self.persist(sample)
            } else {
                try await self.readLiveState("reopen_admissions", body: self.encode(["c": id]))
            }
        }
    }

    func saveClub(_ club: Club) async throws {
        guard club.id == self.club.id else { throw ClubFailure("Open this club again to edit it.") }
        guard isAdmin else { throw ClubFailure("Organizer access required.") }
        try await change("save_club", ["entry": club]) { sample in
            var updated = club
            updated.admissionsOpen = club.admissionsOpen ?? sample.club.admissionsOpen
            sample.club = updated
        }
    }

    func saveEvent(_ event: ClubEvent) async throws {
        guard isAdmin else { throw ClubFailure("Organizer access required.") }
        try await change("save_event", ["entry": event]) { sample in
            guard !sample.events.contains(where: { $0.id == event.id && $0.canceledAt != nil }) else {
                throw ClubFailure("This event was canceled.")
            }
            sample.events.removeAll { $0.id == event.id }
            var entry = event
            entry.postedAt = entry.postedAt ?? .now
            sample.events.append(entry)
            sample.events.sort { $0.startsAt < $1.startsAt }
        }
    }

    func cancelEvent(_ eventID: String) async throws {
        guard isAdmin else { throw ClubFailure("Organizer access required.") }
        try await change("cancel_event", ["eid": eventID]) { sample in
            guard let index = sample.events.firstIndex(where: { $0.id == eventID }) else { throw ClubFailure("Event unavailable.") }
            if sample.events[index].canceledAt != nil { return }
            guard sample.events[index].endsAt > .now else { throw ClubFailure("This event has ended.") }
            sample.events[index].canceledAt = .now
        }
    }

    func setRSVP(eventID: String, attending: Bool) async throws {
        struct RSVP: Encodable { let eid: String; let attending: Bool }
        try await change("set_rsvp", RSVP(eid: eventID, attending: attending)) { sample in
            guard let event = sample.events.first(where: { $0.id == eventID }), event.endsAt > .now else { throw ClubFailure("This event is closed.") }
            guard event.canceledAt == nil else { throw ClubFailure("This event was canceled.") }
            if let ticket = sample.tickets.first(where: { $0.eventID == eventID }) {
                if attending { return }
                if ticket.checkedIn { throw ClubFailure("You have already checked in.") }
                sample.tickets.removeAll { $0.id == ticket.id }
            } else if attending {
                sample.tickets.append(EventTicket(id: UUID().uuidString, eventID: eventID, checkedIn: false))
            }
        }
    }

    func memberPass() async throws -> MemberPass {
        if isPreview { return MemberPass(code: MemberPass.sampleCode, name: me.name) }
        let account = auth.accountEmail
        do {
            let fresh = try JSONDecoder().decode(MemberPass.self, from: await rpc("my_member_pass", body: Data("{}".utf8)))
            // A reply that crosses an account change belongs to the previous account.
            guard account == auth.accountEmail else { throw CancellationError() }
            auth.save(fresh)
            loadedPass = fresh
            return fresh
        } catch let error as ServerError where error.code == "42501" {
            if account == auth.accountEmail { forgetPass() }
            throw error
        }
    }

    // Fetch ahead of time, so the pass is there offline even for someone who has never opened it.
    private func keepPassOffline() {
        guard !isPreview else { return }
        Task { _ = try? await memberPass() }
    }

    private func forgetPass() {
        auth.removePass()
        loadedPass = nil
    }

    func memberWalletPass() async throws -> Data {
        guard !isPreview else { throw ClubFailure("Sign in to add your personal pass to Apple Wallet.") }
        return try await request("functions/v1/member-pass", body: Data("{}".utf8))
    }

    func eventMemberStatus(eventID: String, code: String, admit: Bool) async throws -> EventMemberStatus {
        let target = club.id
        return try await serialized {
            guard self.club.id == target, self.isAdmin else { throw ClubFailure("Organizer access required.") }
            if self.isPreview {
                guard let event = self.events.first(where: { $0.id == eventID }),
                      event.acceptsCheckIn else { throw ClubFailure("This event is closed for check-in.") }
                guard code == MemberPass.sampleCode else { throw ClubFailure("No member of this club matches that code.") }
                let status: EventMemberStatus.Status
                if let i = self.state.tickets.firstIndex(where: { $0.eventID == eventID }) {
                    if self.state.tickets[i].checkedIn { status = .alreadyCheckedIn }
                    else if admit {
                        var sample = self.state
                        sample.tickets[i].checkedIn = true
                        try self.persist(sample)
                        status = .checkedIn
                    } else { status = .going }
                } else { status = .noRSVP }
                return EventMemberStatus(memberID: self.me.id, name: self.me.name, kind: self.me.effectiveKind() ?? self.me.kind, status: status)
            }
            struct Lookup: Encodable { let c: String; let eid: String; let member_code: String; let admit: Bool }
            let data = try await self.rpc("event_member_status", body: self.encode(Lookup(c: target, eid: eventID, member_code: code, admit: admit)))
            let result = try JSONDecoder().decode(EventMemberStatus.self, from: data)
            if result.memberID == self.me.id, [.alreadyCheckedIn, .checkedIn].contains(result.status),
               let index = self.state.tickets.firstIndex(where: { $0.eventID == eventID }) {
                self.state.tickets[index].checkedIn = true
            }
            if result.status == .checkedIn, let index = self.state.attendance?.firstIndex(where: { $0.eventID == eventID }) {
                self.state.attendance?[index].checkedIn += 1
            }
            return result
        }
    }

    func serialized<T>(stopsWithCaller: Bool = false, _ work: @escaping @MainActor () async throws -> T) async throws -> T {
        let earlier = pending
        let generation = accessGeneration
        let task = Task { @MainActor in
            await earlier?.value
            guard generation == accessGeneration else { throw CancellationError() }
            if stopsWithCaller { try Task.checkCancellation() }
            return try await work()
        }
        pending = Task { _ = await task.result }
        // Anything that saves finishes even when its screen is gone.
        guard stopsWithCaller else { return try await task.value }
        return try await withTaskCancellationHandler { try await task.value } onCancel: { task.cancel() }
    }

    private func change<Body: Encodable>(_ endpoint: String, _ body: Body,
                                          sampleChange: @escaping (inout CommunityState) throws -> Void) async throws {
        let target = club.id
        try await serialized {
            guard self.phase == .community, self.club.id == target else { throw ClubFailure("Open your club to continue.") }
            if self.isPreview {
                var sample = self.state
                try sampleChange(&sample)
                try self.persist(sample)
            } else {
                let data = try self.encode(body)
                guard var parameters = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw ClubFailure("Couldn’t prepare this request.") }
                parameters["c"] = target
                try await self.readLiveState(endpoint, body: JSONSerialization.data(withJSONObject: parameters))
            }
        }
    }

    func sampleApplicationsForReview() -> [AlumniApplication] {
        sampleClubs?.alumniApplications?[club.id] ?? (club.id == CommunityState.pilot.id ? [.sample()] : [])
    }

    func decideSampleApplication(_ id: UUID, approve: Bool) throws {
        var applications = sampleApplicationsForReview()
        guard let index = applications.firstIndex(where: { $0.id == id }), var library = sampleClubs else {
            throw ClubFailure("This request is unavailable.")
        }
        let decision: AlumniApplication.Status = approve ? .approved : .declined
        if applications[index].status == decision { return }
        guard applications[index].status == .pending else { throw ClubFailure("This request has already been reviewed.") }
        applications[index].status = decision
        applications[index].decidedAt = .now
        var queues = library.alumniApplications ?? [:]
        queues[club.id] = applications
        library.alumniApplications = queues
        var revised = state
        let application = applications[index]
        let memberID = "demo-approved-" + id.uuidString.lowercased()
        if approve && !revised.members.contains(where: { $0.id == memberID }) {
            var member = Member(id: memberID, name: application.name, kind: .alumni)
            member.graduationTerm = application.graduationTerm
            member.graduationYear = application.graduationYear
            revised.members.append(member)
        }
        library.memberships[club.id] = revised
        defaults.set(try JSONEncoder().encode(library), forKey: libraryKey)
        sampleClubs = library
        activate(revised)
    }

    /// Changes the sample community as a whole. Another club opens if the current one is gone.
    func changeSample(_ change: (inout SampleClubs) throws -> Void) throws {
        guard var library = sampleClubs else { throw ClubFailure("Open the sample community first.") }
        try change(&library)
        guard let open = library.memberships[library.activeID] ?? library.memberships.values.min(by: { $0.club.id < $1.club.id }) else {
            throw ClubFailure("This is your only club in the sample community. Join another one first.")
        }
        library.activeID = open.club.id
        defaults.set(try JSONEncoder().encode(library), forKey: libraryKey)
        sampleClubs = library
        catalog = library.catalog
        activate(open)
    }

    /// Shows the result of a change that the server has confirmed, until the next refresh.
    func updateOpenClub(_ change: (inout CommunityState) -> Void) { change(&state) }

    func persist(_ sample: CommunityState) throws {
        guard var library = sampleClubs else { throw ClubFailure("Open the sample community first.") }
        let revised = library.updateMembership(sample, previousProfile: me)
        defaults.set(try JSONEncoder().encode(library), forKey: libraryKey)
        sampleClubs = library
        catalog = library.catalog
        activate(revised)
    }

    func encode<T: Encodable>(_ value: T) throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(value)
    }

    private func readLiveState(_ endpoint: String, body: Data) async throws {
        let data = try await request("rest/v1/rpc/" + endpoint, body: body)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let raw = try decoder.singleValueContainer().decode(String.self)
            for fractional in [true, false] {
                if let date = try? Date.ISO8601FormatStyle(includingFractionalSeconds: fractional).parse(raw) { return date }
            }
            throw ClubFailure("The event date could not be read.")
        }
        let fresh = try decoder.decode(CommunityState.self, from: data)
        guard fresh.members.contains(where: { $0.id == fresh.myID }) else { throw ClubFailure("Your membership could not be loaded.") }
        activate(fresh)
    }

    private func request(_ path: String, body: Data) async throws -> Data {
        guard !isPreview || !path.hasPrefix("rest/") else { throw ClubFailure("Leave the sample community to use your account.") }
        let generation = accessGeneration
        let token = try await auth.accessToken()
        guard accessGeneration == generation else { throw CancellationError() }
        var request = URLRequest(url: PilotConfiguration.url.appending(path: path), cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 25)
        request.httpMethod = "POST"
        request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
        request.setValue(PilotConfiguration.key, forHTTPHeaderField: "apikey")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = body
        let (data, response) = try await URLSession.shared.data(for: request)
        guard accessGeneration == generation else { throw CancellationError() }
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        guard (200..<300).contains(http.statusCode) else {
            if let problem = try? JSONDecoder().decode(ServerError.self, from: data) {
                if problem.code == "28000" {
                    // Credentials are discarded when the verified identity is no longer recognized.
                    // Clear the roster and credentials immediately on that response.
                    try? await auth.signOut()
                    reset()
                }
                throw problem
            }
            throw ClubFailure("CampuSync couldn’t complete this request. Please try again.")
        }
        return data
    }

    /// The server read the message and turned it down, so sending it again unchanged can't succeed.
    static func isRefusal(_ error: Error) -> Bool {
        guard let code = (error as? ServerError)?.code else { return false }
        return code == "42501" || code.hasPrefix("22") || code.hasPrefix("23")
    }

    private struct ServerError: Decodable, LocalizedError {
        let code: String?
        let message: String?
        let error: String?
        var errorDescription: String? {
            if code == "23514" { return "One of the fields is too long or outside its allowed range. Shorten it and try again." }
            return message ?? error ?? "CampuSync couldn’t complete this request."
        }
    }
}

extension ClubStore {
    func announcementBoard(_ id: String) async throws -> AnnouncementBoardData {
        guard phase == .community, catalog.contains(where: { $0.id == id && $0.joined }) else {
            throw ClubFailure("Club membership required.")
        }
        if isPreview { return sampleClubs?.memberships[id]?.sampleAnnouncementBoard ?? AnnouncementBoardData() }
        return try JSONDecoder().decode(AnnouncementBoardData.self, from: await rpc("announcement_board", body: encode(["c": id])))
    }

    func setAnnouncementPush(_ id: String, enabled: Bool) async throws -> AnnouncementBoardData {
        struct Input: Encodable { let c: String; let enabled: Bool }
        return try await serialized {
            guard self.phase == .community, self.catalog.contains(where: { $0.id == id && $0.joined }) else {
                throw ClubFailure("Club membership required.")
            }
            if self.isPreview {
                guard self.club.id == id else { throw ClubFailure("Open this club again.") }
                var sample = self.state
                var board = sample.sampleAnnouncementBoard ?? AnnouncementBoardData()
                board.pushEnabled = enabled
                sample.sampleAnnouncementBoard = board
                try self.persist(sample)
                return board
            }
            let data = try await self.rpc("set_announcement_push", body: self.encode(Input(c: id, enabled: enabled)))
            return try JSONDecoder().decode(AnnouncementBoardData.self, from: data)
        }
    }

    func publishAnnouncement(_ id: String, id postID: UUID, title: String, message: String) async throws -> AnnouncementBoardData {
        struct Input: Encodable { let c: String; let post_id: UUID; let title: String; let body: String }
        return try await serialized {
            guard self.canPublishAnnouncements(in: id) else { throw ClubFailure("Current club leadership or e-board membership required.") }
            let title = title.communityTrimmed, message = message.communityTrimmed
            guard (1...100).contains(title.unicodeScalars.count), (1...2000).contains(message.unicodeScalars.count) else { throw ClubFailure("Use a title of up to 100 characters and a message of up to 2,000 characters.") }
            if self.isPreview {
                guard self.club.id == id else { throw ClubFailure("Open this club again.") }
                var sample = self.state
                var board = sample.sampleAnnouncementBoard ?? AnnouncementBoardData()
                if !board.posts.contains(where: { $0.id == postID }) {
                    board.posts.insert(.init(id: postID, title: title, body: message, postedAt: Date.now.timeIntervalSince1970, mine: true), at: 0)
                }
                sample.sampleAnnouncementBoard = board
                try self.persist(sample)
                return board
            }
            let data = try await self.rpc("publish_announcement", body: self.encode(Input(c: id, post_id: postID, title: title, body: message)))
            return try JSONDecoder().decode(AnnouncementBoardData.self, from: data)
        }
    }
}
