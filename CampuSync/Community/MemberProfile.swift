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
    @State private var showingBlocked = false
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
                Button { showingBlocked = true } label: { Label("Blocked people", systemImage: "hand.raised") }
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
            .sheet(isPresented: $showingBlocked) { BlockedPeopleView() }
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
    @State private var problem: String?

    var body: some View {
        let owned = store.catalog.filter { $0.isOwner == true }
        NavigationStack {
            AccountPage(title: owned.isEmpty ? "Nothing left to hand over." : "Hand over your \(owned.count == 1 ? "club" : "clubs") first.",
                        detail: owned.isEmpty ? "No club depends on you now. You can delete your account from Profile."
                            : "Your account can’t be deleted while you own a club.",
                        navigationTitle: "Club ownership", reply: problem.map { .problem($0) }) {
                if !owned.isEmpty {
                    AccountHeading("Clubs you own")
                    VStack(spacing: 10) {
                        ForEach(owned) { entry in
                            Button { selected = entry.club } label: {
                                AccountClubCard(club: entry.club, detail: nextStep(for: entry)) { DisclosureMark() }
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(entry.club.name).accessibilityValue(nextStep(for: entry))
                        }
                    }
                    AccountHeading("What to do")
                    VStack(alignment: .leading, spacing: 14) {
                        NumberedStep(1, owned.count == 1 ? "Open the club above." : "Open each club above.")
                        NumberedStep(2, "Choose a current student to take over. If you’re the only member, you can close the club instead.")
                        NumberedStep(3, "Once they accept, come back and delete your account.")
                    }
                    .accountCard()
                }
            } actions: {}
            .refreshable {
                do { try await store.reloadCatalog(); problem = nil }
                catch is CancellationError {}
                catch { problem = error.localizedDescription }
            }
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .sheet(item: $selected) { ClubLeadershipView(club: $0) }
        }
        // It concerns several clubs, so none of them lends it a color.
        .brandScope()
    }

    private func nextStep(for entry: ClubListing) -> String {
        if entry.outgoingOwnership == true { return "Waiting for your successor to accept" }
        return entry.memberCount == 1 ? "You’re the only member" : "Choose a successor"
    }
}

private struct DisclosureMark: View {
    @Environment(\.brandTheme) private var theme

    var body: some View {
        Image(systemName: "chevron.forward").font(.footnote.weight(.semibold)).foregroundStyle(theme.accent)
            .accessibilityHidden(true)
    }
}

private struct NumberedStep: View {
    @Environment(\.brandTheme) private var theme
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .body) private var side: CGFloat = 28
    let number: Int
    let text: String

    init(_ number: Int, _ text: String) {
        self.number = number
        self.text = text
    }

    var body: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 12))
        layout {
            Text(number, format: .number).font(.subheadline.weight(.semibold)).foregroundStyle(theme.accent)
                .frame(width: side, height: side).background(theme.wash, in: Circle())
            Text(text).fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
}

private struct OrganizerInvitationView: View {
    @Environment(ClubStore.self) private var store
    @Environment(\.brandTheme) private var theme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.dismiss) private var dismiss
    @State private var code = ""
    @State private var submitting = false
    @State private var needs = AccountNeeds<Place>()
    @FocusState private var typing: Place?

    private enum Place { case code }

    private var missing: [AccountNeed<Place>] {
        code.communityTrimmed.isEmpty ? [.init(.code, "Enter your invitation code first.", typing: .code)] : []
    }

    var body: some View {
        let need = needs.shown(missing)
        NavigationStack {
            AccountPage(title: "Organizer invitation",
                        detail: "Use the one-time code your club gave you to manage its events and settings.",
                        reply: needs.failure.map { .problem($0) }, typing: typing, need: need,
                        attempt: needs.attempt, isBusy: submitting) {
                AccountLabeled(label: "Invitation code", place: .code, need: need) {
                    AccountField(isFocused: typing == .code, onTap: { typing = .code }) {
                        SecureField("Invitation code", text: $code, prompt: Text("One-time code").foregroundStyle(theme.placeholderInk(contrast)))
                            .textInputAutocapitalization(.never).autocorrectionDisabled()
                            .submitLabel(.go).onSubmit(redeem).focused($typing, equals: .code)
                            .accessibilityLabel("Invitation code").accessibilityHint(need?.request ?? "")
                    }
                }
                .padding(.top, 24)
            } actions: {
                AccountAction("Redeem", busyTitle: submitting ? "Redeeming…" : nil, action: redeem)
            }
            .interactiveDismissDisabled(submitting)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() }.disabled(submitting) }
            }
            .onChange(of: code) { needs.failure = nil }
        }
    }

    private func redeem() {
        guard !submitting else { return }
        if let need = needs.ask(missing) { typing = need.typing; return }
        submitting = true
        typing = nil
        Task {
            defer { submitting = false }
            do {
                try await store.claimOrganizer(code.communityTrimmed)
                dismiss()
            } catch { needs.failure = error.localizedDescription }
        }
    }
}

