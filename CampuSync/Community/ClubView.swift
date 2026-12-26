import SwiftUI

struct ActiveClubMenu: View {
    @Environment(ClubStore.self) private var store
    /// The room for the name. A menu that needs more than the bar has ends up behind the bar's "More" button.
    var nameWidth: CGFloat = 150

    /// What the tabs at the top of an iPad leave free on each side in a page this wide.
    static func nameWidth(besideTabsIn page: CGFloat) -> CGFloat { min(150, (page - 500) / 2 - 42) }

    var body: some View {
        Menu {
            ForEach(store.catalog.filter(\.joined)) { entry in
                Button {
                    Task { do { try await store.selectClub(entry.id) } catch { store.notice = error.localizedDescription } }
                } label: {
                    if entry.id == store.club.id { Label(entry.club.name, systemImage: "checkmark") }
                    else { Text(entry.club.name) }
                }
            }
        } label: {
            HStack(spacing: 4) {
                if nameWidth < 90 { ClubBadge(club: store.club, side: 26) }
                else { Text(store.club.name).lineLimit(1).minimumScaleFactor(0.8) }
                Image(systemName: "chevron.down").font(.caption2)
            }.frame(maxWidth: max(nameWidth, 44))
        }
        .accessibilityLabel("Switch club, " + store.club.name)
    }
}

private enum ClubRoute: Hashable {
    case club(String)
    case event(club: String, event: String)

    var clubID: String {
        switch self {
        case .club(let id), .event(let id, _): id
        }
    }
}

struct ClubView: View {
    @Environment(ClubStore.self) private var store
    @Environment(\.brandTheme) private var theme
    @Binding var invitedClub: String?
    let onShowEvents: () -> Void
    @State private var query = ""
    @State private var path: [ClubRoute] = []
    @State private var creating = false
    @State private var joining: ClubListing?
    @State private var busy = false

    init(invitedClub: Binding<String?>, onShowEvents: @escaping () -> Void) {
        _invitedClub = invitedClub
        self.onShowEvents = onShowEvents
    }

