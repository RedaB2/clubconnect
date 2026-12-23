import SwiftUI

struct MyProfileView: View {
    @Environment(ClubStore.self) private var store
    @Environment(\.brandTheme) private var theme
    @Environment(\.colorScheme) private var scheme
    @State private var editing = false
    @State private var showingMemberPass = false
    @State private var redeeming = false
    @State private var confirmingDeletion = false
    @State private var managingOwnership = false
    @State private var busy = false
    @State private var problem: String?

    var body: some View {
        NavigationStack {
            MemberProfile(member: store.me) {
                if !store.me.hasCompleteAcademicProfile() {
                    Button("Complete graduation details") { editing = true }
                }
                if !store.isPreview && !store.isAlumniAccount && store.me.effectiveKind() == .student && !store.isClubOwner && !store.hasOrganizerRole {
                    Button { redeeming = true } label: {
                        Label("Redeem organizer invitation", systemImage: "envelope.badge.person.crop")
                    }
                }
                Button {
                    perform { try await store.leaveSession() }
                } label: {
                    Label(store.isPreview ? (store.hasCampusSession ? "Return to my clubs" : "Leave sample community") : "Sign out", systemImage: "rectangle.portrait.and.arrow.right")
                }
                if !store.isPreview {
                    Button("Delete account", role: .destructive) {
                        perform {
                            try await store.reloadCatalog()
                            if store.catalog.contains(where: { $0.isOwner == true }) { managingOwnership = true }
                            else { confirmingDeletion = true }
                        }
                    }
                    .confirmationDialog("Permanently delete your account?", isPresented: $confirmingDeletion, titleVisibility: .visible) {
                        Button("Delete my account", role: .destructive) {
                            perform { try await store.deleteAccount() }
                        }
                        Button("Cancel", role: .cancel) {}
                    } message: {
                        Text("This permanently removes your CampuSync profile and event registrations.")
                    }
                }
            }
            .navigationTitle("Profile")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Member pass", systemImage: "qrcode") { showingMemberPass = true }
                        .accessibilityIdentifier("show-member-pass")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Edit") { editing = true }
                        .tint(scheme == .dark ? theme.ink : theme.accent)
                        .accessibilityLabel("Edit profile")
                }
            }
            .disabled(busy)
            .sheet(isPresented: $showingMemberPass) { MemberPassView() }
            .sheet(isPresented: $editing) { ProfileEditor(member: store.me) }
            .sheet(isPresented: $managingOwnership) { OwnedClubsBeforeDeletion() }
            .sheet(isPresented: $redeeming) { OrganizerInvitationView() }
            .alert("Couldn’t update account", isPresented: Binding(
                get: { problem != nil }, set: { if !$0 { problem = nil } }
            )) { Button("OK") {} } message: { Text(problem ?? "") }
        }
    }

    private func perform(_ action: @escaping @MainActor () async throws -> Void) {
        guard !busy else { return }
        busy = true
        Task {
            defer { busy = false }
            do { try await action() }
            catch { problem = error.localizedDescription }
        }
    }
}

private struct OwnedClubsBeforeDeletion: View {
    @Environment(ClubStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var selected: Club?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(store.catalog.filter { $0.isOwner == true }) { entry in
                        Button(entry.club.name) { selected = entry.club }
                    }
                } header: { Text("Clubs you own") } footer: {
                    Text("Before deleting your account, transfer each club to a current student and wait for them to accept. If you are the only member, you can close the club.")
                }
            }
            .navigationTitle("Club ownership")
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .sheet(item: $selected) { ClubLeadershipView(club: $0) }
        }
    }
}