struct MemberProfile<Footer: View>: View {
    @Environment(ClubStore.self) private var store
    @Environment(\.brandTheme) private var theme
    let member: Member
    /// The club that both people belong to, which isn't always the open one. Nil for the open one.
    let club: Club?
    @ViewBuilder var footer: () -> Footer

    init(member: Member, club: Club? = nil, @ViewBuilder footer: @escaping () -> Footer) {
        self.member = member
        self.club = club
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
                        if member.id != store.me.id {
                            if store.isBlocked(member.id) { BlockedNotice(member: member) } else { footer() }
                        }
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
                        else { ProfileActions(member: member, club: club ?? store.club) }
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
    init(member: Member, club: Club? = nil) { self.init(member: member, club: club) { EmptyView() } }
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
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(ClubStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var draft: Member
    @State private var original: Member
    private let initialTopics: [ProfileInterest]
    @State private var interests: [ProfileInterest]
    @State private var loadingImage = false
    @State private var saving = false
    @State private var needs = AccountNeeds<Place>()
    @FocusState private var typing: Place?

    fileprivate enum Place { case photo, name, major, bio, interests, graduation, year, standing, experience }

    init(member: Member) {
        _draft = State(initialValue: member)
        _original = State(initialValue: member)
        initialTopics = member.topics
        _interests = State(initialValue: initialTopics)
    }

    private var edited: Bool { draft != original || interests != initialTopics }

    private var missing: [AccountNeed<Place>] {
        var needs: [AccountNeed<Place>] = []
        let name = draft.name.communityTrimmed
        if loadingImage { needs.append(.init(.photo, "Your photo is still loading. Try again in a moment.", typing: nil)) }
        if name.isEmpty { needs.append(.init(.name, "Add your name first.", typing: .name)) }
        if name.unicodeScalars.count > 100 {
            needs.append(.init(.name, "Use a name of up to 100 characters.", typing: .name, isPressing: true))
        }
        if interests != initialTopics, interests.count > ProfileInterest.limit {
            needs.append(.init(.interests, "Choose up to \(ProfileInterest.limit) interests.", typing: nil))
        }
        let years = GraduationTerm.validYears
        if let year = draft.graduationYear, !years.contains(year) {
            needs.append(.init(.graduation, "Enter a year between \(String(years.lowerBound)) and \(String(years.upperBound)).", typing: .year, isPressing: true))
        } else if draft.graduationTerm == nil || draft.graduationYear == nil {
            needs.append(.init(.graduation, "Add your graduation term and year.", typing: draft.graduationTerm == nil ? nil : .year))
        } else if store.isAlumniAccount, draft.effectiveKind() != .alumni {
            needs.append(.init(.graduation, "Alumni profiles need a graduation that has already passed.", typing: nil, isPressing: true))
        } else if !draft.hasCompleteAcademicProfile() {
            needs.append(.init(.standing, "Choose your class standing.", typing: nil))
        }
        return needs
    }

    var body: some View {
        let need = needs.shown(missing)
        NavigationStack {
            AccountPage(title: "Edit profile", detail: "Members of your clubs see this.",
                        reply: needs.failure.map { .problem($0) }, typing: typing, need: need,
                        attempt: needs.attempt, isBusy: saving) {
                VStack(alignment: .leading, spacing: 18) {
                    AccountLabeled(label: "", place: .photo, need: need) {
                        AdaptivePhotoRow {
                            MemberPortrait(name: draft.name, imageData: draft.photoData, diameter: 72)
                            CommunityPhotoPicker(label: "Choose photo", removalLabel: "Remove photo", data: $draft.photoData, isLoading: $loadingImage)
                        }
                        .accountCard()
                    }
                    AccountTextField(label: "Name", text: $draft.name, place: .name, focus: $typing, prompt: "Your name", need: need)
                        .textContentType(.name).textInputAutocapitalization(.words)
                    AccountTextField(label: "Major", text: $draft.major, place: .major, focus: $typing, prompt: "What you study or studied")
                    AccountTextField(label: "About you", text: $draft.bio, place: .bio, focus: $typing,
                                     prompt: "A line or two for clubmates", lines: 2...6)
                    interestsField(need)
                }
                .padding(.top, 20)
                GraduationFields(term: $draft.graduationTerm, year: $draft.graduationYear, standing: $draft.classStanding,
                                 alumniOnly: store.isAlumniAccount, focus: $typing, need: need)
                if store.me.effectiveKind() == .student, draft.effectiveKind() == .alumni,
                   store.catalog.contains(where: { $0.isAdmin }) {
                    AccountReply(message: .hint(store.catalog.contains { $0.isOwner == true }
                        ? "Saving this graduation term ends your admin access. You can still choose a successor for each club you own."
                        : "Saving this graduation term ends your club admin roles."))
                        .padding(.top, 10)
                }
                AccountTextField(label: "Experience", text: $draft.experience, place: .experience, focus: $typing,
                                 prompt: "What you’ve worked on", lines: 3...8)
                    .padding(.top, 26)
            } actions: {
                AccountAction("Save", busyTitle: saving ? "Saving…" : nil, action: save)
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { DiscardingCancelButton(hasChanges: edited).disabled(saving) }
            }
            .keepsUnsavedChanges(edited, saving: saving)
            .onChange(of: draft) { needs.failure = nil }
            .onChange(of: interests) { needs.failure = nil }
        }
    }

    private func interestsField(_ need: AccountNeed<Place>?) -> some View {
        let chosen = interests.map(\.rawValue).joined(separator: " · ")
        return AccountLabeled(label: "Interests", place: .interests, need: need) {
            NavigationLink {
                InterestPicker(selection: $interests, hasOlderEntries: draft.interests.count != initialTopics.count)
            } label: {
                HStack(spacing: 8) {
                    Text(chosen.isEmpty ? "Find people who share them" : chosen)
                        .foregroundStyle(chosen.isEmpty ? theme.placeholderInk(contrast) : theme.ink)
                        .multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.forward").font(.footnote.weight(.semibold)).foregroundStyle(theme.accent)
                }
                .accountShell()
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Interests").accessibilityValue(chosen.isEmpty ? "None chosen" : chosen)
            .accessibilityIdentifier("edit-interests")
        }
    }

    private func save() {
        guard !saving else { return }
        if let need = needs.ask(missing) { typing = need.typing; return }
        guard let kind = draft.effectiveKind() else { return }
        typing = nil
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
            } catch { needs.failure = error.localizedDescription }
            saving = false
        }
    }
}

private struct GraduationFields: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Binding var term: GraduationTerm?
    @Binding var year: Int?
    @Binding var standing: ClassStanding?
    let alumniOnly: Bool
    let focus: FocusState<ProfileEditor.Place?>.Binding
    let need: AccountNeed<ProfileEditor.Place>?
    @State private var yearText = ""