    var body: some View {
        NavigationStack(path: $path) {
            List {
                let matches = store.catalog.filter { query.isEmpty || $0.club.name.localizedStandardContains(query) || $0.club.fullName.localizedStandardContains(query) }
                let memberships = matches.filter(\.joined)
                let statuses = Dictionary(grouping: store.alumniApplications, by: \.clubID)
                    .compactMapValues { rows in rows.max { $0.submittedAt < $1.submittedAt }?.statusTitle }
                let available = matches.filter { !$0.joined && ($0.canJoin || statuses[$0.id] != nil) }
                if memberships.isEmpty && available.isEmpty && !query.isEmpty {
                    ContentUnavailableView.search(text: query)
                        .listRowBackground(Color.clear)
                }
                if !memberships.isEmpty {
                    Section("My clubs") {
                        ForEach(memberships) { entry in
                            Button {
                                perform {
                                    try await store.selectClub(entry.id)
                                    path = [.club(entry.id)]
                                }
                            } label: { clubRow(entry, joined: true) }
                            .accessibilityIdentifier("select-club-" + entry.id)
                            .clubCardRow()
                        }
                    }.listRowBackground(theme.surface)
                }
                let requested = available.filter { statuses[$0.id] != nil }
                if !requested.isEmpty {
                    Section("Your requests") {
                        ForEach(requested) { entry in applyRow(entry, status: statuses[entry.id]) }
                    }.listRowBackground(theme.surface)
                }
                let discoverable = available.filter { statuses[$0.id] == nil }
                if !discoverable.isEmpty {
                    Section("Discover clubs") {
                        ForEach(discoverable) { entry in applyRow(entry) }
                    }.listRowBackground(theme.surface)
                }
                if !store.isPreview && !store.isAlumniAccount {
                    Section {
                        Button("Explore the sample community") { store.openSample() }
                    }.listRowBackground(theme.surface)
                }
            }
            .disabled(busy)
            .navigationTitle("Campus clubs")
            .brandListBackground()
            .searchable(text: $query, prompt: "Find a club")
            .refreshable { await store.refresh() }
            .toolbar {
                if store.isAlumniAccount {
                    ToolbarItem(placement: .primaryAction) {
                        Button { Task { await store.refresh() } } label: { Label("Refresh memberships", systemImage: "arrow.clockwise") }
                    }
                } else if store.me.effectiveKind() == .student {
                    ToolbarItem(placement: .primaryAction) {
                        Button { creating = true } label: { Label("Create a club", systemImage: "plus") }
                    }
                }
            }
            .navigationDestination(for: ClubRoute.self) { route in
                if route.clubID == store.club.id {
                    switch route {
                    case .club(let id):
                        CurrentClubView(onShowEvents: onShowEvents, openEvent: { path.append(.event(club: id, event: $0)) }, onLeft: { path = [] })
                            .id(id)
                            .brandScope(store.club)
                    case .event(_, let eventID):
                        EventDetailView(eventID: eventID)
                            .brandScope(store.club)
                    }
                }
            }
            .sheet(isPresented: $creating) { CreateClubView { path = [.club(store.club.id)] } }
            .sheet(item: $joining) { entry in
                if store.isAlumniAccount {
                    AlumniApplicationSheet(club: entry.club) {}
                } else {
                    JoinClubView(club: entry.club) { path = [.club(entry.id)] }
                }
            }
        }
        .task { await store.refresh() }
        .onChange(of: invitedClub, initial: true) { _, _ in openInvitation() }
        .onChange(of: store.club.id, initial: true) { _, clubID in
            if invitedClub == clubID {
                openInvitation()
            } else if let route = path.first, route.clubID != clubID {
                // A switch from another tab discards the previous club’s pushed event.
                path = [.club(clubID)]
            }
        }
    }

    private func openInvitation() {
        guard let invitedClub, invitedClub == store.club.id else { return }
        path = [.club(invitedClub)]
        self.invitedClub = nil
    }

    private func applyRow(_ entry: ClubListing, status: String? = nil) -> some View {
        Button { joining = entry } label: { clubRow(entry, joined: false, status: status) }
            .accessibilityIdentifier("discover-club-" + entry.id)
            .clubCardRow()
    }

    private func clubRow(_ entry: ClubListing, joined: Bool, status: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ClubCover(club: entry.club)
                .frame(height: 110)
                .overlay(alignment: .bottomLeading) {
                    ClubBadge(club: entry.club, side: 46)
                        .padding(3).background(theme.surface, in: .rect(cornerRadius: 14))
                        .offset(x: 14, y: 14)
                }
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(entry.club.name).font(BrandTypography.title2).foregroundStyle(theme.ink)
                    Spacer()
                    if entry.id == store.club.id {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(theme.accent)
                            .accessibilityLabel("Active club")
                    } else {
                        Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
                            .accessibilityHidden(true)
                    }
                }
                if !entry.club.about.isEmpty {
                    Text(entry.club.about).font(.subheadline).lineLimit(2).foregroundStyle(theme.ink.opacity(0.8))
                }
                HStack {
                    if let count = entry.memberCount {
                        Text(count == 1 ? "1 member" : "\(count.formatted()) members")
                    }
                    if entry.isAdmin, let count = entry.pendingRequestCount, count > 0 {
                        Text(count == 1 ? "1 membership request" : "\(count) membership requests")
                    } else if joined {
                        Text(entry.role.title)
                    } else if let status {
                        Text(status)
                    }
                }.font(.caption.weight(.semibold)).foregroundStyle(theme.accent)
            }.padding(.horizontal, 16).padding(.top, 20).padding(.bottom, 16)
        }
        .background(theme.surface)
        .clipShape(.rect(cornerRadius: 20))
        .contentShape(.rect(cornerRadius: 20))
        .accessibilityElement(children: .combine)
        .padding(.bottom, 10)
    }

    private func perform(_ action: @escaping @MainActor () async throws -> Void) {
        guard !busy else { return }
        busy = true
        Task {
            defer { busy = false }
            do { try await action() }
            catch { store.notice = error.localizedDescription }
        }
    }
}

