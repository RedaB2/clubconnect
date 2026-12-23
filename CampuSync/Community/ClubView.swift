import SwiftUI

struct ActiveClubMenu: View {
    @Environment(ClubStore.self) private var store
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
                Text(store.club.name).lineLimit(1)
                Image(systemName: "chevron.down").font(.caption2)
            }.frame(maxWidth: 150)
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
                        CurrentClubView(onShowEvents: onShowEvents) { eventID in path.append(.event(club: id, event: eventID)) }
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
                    NavigationStack {
                        List {
                            Section { ClubIdentity(club: entry.club) }.listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
                            if !entry.club.about.isEmpty {
                                Section("About") { Text(entry.club.about) }.listRowBackground(BrandTheme(club: entry.club).surface)
                            }
                            Button("Join " + entry.club.name) {
                                perform {
                                    try await store.joinAdditionalClub(entry.id)
                                    joining = nil
                                    path = [.club(entry.id)]
                                }
                            }.disabled(busy).listRowBackground(BrandTheme(club: entry.club).surface)
                        }
                        .navigationTitle("Join club").navigationBarTitleDisplayMode(.inline)
                        .brandListBackground()
                        .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { joining = nil } } }
                    }
                    .brandScope(entry.club)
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

private struct CreateClubView: View {
    @Environment(\.brandTheme) private var theme
    @Environment(ClubStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var saving = false
    @State private var problem: String?
    var onCreated: () -> Void
    var body: some View {
        NavigationStack {
            Form {
                Section { TextField("Club name", text: $name).textInputAutocapitalization(.words) }
                footer: { Text("You’ll be the first organizer. You can set your club’s logo, colors, and description next.") }.listRowBackground(theme.surface)
                if let problem { Text(problem).foregroundStyle(.red).listRowBackground(theme.surface) }
            }
            .brandListBackground()
            .navigationTitle("Create a club")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() }.disabled(saving) }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Create") {
                        saving = true
                        Task {
                            defer { saving = false }
                            do { try await store.createClub(name: name.communityTrimmed); dismiss(); onCreated() }
                            catch { problem = error.localizedDescription }
                        }
                    }.disabled(saving || !(1...60).contains(name.communityTrimmed.count))
                }
            }
        }.interactiveDismissDisabled(saving)
    }
}

private struct CurrentClubView: View {
    @Environment(ClubStore.self) private var store
    @Environment(\.brandTheme) private var theme
    @State private var editing = false
    @State private var leadership = false
    @State private var creatingEvent = false
    @State private var reviewingApplications = false
    var onShowEvents: () -> Void
    var openEvent: (String) -> Void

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
        }
        .brandListBackground()
        .refreshable { await store.refresh() }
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
    @Environment(ClubStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var draft: Club
    @State private var loadingImage = false
    @State private var saving = false
    @State private var problem: String?

    let club: Club
    init(club: Club) {
        self.club = club
        _draft = State(initialValue: club)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Identity") {
                    AdaptivePhotoRow {
                        ClubBadge(club: draft, side: 60)
                        CommunityPhotoPicker(label: "Choose logo", removalLabel: "Remove logo", data: $draft.logoData, isLoading: $loadingImage, preservesTransparency: true)
                    }
                    .padding(.vertical, 4)
                    LabeledContent("Short name") {
                        TextField("Short name", text: $draft.name)
                            .multilineTextAlignment(.trailing)
                            .textInputAutocapitalization(.words)
                    }
                    TextField("Full name", text: $draft.fullName, axis: .vertical)
                        .textInputAutocapitalization(.words)
                }.listRowBackground(theme.surface)
                Section {
                    Toggle("Accept new members", isOn: Binding(
                        get: { draft.admissionsOpen ?? true }, set: { draft.admissionsOpen = $0 }
                    )).accessibilityIdentifier("club-admissions")
                } header: { Text("Admissions") } footer: {
                    Text("Closing admissions pauses new joins and alumni requests. You can still review requests already submitted.")
                }.listRowBackground(theme.surface)
                Section {
                    palettePicker("Primary color", hex: draft.accentHex, color: draft.brandColor) { draft.accentHex = $0 }
                    palettePicker("Secondary color", hex: draft.effectiveSecondaryHex, color: draft.secondaryBrandColor) { draft.secondaryHex = $0 }
                } header: { Text("Club accents") } footer: {
                    Text("The primary color highlights controls and links. The secondary color highlights dates and club artwork.")
                }.listRowBackground(theme.surface)
                Section("About the club") {
                    TextField("Describe your club", text: $draft.about, axis: .vertical)
                        .lineLimit(3...10)
                }.listRowBackground(theme.surface)
                Section("Community rules") {
                    TextField("Rules and regulations", text: Binding(
                        get: { draft.rules ?? "" }, set: { draft.rules = $0 }
                    ), axis: .vertical).lineLimit(3...10)
                }.listRowBackground(theme.surface)
                Section("Preview") {
                    ClubIdentity(club: draft)
                        .listRowInsets(EdgeInsets())
                }.listRowBackground(theme.surface)
            }
            .brandListBackground()
            .navigationTitle("Edit club")
            .navigationBarTitleDisplayMode(.inline)
            .disabled(saving)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { DiscardingCancelButton(hasChanges: draft != club).disabled(saving) }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }
                        .disabled(saving || loadingImage || draft.name.communityTrimmed.isEmpty || draft.fullName.communityTrimmed.isEmpty)
                }
            }
            .keepsUnsavedChanges(draft != club, saving: saving)
            .alert("Couldn’t save club", isPresented: Binding(
                get: { problem != nil }, set: { if !$0 { problem = nil } }
            )) { Button("OK") {} } message: { Text(problem ?? "") }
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
                Text(hex.uppercased()).font(.caption.monospaced()).foregroundStyle(.secondary)
            }
        }
    }

    private func save() {
        guard !saving else { return }
        var update = draft
        if draft.admissionsOpen == club.admissionsOpen { update.admissionsOpen = nil }
        update.name = draft.name.communityTrimmed
        update.fullName = draft.fullName.communityTrimmed
        update.about = draft.about.communityTrimmed
        update.rules = draft.rules?.communityTrimmed
        guard (update.rules?.unicodeScalars.count ?? 0) <= 4000 else {
            problem = "Use 4,000 characters or fewer for community rules."
            return
        }
        saving = true
        Task {
            do {
                try await store.saveClub(update)
                dismiss()
            } catch { problem = error.localizedDescription }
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
