import SwiftUI

@main
struct CampuSyncApp: App {
    @UIApplicationDelegateAdaptor(AnnouncementAppDelegate.self) private var announcementDelegate
    @State private var store = ClubStore()

    init() {
        let defaults = UserDefaults.standard
        Self.migratePreferences(defaults)
        #if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        if arguments.contains("-CampuSyncResetIntroduction") {
            defaults.set(false, forKey: introductionCompletedKey)
            defaults.removeObject(forKey: "campusync.incoming-link")
            return
        }
        if arguments.contains("-CampuSyncFreshDemo") {
            defaults.set(true, forKey: introductionCompletedKey)
            return
        }
        #endif
        // Previous builds saved the active club even after the member signed out.
        if defaults.object(forKey: introductionCompletedKey) == nil,
           defaults.string(forKey: "campusync.active-club") != nil {
            defaults.set(true, forKey: introductionCompletedKey)
        }
    }

    private static func migratePreferences(_ defaults: UserDefaults) {
        guard let bundleID = Bundle.main.bundleIdentifier,
              let stored = defaults.persistentDomain(forName: bundleID) else { return }
        let oldPrefix = "clubconnect."
        for (key, value) in stored where key.hasPrefix(oldPrefix) {
            let newKey = "campusync." + key.dropFirst(oldPrefix.count)
            if stored[newKey] == nil { defaults.set(value, forKey: newKey) }
            defaults.removeObject(forKey: key)
        }
    }

    var body: some Scene {
        WindowGroup {
            AppRoot()
                .environment(store)
                .brandScope()
        }
    }
}

private let introductionCompletedKey = "campusync.introduction-completed"

private enum Destination: Hashable { case home, people, club, messages, profile }

private struct Invitation: Equatable {
    var event: String?
    var clubID: String
    var sample: Bool
    var alumni: Bool
    init?(_ url: URL) {
        guard PilotConfiguration.handlesAppURL(url), let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
        let path = url.lastPathComponent
        switch url.host {
        case "join": clubID = path; event = nil
        case "event":
            guard let uuid = UUID(uuidString: path) else { return nil }
            event = uuid.uuidString.lowercased()
            clubID = components.queryItems?.first(where: { $0.name == "club" })?.value ?? "menasa"
        default: return nil
        }
        guard clubID == "menasa" || UUID(uuidString: clubID) != nil else { return nil }
        clubID = clubID.lowercased()
        sample = components.queryItems?.contains(.init(name: "sample", value: "1")) ?? false
        alumni = url.host == "join" && !sample && components.queryItems?.contains(.init(name: "alumni", value: "1")) == true
    }

    var savedLink: String {
        if let event { return "campusync://event/\(event)?club=\(clubID)" + (sample ? "&sample=1" : "") }
        return "campusync://join/\(clubID)" + (alumni ? "?alumni=1" : sample ? "?sample=1" : "")
    }
}

private struct EventLink: Identifiable { let id: String }

private enum LaunchPhase { case visible, fading, finished }

private struct AppRoot: View {
    @Environment(ClubStore.self) private var store
    @Environment(\.scenePhase) private var scenePhase
    @State private var tab = Destination.home
    @State private var launchPhase = LaunchPhase.visible
    @AppStorage(introductionCompletedKey) private var didFinishIntroduction = false
    // Email verification may relaunch the app. Persist only the validated club/event route.
    @AppStorage("campusync.incoming-link") private var pendingLink = ""
    @AppStorage("campusync.invitation-applicant") private var invitationApplicant = ""
    private var route: Invitation? { URL(string: pendingLink).flatMap(Invitation.init) }
    @State private var linkedEvent: EventLink?
    @State private var linkedClubID: String?
    @State private var homePath: [HomeRoute] = []
    @State private var switchCommunity = false
    @State private var joinInvitation: ClubListing?
    @State private var alumniRequestTarget: ClubListing?
    @State private var switchingToInvitation: String?
    @State private var presentedApplicationLink: String?
    @State private var showingSavedPass = false
    @State private var loadingIsSlow = false