private struct JoinClubView: View {
    @Environment(ClubStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let club: Club
    let onJoined: () -> Void
    @State private var joining = false
    @State private var problem: String?

    var body: some View {
        NavigationStack {
            AccountPage(title: "Join " + club.name, detail: "Members can see your profile once you join.",
                        navigationTitle: "Join club", reply: problem.map { .problem($0) }, isBusy: joining) {
                AccountClubCard(club: club, detail: club.fullName) {}.padding(.top, 20)
                if !club.about.isEmpty {
                    AccountHeading("About")
                    Text(club.about).accountCard()
                }
            } actions: {
                AccountAction("Join " + club.name, busyTitle: joining ? "Joining…" : nil) {
                    guard !joining else { return }
                    joining = true
                    problem = nil
                    Task {
                        defer { joining = false }
                        do {
                            try await store.joinAdditionalClub(club.id)
                            dismiss()
                            onJoined()
                        } catch { problem = error.localizedDescription }
                    }
                }
            }
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() }.disabled(joining) } }
        }
        .brandScope(club)
        .interactiveDismissDisabled(joining)
    }
}

private struct CreateClubView: View {
    @Environment(ClubStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var saving = false
    @State private var needs = AccountNeeds<Place>()
    @FocusState private var typing: Place?
    var onCreated: () -> Void

    private enum Place { case name }

    private var missing: [AccountNeed<Place>] {
        let title = name.communityTrimmed
        if title.isEmpty { return [.init(.name, "Name your club first.", typing: .name)] }
        return title.count > 60 ? [.init(.name, "Use a club name of up to 60 characters.", typing: .name, isPressing: true)] : []
    }

    var body: some View {
        let need = needs.shown(missing)
        NavigationStack {
            AccountPage(title: "Create a club",
                        detail: "You’ll be the first organizer. You can set your club’s logo, colors, and description next.",
                        reply: needs.failure.map { .problem($0) }, typing: typing, need: need,
                        attempt: needs.attempt, isBusy: saving) {
                AccountTextField(label: "Club name", text: $name, place: .name, focus: $typing, prompt: "What people call it", need: need)
                    .textInputAutocapitalization(.words).submitLabel(.done).onSubmit(create)
                    .padding(.top, 24)
            } actions: {
                AccountAction("Create club", busyTitle: saving ? "Creating…" : nil, action: create)
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    DiscardingCancelButton(hasChanges: !name.communityTrimmed.isEmpty).disabled(saving)
                }
            }
            .onChange(of: name) { needs.failure = nil }
        }
        .keepsUnsavedChanges(!name.communityTrimmed.isEmpty, saving: saving)
    }

    private func create() {
        guard !saving else { return }
        if let need = needs.ask(missing) { typing = need.typing; return }
        saving = true
        typing = nil
        Task {
            defer { saving = false }
            do { try await store.createClub(name: name.communityTrimmed); dismiss(); onCreated() }
            catch { needs.failure = error.localizedDescription }
        }
    }
}