private struct OrganizerInvitationView: View {
    @Environment(\.brandTheme) private var theme
    @Environment(ClubStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var code = ""
    @State private var submitting = false
    @State private var problem: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    SecureField("Invitation code", text: $code)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                } footer: {
                    Text("Use the one-time code provided by your club to manage events and club settings.")
                }.listRowBackground(theme.surface)
            }
            .brandListBackground()
            .navigationTitle("Organizer invitation")
            .navigationBarTitleDisplayMode(.inline)
            .interactiveDismissDisabled(submitting)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() }.disabled(submitting) }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Redeem") {
                        guard !submitting else { return }
                        submitting = true
                        Task {
                            defer { submitting = false }
                            do {
                                try await store.claimOrganizer(code.communityTrimmed)
                                dismiss()
                            } catch { problem = error.localizedDescription }
                        }
                    }
                    .disabled(submitting || code.communityTrimmed.isEmpty)
                }
            }
            .alert("Couldn’t redeem invitation", isPresented: Binding(
                get: { problem != nil }, set: { if !$0 { problem = nil } }
            )) { Button("OK") {} } message: { Text(problem ?? "") }
        }
    }
}

struct MemberProfile<Footer: View>: View {
    @Environment(ClubStore.self) private var store
    @Environment(\.brandTheme) private var theme
    let member: Member
    @ViewBuilder var footer: () -> Footer

    init(member: Member, @ViewBuilder footer: @escaping () -> Footer) {
        self.member = member
        self.footer = footer
    }

    var body: some View {
        GeometryReader { container in
            ScrollView {
                VStack(spacing: 0) {
                    if let data = member.photoData, let image = UIImage(data: data) {
                        ProfilePortrait(image: image, name: member.name, container: container)
                    } else {
                        MemberPortrait(name: member.name, imageData: nil, diameter: 100)
                            .padding(.top, 10).padding(.bottom, 14)
                    }
                    VStack(spacing: 20) {
                        identity
                        if member.id != store.me.id { footer() }
                        if !member.bio.isEmpty {
                            ProfileGroup("About") { Text(member.bio).textSelection(.enabled) }
                        }
                        if !member.topics.isEmpty {
                            ProfileGroup("Interests") {
                                ProfileTopics(topics: member.topics, shared: member.id == store.me.id ? [] : Set(store.me.topics))
                            }
                        }
                        ProfileCommunities(memberID: member.id)
                        if let graduation = member.graduationLabel {
                            ProfileGroup("Education") {
                                LabeledContent("Graduation", value: graduation)
                                if member.effectiveKind() == .student, let standing = member.classStanding {
                                    LabeledContent("Class standing", value: standing.title)
                                }
                            }
                        }
                        if !member.experience.isEmpty {
                            ProfileGroup("Experience") { Text(member.experience).textSelection(.enabled) }
                        }
                        if member.id == store.me.id { footer() }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.large)
                    .padding(.horizontal, 20).padding(.bottom, 24)
                    .frame(maxWidth: 680)
                }
                .frame(maxWidth: .infinity)
            }
            .coordinateSpace(name: "profile-scroll")
            .scrollBounceBehavior(.always)
            .scrollClipDisabled()
            .id(member.id)
        }
        .background(theme.canvas.ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
    }

    private var identity: some View {
        VStack(spacing: 5) {
            Text(member.name)
                .font(BrandTypography.largeTitle)
                .foregroundStyle(theme.ink)
                .accessibilityAddTraits(.isHeader)
            ForEach(member.boardTitles, id: \.self) { club in
                Label("E-board · " + club, systemImage: "person.2.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(theme.accent)
            }
            if !member.major.isEmpty {
                Text(member.major).font(.subheadline).foregroundStyle(theme.ink.opacity(0.82))
            }
            Text(member.effectiveKind()?.communityTitle ?? "Graduation term needed")
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 12).padding(.vertical, 5)
                .foregroundStyle(theme.accent)
                .background(theme.surface, in: Capsule())
        }
        .multilineTextAlignment(.center)
    }
}

extension MemberProfile where Footer == EmptyView {
    init(member: Member) { self.init(member: member) { EmptyView() } }
}

private struct ProfileGroup<Content: View>: View {
    @Environment(\.brandTheme) private var theme
    let title: LocalizedStringKey
    @ViewBuilder let content: () -> Content

    init(_ title: LocalizedStringKey, @ViewBuilder content: @escaping () -> Content) {
        self.title = title
        self.content = content
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(BrandTypography.title3).foregroundStyle(theme.ink)
                .accessibilityAddTraits(.isHeader)
            VStack(alignment: .leading, spacing: 14, content: content)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16).background(theme.surface, in: RoundedRectangle(cornerRadius: 20))
        }
    }
}