    @ViewBuilder private var content: some View {
        switch store.phase {
        case .loading: opening
        case .welcome:
            if !didFinishIntroduction && route == nil {
                FirstRunIntroduction { didFinishIntroduction = true }
            } else {
                WelcomeView(sampleInvitation: route?.sample == true, alumniInvitation: route?.alumni == true,
                            invitedClubName: route.flatMap { link in
                                store.catalog.first { $0.id == link.clubID }?.club.name ?? (link.clubID == "menasa" ? "MENASA" : nil)
                            })
            }
        case .enrollment: EnrollmentView()
        case .alumniClubs: AlumniMembershipView(showingInvitation: alumniRequestTarget != nil)
        case .community: tabs.brandScope(store.club).id(store.isPreview)
        case .reconnect:
            ViewThatFits(in: .vertical) {
                reconnect
                // The largest text sizes need more than one screen.
                ScrollView { reconnect.padding(.vertical) }
            }
        }
    }

    private var opening: some View {
        // Matching room above keeps the progress view centered, whether or not the button is there.
        let room = Text("Show member pass").multilineTextAlignment(.center).frame(minHeight: 44).hidden()
        return VStack(spacing: 16) {
            room
            ProgressView("Opening CampuSync…")
            room.overlay {
                if loadingIsSlow, store.offersPassWhileLoading {
                    Button { showingSavedPass = true } label: {
                        Text("Show member pass").multilineTextAlignment(.center)
                            .frame(maxHeight: .infinity).contentShape(Rectangle())
                    }
                    .transition(.opacity)
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var reconnect: some View {
        ContentUnavailableView {
            Label("Couldn’t load your club", systemImage: "wifi.exclamationmark")
        } description: {
            Text("Check your connection and try again.")
        } actions: {
            Button("Try again") { Task { await store.loadMembership() } }
            if store.loadedPass != nil { Button("Show member pass") { showingSavedPass = true } }
            Button("Sign out") { Task { try? await store.leaveSession() } }
        }
    }

    var body: some View {
        ZStack {
            if launchPhase != .visible {
                content.transition(.identity)
            }
            if launchPhase != .finished {
                LaunchAppearance(onSkip: { launchPhase = .finished }) {
                    withAnimation(.easeOut(duration: 0.28)) {
                        launchPhase = .fading
                    } completion: {
                        launchPhase = .finished
                    }
                }
                .opacity(launchPhase == .fading ? 0 : 1)
                .allowsHitTesting(launchPhase == .visible)
            }
        }
        .task {
            if route != nil { didFinishIntroduction = true }
            await store.start()
            followLink()
        }
        .task(id: store.phase) {
            loadingIsSlow = false
            guard store.phase == .loading else { return }
            do { try await Task.sleep(for: .seconds(3)) } catch { return }
            withAnimation(.easeOut(duration: 0.3)) { loadingIsSlow = true }
        }
        // An organizer may be scanning the pass. It stays open when loading ends, and links and alerts wait for it.
        .sheet(isPresented: $showingSavedPass, onDismiss: followLink) { MemberPassView() }
        .onChange(of: store.club.id) { _, _ in homePath = [] }
        .onChange(of: store.phase) { _, phase in
            if phase == .enrollment || phase == .alumniClubs || phase == .community || phase == .reconnect {
                didFinishIntroduction = true
            }
            if phase == .welcome {
                showingSavedPass = false
                if !invitationApplicant.isEmpty { clearInvitation() }
            }
            if phase != .community {
                tab = .home
                homePath = []
                linkedEvent = nil
                linkedClubID = nil
                joinInvitation = nil
                if phase == .welcome || phase == .enrollment { alumniRequestTarget = nil }
            }
            followLink()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active, store.phase == .community { Task { await store.refresh() } }
        }
        // Messages written without a connection leave when it returns, whichever screen is open.
        .task(id: scenePhase == .active && store.phase == .community && !store.isPreview) {
            guard scenePhase == .active, store.phase == .community, !store.isPreview else { return }
            while !Task.isCancelled {
                try? await AccountMessageInbox(store: store, clubFilter: nil).deliverPending()
                do { try await Task.sleep(for: .seconds(20)) } catch { return }
            }
        }
        .onChange(of: invitedMembership?.joined) { _, joined in
            guard joined == true else { return }
            if store.phase == .alumniClubs {
                // Entering the first club changes phase and stops the pending-review poll.
                Task { await store.loadMembership() }
            } else {
                followLink()
            }
        }
        .task(id: pendingReviewToRefresh) {
            guard let link = pendingReviewToRefresh else { return }
            while !Task.isCancelled, pendingReviewToRefresh == link {
                do {
                    try await Task.sleep(for: .seconds(20))
                    try await store.reloadCatalog()
                    try Task.checkCancellation()
                    guard pendingLink == link else { return }
                    followLink()
                } catch is CancellationError { return }
                catch { continue }
            }
        }
        .onOpenURL { url in
            if PilotConfiguration.handlesAppURL(url), url.host == "auth", url.path == "/callback" {
                didFinishIntroduction = true
                launchPhase = .finished
                Task {
                    do { try await store.verifyEmailLink(url) }
                    catch { store.notice = error.localizedDescription }
                }
                return
            }
            guard let link = Invitation(url) else { return }
            didFinishIntroduction = true
            launchPhase = .finished
            invitationApplicant = ""
            pendingLink = link.savedLink
            linkedEvent = nil
            presentedApplicationLink = nil
            Task {
                if store.phase == .alumniClubs && !store.catalog.contains(where: { $0.id == link.clubID }) {
                    await store.loadMembership()
                } else if store.phase == .community {
                    await store.refresh()
                }
                followLink()
            }
        }
        .sheet(item: $linkedEvent) { item in
            NavigationStack {
                EventDetailView(eventID: item.id)
                    .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { linkedEvent = nil } } }
            }
            .brandScope(store.club)
        }
        .confirmationDialog("Open the shared community?", isPresented: $switchCommunity, titleVisibility: .visible) {
            Button(store.isPreview ? "Leave sample and sign in" : "Open sample community") {
                Task {
                    if store.isPreview { try? await store.leaveSession() }
                    else { store.openSample(); followLink() }
                }
            }
            Button("Cancel", role: .cancel) { clearInvitation() }
        }
        .sheet(item: $alumniRequestTarget, onDismiss: finishedInvitationSheet) { target in
            AlumniApplicationSheet(club: target.club) { rememberPendingApplication() }
        }
        .alert("Join " + (joinInvitation?.club.name ?? "club") + "?", isPresented: Binding(
            get: { joinInvitation != nil }, set: { if !$0 { joinInvitation = nil } }
        ), presenting: joinInvitation) { listing in
            Button("Join club") {
                Task {
                    do { try await store.joinAdditionalClub(listing.id); followLink() }
                    catch { clearInvitation(); store.notice = error.localizedDescription }
                }
            }
            Button("Cancel", role: .cancel) { clearInvitation() }
        } message: { _ in Text("Joining makes your profile visible to the other members.") }
        .alert("CampuSync", isPresented: Binding(get: { store.notice != nil && !showingSavedPass }, set: { if !$0 { store.notice = nil } })) {
            Button("OK") { store.notice = nil }
        } message: { Text(store.notice ?? "") }
        .alert("Account deleted", isPresented: Binding(get: { store.showAccountDeleted }, set: { store.showAccountDeleted = $0 })) {
            Button("Done", role: .cancel) {}
        } message: {
            Text("Your CampuSync profile and registrations have been deleted.")
        }
        .clubLeadershipPrompts()
        .announcementPushHandling(paused: showingSavedPass)
    }

    @ViewBuilder private var tabs: some View {
        if #available(iOS 18, *) {
            TabView(selection: $tab) {
                Tab("Home", systemImage: "house", value: .home) { home }
                Tab("People", systemImage: "person.2", value: .people) { clubPeople }
                Tab("Clubs", systemImage: "building.columns", value: .club) { campusClubs }
                Tab("Messages", systemImage: "bubble.left.and.bubble.right", value: .messages) { MessagesView() }
                Tab("Profile", systemImage: "person.crop.circle", value: .profile) { MyProfileView() }
            }.tabViewStyle(.sidebarAdaptable)
        } else {
            TabView(selection: $tab) {
                home.tabItem { Label("Home", systemImage: "house") }.tag(Destination.home)
                clubPeople.tabItem { Label("People", systemImage: "person.2") }.tag(Destination.people)
                campusClubs.tabItem { Label("Clubs", systemImage: "building.columns") }.tag(Destination.club)
                MessagesView().tabItem { Label("Messages", systemImage: "bubble.left.and.bubble.right") }.tag(Destination.messages)
                MyProfileView().tabItem { Label("Profile", systemImage: "person.crop.circle") }.tag(Destination.profile)
            }
        }
    }

    private var home: some View {
        CommunityHome(path: $homePath)
            .brandScope(store.club)
            .id(store.club.id)
    }
    private var clubPeople: some View { PeopleView().brandScope(store.club).id(store.club.id) }
    private var campusClubs: some View {
        ClubView(invitedClub: $linkedClubID) {
            homePath = [.calendar(UUID())]
            tab = .home
        }
    }

    private var invitedMembership: ClubListing? {
        guard let route else { return nil }
        return store.catalog.first { $0.id == route.clubID }
    }

    private var pendingReviewToRefresh: String? {
        guard scenePhase == .active, !invitationApplicant.isEmpty,
              store.phase == .community || store.phase == .alumniClubs,
              invitationApplicant == store.alumniProfile?.id, route?.event != nil else { return nil }
        return pendingLink
    }

    private var invitedRequest: AlumniApplication? {
        guard let route else { return nil }
        return store.alumniApplications.filter { $0.clubID == route.clubID }.max { $0.submittedAt < $1.submittedAt }
    }

    private func clearInvitation() {
        invitationApplicant = ""
        pendingLink = ""
        presentedApplicationLink = nil
    }

    private func rememberPendingApplication() {
        if route?.event != nil, invitedRequest?.status == .pending, let profile = store.alumniProfile {
            invitationApplicant = profile.id
        }
    }

    private func finishedInvitationSheet() {
        guard presentedApplicationLink == pendingLink else { return }
        rememberPendingApplication()
        if invitedMembership?.joined == true { followLink() }
        else if invitationApplicant.isEmpty || invitedRequest?.status != .pending { clearInvitation() }
    }

    private func presentApplication(_ target: ClubListing, for route: Invitation) {
        if !invitationApplicant.isEmpty {
            if invitedRequest?.status == .pending { return }
            if invitedRequest?.status == .declined || invitedRequest?.status == .withdrawn {
                clearInvitation()
                return
            }
        }
        guard presentedApplicationLink != route.savedLink else { return }
        presentedApplicationLink = route.savedLink
        store.enrollmentClubID = target.id
        alumniRequestTarget = target
        rememberPendingApplication()
    }

    private func followLink() {
        guard !showingSavedPass, let route else { return }
        if store.phase == .alumniClubs || store.phase == .community,
           !invitationApplicant.isEmpty, invitationApplicant != store.alumniProfile?.id {
            clearInvitation()
            return
        }
        if store.phase == .alumniClubs, !route.sample {
            if let target = invitedMembership {
                if !target.joined { presentApplication(target, for: route) }
            } else {
                clearInvitation()
                store.notice = "This club is unavailable."
            }
            return
        }
        if store.phase == .enrollment, !store.completingProfile,
           store.catalog.contains(where: { $0.id == route.clubID && ($0.canJoin || store.isAlumniAccount) }) {
            store.enrollmentClubID = route.clubID
        }
        guard store.phase == .community else { return }
        if route.sample != store.isPreview {
            switchCommunity = true
            return
        }
        if alumniRequestTarget != nil, invitedMembership?.joined == true {
            alumniRequestTarget = nil
            return
        }
        if route.clubID != store.club.id {
            guard let target = store.catalog.first(where: { $0.id == route.clubID }) else {
                clearInvitation()
                store.notice = "This club is unavailable."
                return
            }
            if !target.joined {
                if store.isAlumniAccount {
                    presentApplication(target, for: route)
                } else if target.canJoin {
                    joinInvitation = target
                } else {
                    clearInvitation()
                    store.notice = "This club is unavailable."
                }
                return
            }
            guard switchingToInvitation != route.savedLink else { return }
            switchingToInvitation = route.savedLink
            Task {
                defer { if switchingToInvitation == route.savedLink { switchingToInvitation = nil } }
                do { try await store.selectClub(target.id); followLink() }
                catch {
                    guard pendingLink == route.savedLink else { return }
                    if invitationApplicant.isEmpty { clearInvitation() }
                    store.notice = error.localizedDescription
                }
            }
            return
        }
        clearInvitation()
        if let id = route.event {
            homePath = []
            tab = .home
            linkedEvent = EventLink(id: id)
        } else {
            linkedClubID = route.clubID
            tab = .club
        }
    }
}
