import SwiftUI

struct EnrollmentView: View {
    @Environment(ClubStore.self) private var store
    @Environment(\.brandTheme) private var theme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var name = ""
    @State private var newClubName = ""
    @State private var creating = false
    @State private var term: GraduationTerm?
    @State private var yearText = ""
    @State private var standing: ClassStanding?
    @State private var choosingClub = false
    @State private var saving = false
    /// What the last tap found missing. The reply goes away once it is filled in.
    @State private var asked: Need?
    @State private var problem: String?
    @FocusState private var typing: Place?
    @AccessibilityFocusState private var titleFocused: Bool

    /// What can be typed in or scrolled to.
    private enum Place { case name, year, club, standing, reply }

    private enum Need: Equatable {
        case name, shorterName, graduation, yearInRange, pastGraduation, standing, club, clubName, shorterClubName

        var reply: String {
            switch self {
            case .name: return "Add your name first."
            case .shorterName: return "Use a name of up to 100 characters."
            case .graduation: return "Add your graduation term and year."
            case .yearInRange:
                let years = GraduationTerm.validYears
                return "Enter a year between \(String(years.lowerBound)) and \(String(years.upperBound))."
            case .pastGraduation:
                return "Alumni profiles need a graduation that has already passed. Still a student? Sign out and use your @usc.edu email."
            case .standing: return "Choose your class standing."
            case .club: return "Choose a club first."
            case .clubName: return "Name your club first."
            case .shorterClubName: return "Use a club name of up to 60 characters."
            }
        }
    }

    private var availableClubs: [ClubListing] {
        store.catalog.filter { !$0.joined && $0.canJoin }
    }

    private var year: Int? { yearText.count == 4 ? Int(yearText) : nil }

    private var memberKind: MemberKind? {
        guard let term, let year, GraduationTerm.validYears.contains(year) else { return nil }
        return term.kind(year: year)
    }

    private var needsStanding: Bool { memberKind == .student && !store.isAlumniAccount }

    private var profileNeeds: [Need] {
        var needs: [Need] = []
        if name.communityTrimmed.isEmpty { needs.append(.name) }
        if name.communityTrimmed.unicodeScalars.count > 100 { needs.append(.shorterName) }
        if let year, !GraduationTerm.validYears.contains(year) { needs.append(.yearInRange) }
        else if term == nil || year == nil { needs.append(.graduation) }
        if store.isAlumniAccount, memberKind == .student { needs.append(.pastGraduation) }
        if needsStanding, standing == nil { needs.append(.standing) }
        return needs
    }

    private var clubNeeds: [Need] {
        if creating {
            let title = newClubName.communityTrimmed
            return title.isEmpty ? [.clubName] : title.unicodeScalars.count > 60 ? [.shorterClubName] : []
        }
        return selectedClub == nil ? [.club] : []
    }

    private var selectedClub: ClubListing? {
        availableClubs.first { $0.id == store.enrollmentClubID }
    }