    private var kind: MemberKind? {
        guard let term, let year, GraduationTerm.validYears.contains(year) else { return nil }
        return term.kind(year: year)
    }

    private var note: String {
        if alumniOnly { return "Choose a graduation term that has already ended." }
        let now = kind.map { $0 == .student ? "Clubmates see you as a student. " : "Clubmates see you as an alum. " } ?? ""
        return now + GraduationTerm.cutoffDescription
    }

    var body: some View {
        let needsStanding = kind == .student && !alumniOnly
        VStack(alignment: .leading, spacing: 0) {
            AccountHeading("Graduation")
            AccountLabeled(label: "", place: .graduation, need: need) {
                let pair = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 18)) : AnyLayout(HStackLayout(alignment: .bottom, spacing: 10))
                pair {
                    AccountLabeled(label: "Graduation term", place: "term") {
                        AccountMenuField(prompt: "Term", label: "Graduation term", selection: $term,
                                         options: GraduationTerm.allCases, title: \.title)
                    }
                    AccountTextField(label: "Graduation year", text: $yearText, place: .year, focus: focus, prompt: "Year",
                                     identifier: "graduation-year-input")
                        .keyboardType(AccountLayout.digitKeyboard)
                }
            }
            if needsStanding {
                AccountLabeled(label: "Class standing", place: .standing, need: need) {
                    AccountMenuField(prompt: "Class standing", label: "Class standing", selection: $standing,
                                     options: ClassStanding.allCases, title: \.title)
                }
                .padding(.top, 18)
                .transition(reduceMotion ? .opacity : .move(edge: .top).combined(with: .opacity))
            }
            AccountNote(note)
        }
        .animation(AccountLayout.change(reduceMotion: reduceMotion), value: needsStanding)
        .onAppear { if yearText.isEmpty { yearText = year.map(String.init) ?? "" } }
        .onChange(of: yearText) { _, text in
            let digits = String(text.compactMap(\.wholeNumberValue).map(String.init).joined().prefix(8))
            if digits != text { yearText = digits }
            // A year that is too long is out of range. Cutting it to four digits would save a different one.
            year = digits.count >= 4 ? Int(digits) : nil
        }
    }
}