private struct CurrentClubView: View {
    @Environment(ClubStore.self) private var store
    @Environment(\.brandTheme) private var theme
    @State private var editing = false
    @State private var leadership = false
    @State private var creatingEvent = false
    @State private var reviewingApplications = false
    @State private var showingRemoved = false
    @State private var confirmingLeave = false
    @State private var leaving = false
    var onShowEvents: () -> Void
    var openEvent: (String) -> Void
    /// Back to the list of clubs.
    var onLeft: () -> Void

    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { clock in
            clubPage(at: clock.date)
        }
        .navigationTitle(store.club.name).navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if store.isAdmin {
                ToolbarItem(placement: .primaryAction) { Button("Edit") { editing = true }.accessibilityLabel("Edit club") }
            }
        }
        .sheet(isPresented: $editing) { ClubEditor(club: store.club) }
        .sheet(isPresented: $leadership) { ClubLeadershipView(club: store.club) }
        .sheet(isPresented: $creatingEvent) { EventEditorView(event: nil, onSave: openEvent) }
        .sheet(isPresented: $reviewingApplications) {
            AlumniReviewQueue(club: store.club).brandScope(store.club)
        }
        .sheet(isPresented: $showingRemoved) { RemovedPeopleView(club: store.club) }
    }

    private func clubPage(at now: Date) -> some View {
        let upcoming = store.upcomingEvents(at: now)
        return List {
            Section { ClubIdentity(club: store.club) }.listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
            Section {
                NavigationLink {
                    AnnouncementBoard(club: store.club).brandScope(store.club)
                } label: { Label("Announcements", systemImage: "megaphone") }
                .accessibilityIdentifier("club-announcements")
                NavigationLink { CommunityAbout() } label: {
                    Label("About and board", systemImage: "info.circle")
                }.accessibilityIdentifier("club-about")
            }.listRowBackground(theme.surface)
            Section("Upcoming events") {
                if upcoming.isEmpty {
                    Text("No upcoming events")
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("club-events-empty")
                } else {
                    ForEach(upcoming.prefix(3)) { event in
                        NavigationLink(value: ClubRoute.event(club: store.club.id, event: event.id)) {
                            ClubEventRow(event: event)
                        }
                        .accessibilityIdentifier("club-event-" + event.id)
                    }
                    if upcoming.count > 3 {
                        Button("See all upcoming events", action: onShowEvents)
                            .accessibilityIdentifier("club-all-upcoming")
                    }
                }
                if store.isAdmin {
                    Button { creatingEvent = true } label: { Label("Create event", systemImage: "calendar.badge.plus") }
                        .accessibilityIdentifier("club-create-event")
                }
            }.listRowBackground(theme.surface)

            if store.hasOrganizerRole {
                Section {
                    Toggle("View as a member", isOn: Binding(get: { store.viewingAsMember }, set: { store.setMemberView($0) }))
                        .accessibilityIdentifier("member-view-toggle")
                    if !store.viewingAsMember {
                        Button { reviewingApplications = true } label: {
                            HStack {
                                Label("Membership requests", systemImage: "person.crop.circle.badge.clock")
                                Spacer()
                                if let count = store.catalog.first(where: { $0.id == store.club.id })?.pendingRequestCount, count > 0 {
                                    Text(count.formatted()).font(.subheadline.monospacedDigit().weight(.semibold))
                                        .padding(.horizontal, 8).padding(.vertical, 3)
                                        .background(theme.wash, in: Capsule())
                                        .accessibilityLabel("\(count) pending")
                                }
                            }
                        }.accessibilityIdentifier("review-alumni-requests")
                        Button("Club leadership") { leadership = true }
                        Button("Removed members") { showingRemoved = true }
                    }
                } header: { Text("Your role") } footer: {
                    Text("Member view hides the organizer tools for this club. You can switch back here.")
                }.listRowBackground(theme.surface)
            }
            if !store.hasOrganizerRole {
                Section("Your role") {
                    Button("Club leadership") { leadership = true }
                }.listRowBackground(theme.surface)
            }
            Section("Community") {
                LabeledContent("Students", value: String(store.members.filter { $0.effectiveKind() == .student }.count))
                LabeledContent("Alumni", value: String(store.members.filter { $0.effectiveKind() == .alumni }.count))
                if !store.isPreview || store.club.id == "menasa" {
                    ShareLink(item: store.inviteURL, subject: Text("Join " + store.club.name), message: Text("Meet us on CampuSync.")) {
                        Label("Invite a friend", systemImage: "person.badge.plus")
                    }.accessibilityIdentifier("share-club-invite")
                }
                if !store.isPreview {
                    ShareLink(item: store.inviteURL.appending(queryItems: [.init(name: "alumni", value: "1")]),
                              subject: Text("Join " + store.club.name),
                              message: Text("Request alumni membership in " + store.club.name + " on CampuSync.")) {
                        Label("Share alumni signup", systemImage: "graduationcap")
                    }
                }
            }.listRowBackground(theme.surface)
            Section {
                if store.isClubOwner {
                    Text("You own this club. Hand it to someone else in Club leadership before you leave.")
                        .font(.subheadline).foregroundStyle(theme.ink.opacity(0.76))
                } else {
                    Button(leaving ? "Leaving…" : "Leave " + store.club.name) { confirmingLeave = true }
                        .disabled(leaving)
                        .accessibilityIdentifier("leave-club")
                        .confirmationDialog("Leave \(store.club.name)?", isPresented: $confirmingLeave, titleVisibility: .visible) {
                            Button("Leave club", role: .destructive, action: leave)
                            Button("Cancel", role: .cancel) {}
                        } message: {
                            Text(store.isAlumniAccount
                                ? "Your RSVPs, votes and messages in this club are deleted, including direct messages. To come back, you ask an organizer again."
                                : "Your RSVPs, votes and messages in this club are deleted, including direct messages.")
                        }
                }
            }.listRowBackground(theme.surface)
        }
        .brandListBackground()
        .refreshable { await store.refresh() }
    }

    private func leave() {
        guard !leaving else { return }
        leaving = true
        let club = store.club
        Task {
            defer { leaving = false }
            do {
                try await store.leaveClub(club.id)
                onLeft()
            } catch is CancellationError { return }
            catch { store.notice = error.localizedDescription }
        }
    }
}