    var body: some View {
        NavigationStack {
            profile
                .navigationTitle("").navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        NonmemberAccountMenu { problem = $0 }.disabled(saving)
                    }
                }
                .navigationDestination(isPresented: $choosingClub) { clubSelection }
                .onAppear { prepare() }
        }
    }

    // MARK: Profile

    private var profile: some View {
        page(title: store.completingProfile ? "Finish your profile." : "Introduce yourself.",
             detail: store.isAlumniAccount ? "This is how organizers and clubmates will see you." : "This is how clubmates will see you.",
             reply: profileReply) {
            DirectoryPersonRow(member: draft, portraitDiameter: 54, placeholderName: "Your name")
                .frame(maxWidth: .infinity, alignment: .leading)
                // The row brings 4 pt of its own.
                .padding(.horizontal, 18).padding(.vertical, 12)
                .background(theme.surface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                .animation(changeAnimation, value: draft.effectiveKind())
                .accessibilityElement(children: .combine)
                .padding(.top, 20)
            AccountField(isFocused: typing == .name, onTap: { typing = .name }) {
                TextField("Your name", text: $name, prompt: prompt("Your name"))
                    .textContentType(.name).textInputAutocapitalization(.words).autocorrectionDisabled()
                    .submitLabel(.done).focused($typing, equals: .name)
                    .accessibilityIdentifier("onboarding-name")
            }
            .id(Place.name)
            .padding(.top, 20)
            Text(store.isAlumniAccount ? "When did you graduate?" : "When do you graduate?")
                .font(BrandTypography.title3).foregroundStyle(theme.ink)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
                .padding(.top, 26).padding(.bottom, 10)
            let pair = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(spacing: 10))
            pair {
                AccountMenuField(prompt: "Term", label: "Graduation term", selection: $term,
                                 options: GraduationTerm.allCases, title: \.title)
                    .accessibilityIdentifier("graduation-term-picker")
                AccountField(isFocused: typing == .year, onTap: { typing = .year }) {
                    TextField("Graduation year", text: $yearText, prompt: prompt("Year"))
                        .keyboardType(AccountLayout.digitKeyboard).focused($typing, equals: .year)
                        .accessibilityLabel("Graduation year").accessibilityIdentifier("graduation-year-input")
                }
                .id(Place.year)
            }
            if needsStanding {
                AccountMenuField(prompt: "Class standing", label: "Class standing", selection: $standing,
                                 options: ClassStanding.allCases, title: \.title)
                    .accessibilityIdentifier("standing-picker")
                    .id(Place.standing)
                    .padding(.top, 10)
                    .transition(reduceMotion ? .opacity : .move(edge: .top).combined(with: .opacity))
            }
        } action: {
            AccountAction(profileActionTitle, busyTitle: saving ? "Saving…" : nil, action: finishProfile)
                .accessibilityIdentifier("onboarding-continue")
        }
        .animation(changeAnimation, value: needsStanding)
        .onChange(of: yearText) { _, text in
            let digits = String(text.compactMap(\.wholeNumberValue).map(String.init).joined().prefix(4))
            if digits != text { yearText = digits }
        }
    }

    private var draft: Member {
        var member = store.completingProfile ? store.me : Member(id: "draft", name: "", kind: .student)
        member.name = name.communityTrimmed
        member.graduationTerm = memberKind == nil ? nil : term
        member.graduationYear = memberKind == nil ? nil : year
        member.classStanding = standing
        return member
    }

    private var profileActionTitle: String {
        if store.completingProfile { return "Save profile" }
        return store.isAlumniAccount ? "Find your clubs" : "Pick your first club"
    }

    private var profileReply: AccountMessage? {
        if let problem { return .problem(problem) }
        let needs = profileNeeds
        // These two can't be fixed by filling in more, so they don't wait for a tap.
        let shown = needs.first { $0 == asked } ?? needs.first { $0 == .yearInRange || $0 == .pastGraduation }
        return shown.map { .problem($0.reply) }
    }

    private func finishProfile() {
        problem = nil
        if let need = profileNeeds.first {
            asked = need
            switch need {
            case .name, .shorterName: typing = .name
            case .yearInRange: typing = .year
            case .graduation: typing = term != nil ? .year : nil
            default: typing = nil
            }
            return
        }
        asked = nil
        typing = nil
        if store.completingProfile || store.isAlumniAccount {
            submit()
        } else {
            if memberKind != .student { creating = false }
            else if availableClubs.isEmpty { creating = true }
            choosingClub = true
        }
    }

    // MARK: First club

    private var clubSelection: some View {
        page(title: "Pick your first club", detail: "Members of the club you join can see your profile.", reply: clubReply) {
            VStack(spacing: 10) {
                ForEach(availableClubs) { entry in
                    let chosen = !creating && entry.id == selectedClub?.id
                    Button {
                        store.enrollmentClubID = entry.id
                        withAnimation(changeAnimation) { creating = false }
                        typing = nil
                    } label: {
                        clubCard(name: entry.club.name, detail: entry.club.fullName, chosen: chosen) {
                            CommunityMark(logoData: entry.club.logoData, side: 42)
                        }
                    }
                    .buttonStyle(.plain)
                    .background(theme.surface, in: clubShape)
                    .overlay { choiceStroke(chosen) }
                    .accessibilityAddTraits(chosen ? .isSelected : [])
                }
                if memberKind == .student { newClub }
                else if availableClubs.isEmpty {
                    Text("There are no clubs accepting new members. Check back when admissions reopen.")
                        .foregroundStyle(theme.supportingInk(contrast))
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(.top, 20)
        } action: {
            AccountAction(creating ? "Create club" : selectedClub.map { "Join " + $0.club.name } ?? "Join club",
                          busyTitle: saving ? "Saving…" : nil) {
                problem = nil
                asked = clubNeeds.first
                if asked == .clubName || asked == .shorterClubName { typing = .club }
                if asked == nil { submit() }
            }
            .accessibilityIdentifier("onboarding-join")
        }
        .navigationTitle("").navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(saving)
        .onDisappear { asked = nil; problem = nil }
    }

    private var clubShape: RoundedRectangle { RoundedRectangle(cornerRadius: 22, style: .continuous) }

    private var newClub: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(changeAnimation) { creating = true }
                typing = .club
            } label: {
                clubCard(name: "Start a new club", detail: "", chosen: creating) {
                    Image(systemName: "plus").font(.title3.weight(.semibold)).foregroundStyle(theme.accent)
                        .frame(width: 42, height: 42)
                        .background(theme.wash, in: Circle())
                        .accessibilityHidden(true)
                }
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(creating ? .isSelected : [])
            if creating {
                AccountField(isFocused: typing == .club, onTap: { typing = .club }) {
                    TextField("Club name", text: $newClubName, prompt: prompt("Club name"))
                        .textInputAutocapitalization(.words).submitLabel(.done)
                        .focused($typing, equals: .club)
                }
                .id(Place.club)
                .padding([.horizontal, .bottom], 16)
                .transition(.opacity)
            }
        }
        .background(theme.surface, in: clubShape)
        .overlay { choiceStroke(creating) }
    }

    private func clubCard<Mark: View>(name: String, detail: String, chosen: Bool, @ViewBuilder mark: () -> Mark) -> some View {
        HStack(spacing: 12) {
            mark()
            VStack(alignment: .leading, spacing: 3) {
                Text(name).font(.headline).foregroundStyle(theme.ink)
                if !detail.isEmpty, detail != name {
                    Text(detail).font(.subheadline).foregroundStyle(theme.supportingInk(contrast))
                }
            }
            .multilineTextAlignment(.leading)
            Spacer(minLength: 0)
            if chosen {
                Image(systemName: "checkmark.circle.fill").font(.title3).foregroundStyle(theme.accent).accessibilityHidden(true)
            }
        }
        .padding(16)
        .contentShape(Rectangle())
    }

    private func choiceStroke(_ chosen: Bool) -> some View {
        clubShape.strokeBorder(chosen ? theme.accent : contrast == .increased ? theme.restingStroke(contrast) : .clear,
                               lineWidth: chosen ? 2 : 1)
            .allowsHitTesting(false)
    }

    private var clubReply: AccountMessage? {
        if let problem { return .problem(problem) }
        return clubNeeds.first { $0 == asked }.map { .problem($0.reply) }
    }

    // MARK: Shared page

    /// A leading column with its main button above the keyboard, or at its end when the text is very large.
    private func page<Content: View, Action: View>(title: String, detail: String, reply: AccountMessage?,
                                                   @ViewBuilder content: () -> Content,
                                                   @ViewBuilder action: () -> Action) -> some View {
        let content = content()
        let button = action()
        let scrollsButton = typeSize.isAccessibilitySize
        return ScrollViewReader { scroll in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Text(title)
                        .font(BrandTypography.largeTitle).tracking(-0.6).foregroundStyle(theme.ink)
                        .accessibilityAddTraits(.isHeader).accessibilityFocused($titleFocused)
                    Text(detail).foregroundStyle(theme.supportingInk(contrast)).padding(.top, 8)
                    content
                    AccountReply(message: reply).padding(.top, 10).id(Place.reply)
                        .animation(AccountReply.animation(reduceMotion: reduceMotion), value: reply)
                    if scrollsButton { button.padding(.top, 20) }
                }
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: AccountLayout.columnWidth - 2 * AccountLayout.margin, alignment: .leading)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, AccountLayout.margin).padding(.top, 10).padding(.bottom, 12)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollDismissesKeyboard(.interactively)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if !scrollsButton {
                    button
                        .frame(maxWidth: AccountLayout.columnWidth - 2 * AccountLayout.margin)
                        .frame(maxWidth: .infinity)
                        .padding(.horizontal, AccountLayout.margin)
                        .padding(.top, 8).padding(.bottom, typing == nil ? 12 : 4)
                        .background(theme.canvas)
                }
            }
            // Lets the layout settle first, and starts over when something else needs attention.
            .task(id: Attention(place: place(for: reply), reply: reply)) {
                do { try await Task.sleep(for: .seconds(0.4)) } catch { return }
                reveal(place(for: reply), in: scroll)
            }
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardDidShowNotification)) { _ in
                reveal(place(for: reply), in: scroll)
            }
        }
        .background(theme.canvas.ignoresSafeArea())
        .allowsHitTesting(!saving)
        .task {
            try? await Task.sleep(for: .seconds(0.6))
            titleFocused = true
        }
    }

    private struct Attention: Equatable { let place: Place?; let reply: AccountMessage? }

    /// What has to be on screen. Where the field and the reply can't both fit, the field wins.
    private func place(for reply: AccountMessage?) -> Place? {
        let cramped = typeSize.isAccessibilitySize || verticalSizeClass == .compact
        if cramped, let typing { return typing }
        if reply != nil { return .reply }
        // Finishing the year brings in the class standing right below it.
        return typing == .year && needsStanding && standing == nil ? .standing : typing
    }

    private func reveal(_ place: Place?, in scroll: ScrollViewProxy) {
        guard let place else { return }
        withAnimation(changeAnimation) { scroll.scrollTo(place) }
    }

    private func prompt(_ text: String) -> Text { Text(text).foregroundStyle(theme.placeholderInk(contrast)) }

    private var changeAnimation: Animation { reduceMotion ? .easeOut(duration: 0.15) : .spring(duration: 0.35, bounce: 0.15) }

    // MARK: Saving

    private func prepare() {
        if store.completingProfile, name.isEmpty {
            name = store.me.name
            term = store.me.graduationTerm
            yearText = store.me.graduationYear.map(String.init) ?? ""
            standing = store.me.classStanding
        }
        if !store.isAlumniAccount, !store.completingProfile, selectedClub == nil {
            if let first = availableClubs.first { store.enrollmentClubID = first.id }
            else { creating = true }
        }
    }

    private func submit() {
        guard !saving, profileNeeds.isEmpty, let term, let year else { return }
        saving = true
        problem = nil
        typing = nil
        let name = name.communityTrimmed
        let standing = memberKind == .student ? standing : nil
        Task {
            defer { saving = false }
            do {
                if store.isAlumniAccount && !store.completingProfile {
                    try await store.saveAlumniProfile(name: name, graduationTerm: term, graduationYear: year)
                } else if creating && !store.completingProfile {
                    try await store.createFirstClub(newClubName.communityTrimmed, name: name,
                        graduationTerm: term, graduationYear: year, classStanding: standing)
                } else {
                    try await store.join(name: name, graduationTerm: term, graduationYear: year, classStanding: standing)
                }
            } catch { problem = error.localizedDescription }
        }
    }
}