/// Other profiles expose the intersection of two memberships. A direct-message
/// profile can belong to a different club from the currently selected directory.
private struct ProfileCommunities: View {
    @Environment(ClubStore.self) private var store
    let memberID: String
    @State private var sharedIDs: Set<String>?
    @State private var failed = false

    private var mine: Bool { memberID == store.me.id }
    private var joined: [ClubListing] { store.catalog.filter(\.joined) }

    var body: some View {
        let communities = joined.filter { mine || sharedIDs?.contains($0.id) == true }
        VStack(spacing: 12) {
            if !communities.isEmpty {
                ProfileGroup(mine ? "My communities" : "Shared communities") {
                    ForEach(communities) { entry in
                        HStack(spacing: 12) {
                            ClubBadge(club: entry.club, side: 38).accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(entry.club.name).font(.headline)
                                if mine {
                                    Text(entry.role.title).font(.subheadline).foregroundStyle(.secondary)
                                }
                            }
                        }
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier("profile-community-" + entry.id)
                    }
                }
            }
            if failed {
                Button("Retry loading shared communities") { Task { await loadShared() } }
            } else if !mine && sharedIDs == nil {
                ProgressView("Loading shared communities…")
            }
        }
        .task(id: joined.map(\.id)) { await loadShared() }
    }

    private func loadShared() async {
        guard !mine else { return }
        if store.isPreview {
            sharedIDs = Set(joined.filter { entry in
                store.sampleMessageMembers(in: entry.id).contains { $0.id == memberID }
            }.map(\.id))
            return
        }
        do {
            let body = try JSONEncoder().encode(["person": memberID])
            let result = try await store.rpc("shared_communities", body: body)
            try Task.checkCancellation()
            sharedIDs = try JSONDecoder().decode(Set<String>.self, from: result)
            failed = false
        } catch {
            if !Task.isCancelled { failed = true }
        }
    }
}

struct ProfileEditor: View {
    @Environment(\.brandTheme) private var theme
    @Environment(ClubStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var draft: Member
    @State private var original: Member
    private let initialTopics: [ProfileInterest]
    @State private var interests: [ProfileInterest]
    @State private var loadingImage = false
    @State private var saving = false
    @State private var problem: String?

    init(member: Member) {
        _draft = State(initialValue: member)
        _original = State(initialValue: member)
        initialTopics = member.topics
        _interests = State(initialValue: initialTopics)
    }

    private var edited: Bool { draft != original || interests != initialTopics }
    private var nameTooLong: Bool { draft.name.communityTrimmed.unicodeScalars.count > 100 }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    AdaptivePhotoRow {
                        MemberPortrait(name: draft.name, imageData: draft.photoData, diameter: 72)
                        CommunityPhotoPicker(label: "Choose photo", removalLabel: "Remove photo", data: $draft.photoData, isLoading: $loadingImage)
                    }
                    .padding(.vertical, 5)
                }.listRowBackground(theme.surface)
                Section {
                    TextField("Name", text: $draft.name).textContentType(.name)
                    TextField("Major", text: $draft.major)
                    TextField("About you", text: $draft.bio, axis: .vertical)
                        .lineLimit(2...6)
                } header: { Text("Profile") } footer: {
                    if nameTooLong { Text("Use up to 100 characters for your name.").foregroundStyle(.red) }
                }.listRowBackground(theme.surface)
                Section {
                    NavigationLink {
                        InterestPicker(selection: $interests, hasOlderEntries: draft.interests.count != initialTopics.count)
                    } label: {
                        VStack(alignment: .leading, spacing: 5) {
                            Label("Interests", systemImage: "sparkles").font(.headline)
                            Text(interests.isEmpty ? "Find people with shared interests" : interests.map(\.rawValue).joined(separator: " · "))
                                .font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                    .accessibilityIdentifier("edit-interests")
                }.listRowBackground(theme.surface)
                GraduationFields(term: $draft.graduationTerm, year: $draft.graduationYear, standing: $draft.classStanding, alumniOnly: store.isAlumniAccount)
                if store.me.effectiveKind() == .student, draft.effectiveKind() == .alumni,
                   store.catalog.contains(where: { $0.isAdmin }) {
                    Section {
                        Text(store.catalog.contains { $0.isOwner == true }
                             ? "Saving this graduation term ends your admin access. You can still choose a successor for each club you own."
                             : "Saving this graduation term ends your club admin roles.")
                    }.listRowBackground(theme.surface)
                }
                Section("Experience") {
                    TextField("What you’ve worked on", text: $draft.experience, axis: .vertical)
                        .lineLimit(3...8)
                }.listRowBackground(theme.surface)
            }
            .brandListBackground()
            .navigationTitle("Edit profile")
            .navigationBarTitleDisplayMode(.inline)
            .disabled(saving)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { DiscardingCancelButton(hasChanges: edited).disabled(saving) }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }
                        .disabled(saving || loadingImage || draft.name.communityTrimmed.isEmpty || nameTooLong ||
                                  (interests != initialTopics && interests.count > ProfileInterest.limit) ||
                                  !draft.hasCompleteAcademicProfile() || (store.isAlumniAccount && draft.effectiveKind() != .alumni) || !GraduationTerm.validYears.contains(draft.graduationYear ?? 0))
                }
            }
            .keepsUnsavedChanges(edited, saving: saving)
            .alert("Couldn’t save profile", isPresented: Binding(
                get: { problem != nil }, set: { if !$0 { problem = nil } }
            )) { Button("OK") {} } message: { Text(problem ?? "") }
        }
    }

    private func save() {
        guard !saving, let kind = draft.effectiveKind(), draft.hasCompleteAcademicProfile(),
              !store.isAlumniAccount || kind == .alumni,
              GraduationTerm.validYears.contains(draft.graduationYear ?? 0) else { return }
        var update = draft
        update.kind = kind
        if kind == .alumni { update.classStanding = nil }
        update.name = draft.name.communityTrimmed
        update.major = draft.major.communityTrimmed
        update.bio = draft.bio.communityTrimmed
        update.experience = draft.experience.communityTrimmed
        if interests != initialTopics { update.interests = interests.map(\.rawValue) }
        saving = true
        Task {
            do {
                if store.phase == .alumniClubs {
                    try await store.saveAlumniProfile(update)
                } else {
                    try await store.saveProfile(update)
                }
                dismiss()
            } catch { problem = error.localizedDescription }
            saving = false
        }
    }
}