private struct ClubEventRow: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.brandTheme) private var theme
    let event: ClubEvent

    var body: some View {
        HStack(spacing: 12) {
            if !typeSize.isAccessibilitySize {
                EventDateTile(date: event.startsAt)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(event.title).font(.headline).foregroundStyle(theme.ink)
                Text(event.location).font(.subheadline).foregroundStyle(theme.ink.opacity(0.76))
                Text(event.startsAt.formatted(date: typeSize.isAccessibilitySize ? .abbreviated : .omitted, time: .shortened))
                    .font(.caption).foregroundStyle(theme.ink.opacity(0.76))
            }
        }
        .frame(minHeight: 44)
        .accessibilityElement(children: .combine)
    }
}

struct ClubBadge: View {
    let club: Club
    let side: CGFloat

    var body: some View {
        ZStack {
            if let bytes = club.logoData, let image = UIImage(data: bytes) {
                Color.white
                Image(uiImage: image).resizable().scaledToFit().padding(side * 0.08)
            } else {
                club.brandColor
                let words = club.name.split(whereSeparator: \.isWhitespace)
                Text(words.prefix(2).compactMap(\.first).map(String.init).joined().uppercased())
                    .font(BrandTypography.fixed(size: side * 0.42))
                    .foregroundStyle(BrandTheme.label(on: club.brandColor))
            }
        }
        .frame(width: side, height: side)
        .clipShape(.rect(cornerRadius: side * 0.24))
        .accessibilityHidden(true)
    }
}

struct ClubIdentity: View {
    @Environment(\.brandTheme) private var theme
    let club: Club

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            ClubBadge(club: club, side: 64)
            VStack(alignment: .leading, spacing: 4) {
                Text(club.name)
                    .font(BrandTypography.largeTitle)
                    .foregroundStyle(theme.ink)
                    .accessibilityAddTraits(.isHeader)
                if !club.fullName.isEmpty && club.name != club.fullName {
                    Text(club.fullName)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(22)
        .background(alignment: .topTrailing) {
            ZStack {
                ClubPattern(rotation: 0).stroke(club.brandColor.opacity(0.32), lineWidth: 1.3)
                ClubPattern(rotation: .pi / 4).stroke(club.secondaryBrandColor.opacity(0.55), lineWidth: 1.3)
            }
            .frame(width: 190, height: 120)
            .accessibilityHidden(true)
        }
        .background(theme.surface)
        .clipShape(RoundedRectangle(cornerRadius: 19))
    }
}

private struct ClubPattern: Shape {
    let rotation: Double

    func path(in rect: CGRect) -> Path {
        var result = Path()
        let spacing = rect.width / 3
        for row in -1...1 {
            for column in 0...3 {
                let center = CGPoint(x: CGFloat(column) * spacing + spacing / 2,
                                     y: CGFloat(row) * spacing + spacing / 3)
                for vertex in 0..<4 {
                    let angle = rotation + Double(vertex) * .pi / 2
                    let point = CGPoint(x: center.x + cos(angle) * spacing * 0.52,
                                        y: center.y + sin(angle) * spacing * 0.52)
                    if vertex == 0 { result.move(to: point) } else { result.addLine(to: point) }
                }
                result.closeSubpath()
            }
        }
        return result
    }
}

private struct ClubEditor: View {
    @Environment(\.brandTheme) private var theme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(ClubStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var draft: Club
    @State private var loadingImage = false
    @State private var saving = false
    @State private var needs = AccountNeeds<Place>()
    @FocusState private var typing: Place?

    private enum Place { case logo, name, fullName, admissions, about, rules }

    let club: Club
    init(club: Club) {
        self.club = club
        _draft = State(initialValue: club)
    }

    private var missing: [AccountNeed<Place>] {
        var needs: [AccountNeed<Place>] = []
        if loadingImage { needs.append(.init(.logo, "Your logo is still loading. Try again in a moment.", typing: nil)) }
        if draft.name.communityTrimmed.isEmpty { needs.append(.init(.name, "Add a short name first.", typing: .name)) }
        if draft.fullName.communityTrimmed.isEmpty { needs.append(.init(.fullName, "Add the club’s full name.", typing: .fullName)) }
        if (draft.rules?.communityTrimmed.unicodeScalars.count ?? 0) > 4000 {
            needs.append(.init(.rules, "Use 4,000 characters or fewer for community rules.", typing: .rules, isPressing: true))
        }
        return needs
    }

    var body: some View {
        let need = needs.shown(missing)
        NavigationStack {
            AccountPage(title: "Edit club", detail: "This is how " + club.name + " looks to everyone.",
                        reply: needs.failure.map { .problem($0) }, typing: typing, need: need,
                        attempt: needs.attempt, isBusy: saving) {
                VStack(alignment: .leading, spacing: 18) {
                    AccountLabeled(label: "", place: .logo, need: need) {
                        AdaptivePhotoRow {
                            ClubBadge(club: draft, side: 60)
                            CommunityPhotoPicker(label: "Choose logo", removalLabel: "Remove logo", data: $draft.logoData, isLoading: $loadingImage, preservesTransparency: true)
                        }
                        .accountCard()
                    }
                    AccountTextField(label: "Short name", text: $draft.name, place: .name, focus: $typing, prompt: "What people call it", need: need)
                        .textInputAutocapitalization(.words)
                    AccountTextField(label: "Full name", text: $draft.fullName, place: .fullName, focus: $typing,
                                     prompt: "The name on official papers", need: need, lines: 1...4)
                        .textInputAutocapitalization(.words)
                    AccountTextField(label: "About the club", text: $draft.about, place: .about, focus: $typing,
                                     prompt: "Describe your club", lines: 3...10)
                    AccountTextField(label: "Community rules", text: Binding(get: { draft.rules ?? "" }, set: { draft.rules = $0 }),
                                     place: .rules, focus: $typing, prompt: "What you ask of members", need: need, lines: 3...10)
                }
                .padding(.top, 20)
                AccountHeading("Admissions")
                Toggle("Accept new members", isOn: Binding(
                    get: { draft.admissionsOpen ?? true }, set: { draft.admissionsOpen = $0 }
                ))
                .accessibilityIdentifier("club-admissions")
                .accountShell()
                AccountNote("Closing admissions pauses new joins and alumni requests. You can still review requests already submitted.")
                AccountHeading("Club accents")
                VStack(spacing: 10) {
                    palettePicker("Primary color", hex: draft.accentHex, color: draft.brandColor) { draft.accentHex = $0 }
                    palettePicker("Secondary color", hex: draft.effectiveSecondaryHex, color: draft.secondaryBrandColor) { draft.secondaryHex = $0 }
                }
                AccountNote("The primary color highlights controls and links. The secondary color highlights dates and club artwork.")
                AccountHeading("Preview")
                ClubIdentity(club: draft)
            } actions: {
                AccountAction("Save", busyTitle: saving ? "Saving…" : nil, action: save)
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { DiscardingCancelButton(hasChanges: draft != club).disabled(saving) }
            }
            .keepsUnsavedChanges(draft != club, saving: saving)
            .onChange(of: draft) { needs.failure = nil }
        }
    }

    private func palettePicker(_ label: String, hex: String, color: Color,
                               setHex: @escaping (String) -> Void) -> some View {
        ColorPicker(selection: Binding(get: { color }, set: { selected in
            var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
            guard UIColor(selected).getRed(&red, green: &green, blue: &blue, alpha: &alpha) else { return }
            let rgb = [red, green, blue].map { Int((min(1, max(0, $0)) * 255).rounded()) }
            setHex(String(format: "#%02X%02X%02X", rgb[0], rgb[1], rgb[2]))
        }), supportsOpacity: false) {
            VStack(alignment: .leading, spacing: 3) {
                Text(label)
                Text(hex.uppercased()).font(.caption.monospaced()).foregroundStyle(theme.supportingInk(contrast))
            }
        }
        .accountShell()
    }

    private func save() {
        guard !saving else { return }
        if let need = needs.ask(missing) { typing = need.typing; return }
        typing = nil
        var update = draft
        if draft.admissionsOpen == club.admissionsOpen { update.admissionsOpen = nil }
        update.name = draft.name.communityTrimmed
        update.fullName = draft.fullName.communityTrimmed
        update.about = draft.about.communityTrimmed
        update.rules = draft.rules?.communityTrimmed
        saving = true
        Task {
            do {
                try await store.saveClub(update)
                dismiss()
            } catch { needs.failure = error.localizedDescription }
            saving = false
        }
    }
}

private extension View {
    func clubCardRow() -> some View {
        buttonStyle(.plain)
            .listRowInsets(EdgeInsets())
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
    }
}

struct ClubCover: View {
    let club: Club
    var body: some View {
        Rectangle().fill(club.brandColor.gradient)
            .overlay {
                if club.id == CommunityState.pilot.id {
                    Image("CampusWelcome").resizable().scaledToFill()
                } else {
                    LinearGradient(colors: [club.brandColor, club.secondaryBrandColor.opacity(0.75)],
                                   startPoint: .bottomLeading, endPoint: .topTrailing)
                    ClubPattern(rotation: .pi / 4).stroke(.white.opacity(0.27), lineWidth: 1.4)
                    ClubPattern(rotation: 0).stroke(.white.opacity(0.22), lineWidth: 1.4)
                    if club.id == SampleClubs.film.id {
                        Image(systemName: "film").font(.system(size: 98, weight: .light))
                            .rotationEffect(.degrees(-14)).foregroundStyle(.white.opacity(0.65))
                    }
                }
            }
            .clipped().allowsHitTesting(false).accessibilityHidden(true)
    }
}