struct GraduationFields: View {
    @Environment(\.brandTheme) private var theme
    @Binding var term: GraduationTerm?
    @Binding var year: Int?
    @Binding var standing: ClassStanding?
    var alumniOnly = false

    private var kind: MemberKind? {
        guard let term, let year, GraduationTerm.validYears.contains(year) else { return nil }
        return term.kind(year: year)
    }

    var body: some View {
        Section {
            Picker("Graduation term", selection: $term) {
                Text("Choose term").tag(nil as GraduationTerm?)
                ForEach(GraduationTerm.allCases, id: \.self) { term in
                    Text(term.title).tag(Optional(term))
                }
            }
            LabeledContent("Graduation year") {
                TextField("YYYY", value: $year, format: .number.grouping(.never))
                    .keyboardType(.numberPad)
                    .multilineTextAlignment(.trailing)
                    .accessibilityLabel("Graduation year")
                    .accessibilityIdentifier("graduation-year-input")
            }
            if let kind {
                LabeledContent("Membership", value: kind.communityTitle)
                if kind == .student && !alumniOnly {
                    Picker("Class standing", selection: $standing) {
                        Text("Choose standing").tag(nil as ClassStanding?)
                        ForEach(ClassStanding.allCases, id: \.self) { standing in
                            Text(standing.title).tag(Optional(standing))
                        }
                    }
                }
            }
        } header: {
            Text("Graduation")
        } footer: {
            if let year, !GraduationTerm.validYears.contains(year) {
                Text("Enter a year from \(GraduationTerm.validYears.lowerBound.formatted(.number.grouping(.never))) through \(GraduationTerm.validYears.upperBound.formatted(.number.grouping(.never))).")
            } else if alumniOnly {
                Text("Choose a graduation term that has already ended.")
            } else {
                Text(GraduationTerm.cutoffDescription)
            }
        }.listRowBackground(theme.surface)
    }
}
