import SwiftUI

/// The last code request, so coming back to the same address picks up its countdown.
struct SentCode: Equatable {
    static let cooldown: TimeInterval = 60
    let address: String
    let date: Date

    func secondsLeft(at now: Date) -> Int { max(0, Int(ceil(Self.cooldown - now.timeIntervalSince(date)))) }
}

struct WelcomeView: View {
    @Environment(ClubStore.self) private var store
    @Environment(\.brandTheme) private var theme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .largeTitle) private var titleSize: CGFloat = 41
    let sampleInvitation: Bool
    var alumniInvitation = false
    var invitedClubName: String?

    @State private var email = ""
    @State private var problem: AccountMessage?
    /// The address the reply describes. It trails `email` until typing pauses.
    @State private var settledEmail = ""
    @State private var request: Task<Void, Never>?
    @State private var sent: SentCode?
    @State private var codeAddress: String?
    @State private var changingAddress = false
    @FocusState private var typing: Bool

    var body: some View {
        NavigationStack {
            GeometryReader { area in
                let columns = AccountLayout.usesColumns(in: area.size, typeSize: typeSize)
                HStack(spacing: 0) {
                    if columns {
                        CampusPhoto(verticalCrop: 0.5)
                            .padding(.leading, AccountLayout.margin).padding(.trailing, AccountLayout.margin / 2)
                            .padding(.top, max(AccountLayout.margin, area.safeAreaInsets.top + 4))
                            .padding(.bottom, AccountLayout.margin)
                            .frame(width: area.size.width / 2)
                            .ignoresSafeArea(.all, edges: .vertical)
                    }
                    form(in: area.size, columns: columns)
                }
            }
            .background(theme.canvas.ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(item: $codeAddress) { address in
                CodeEntryView(email: address, sent: $sent) {
                    changingAddress = true
                    codeAddress = nil
                }
                // Moving the keyboard to this screen during the pop leaves the button behind it.
                .onDisappear {
                    if changingAddress { typing = true }
                    changingAddress = false
                }
            }
        }
        .onChange(of: email) {
            // Editing the address means the code on its way there is no longer wanted.
            request?.cancel()
            request = nil
            withAnimation(replyAnimation) { problem = nil }
        }
        .task(id: email) {
            if !email.isEmpty {
                do { try await Task.sleep(for: .seconds(0.4)) } catch { return }
            }
            withAnimation(replyAnimation) { settledEmail = email }
        }
    }

    // MARK: Layout

    private func form(in size: CGSize, columns: Bool) -> some View {
        // With the keyboard up on a small iPhone there is only room for the title, the field and its reply.
        let tight = typing && size.height < 430
        let spacious = columns || size.width >= 600
        let actionsFollowText = spacious || typeSize.isAccessibilitySize
        return ScrollViewReader { scroll in
            GeometryReader { area in
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        if !tight {
                            AccountWordmark().frame(minHeight: 44).padding(.bottom, 5).transition(.opacity)
                        }
                        if !columns { photo }
                        title(size: tight ? titleSize * 34 / 41 : titleSize)
                            .padding(.bottom, 20)
                        field.id(Part.field)
                        AccountReply(message: reply).padding(.top, 8)
                        if actionsFollowText { actions.padding(.top, 20).padding(.bottom, 12) }
                    }
                    .frame(maxWidth: columns ? 440 : AccountLayout.columnWidth - 2 * AccountLayout.margin, alignment: .leading)
                    .frame(maxWidth: .infinity)
                    .frame(minHeight: area.size.height, alignment: spacious && !typing || columns ? .center : .top)
                    .padding(.horizontal, AccountLayout.margin)
                }
                .scrollBounceBehavior(typing ? .always : .basedOnSize)
                .scrollDismissesKeyboard(.interactively)
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if !actionsFollowText {
                    actions
                        .padding(.horizontal, AccountLayout.margin)
                        .padding(.top, 20).padding(.bottom, typing ? 4 : 12)
                        .background(theme.canvas)
                }
            }
            .onChange(of: typing) { _, typing in
                guard typing, typeSize.isAccessibilitySize else { return }
                // Large text pushes the button down. Bring as much of the form into view as fits under the field.
                withAnimation(focusAnimation) { scroll.scrollTo(Part.field, anchor: .top) }
            }
        }
        .animation(focusAnimation, value: typing)
    }

    private enum Part { case field }

    private var photo: some View {
        let isLarge = typeSize.isAccessibilitySize
        return CampusPhoto(verticalCrop: 0.4)
            .frame(minHeight: typing ? 0 : isLarge ? 120 : 160, maxHeight: typing ? 0 : isLarge ? 120 : 420)
            .opacity(typing ? 0 : 1)
            // The title's own leading brings the visible gap to 24.
            .padding(.bottom, typing ? 0 : 10)
    }

    private func title(size: CGFloat) -> some View {
        Text(title)
            .font(BrandTypography.fixed(size: min(size, 54)))
            .tracking(-0.9).displayLineHeight()
            .foregroundStyle(theme.ink)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityLabel(title.replacingOccurrences(of: "\n", with: " "))
            .accessibilityAddTraits(.isHeader)
    }

    private var field: some View {
        AccountField(isFocused: typing, onTap: { typing = true }) {
            TextField("Email address", text: $email,
                      prompt: Text("Your email").foregroundStyle(theme.placeholderInk(contrast)))
                .keyboardType(.emailAddress).textContentType(.emailAddress)
                .textInputAutocapitalization(.never).autocorrectionDisabled()
                .focused($typing).submitLabel(.go).onSubmit(send)
                .accessibilityLabel("Email address")
                .accessibilityHint(reply.text)
                .accessibilityIdentifier("account-email")
        }
    }

    private var actions: some View {
        VStack(alignment: .leading, spacing: 10) {
            AccountAction("Email me a code", busyTitle: request == nil ? nil : "Sending…", action: send)
                .accessibilityIdentifier("account-send-code")
            ZStack(alignment: .leading) {
                if let address {
                    AccountTextAction("I already have a code") {
                        guard request == nil else { return }
                        email = address
                        codeAddress = address
                    }
                    .transition(.opacity)
                } else {
                    Button { store.openSample() } label: {
                        HStack(spacing: 11) {
                            if !typeSize.isAccessibilitySize { SamplePortraits() }
                            Text(sampleInvitation ? "Open sample invitation" : "Explore the sample community")
                                .foregroundStyle(theme.ink)
                        }
                    }
                    .buttonStyle(AccountTextActionStyle())
                    .accessibilityIdentifier("explore-demo")
                    .accessibilityHint("Try events, messages, and organizer tools without signing in.")
                    .transition(.opacity)
                }
            }
            .animation(.easeOut(duration: 0.2), value: address == nil)
        }
    }

    // MARK: Copy

    private var title: String {
        guard let invitedClubName else { return "Find your\npeople at USC." }
        return alumniInvitation ? "Welcome back\nto \(invitedClubName)." : "Join \(invitedClubName)."
    }

    private var reply: AccountMessage {
        if let problem { return problem }
        if let address = Self.finished(settledEmail) {
            guard PilotAuth.isAlumniAddress(address) else {
                return .hint("That’s USC. You can join a club right away.", strong: "That’s USC.")
            }
            let organizers = invitedClubName.map { $0 + "’s organizers approve you first." } ?? "Each club’s organizers approve you first."
            return .hint("You’re coming in as an alum. \(organizers) Still a student? Use your @usc.edu email.",
                         strong: "You’re coming in as an alum.")
        }
        if alumniInvitation {
            let organizers = invitedClubName.map { $0 + "’s organizers approve" } ?? "The club’s organizers approve"
            return .hint("Use any email. \(organizers) you before you see members and events.")
        }
        return .hint("Students, use @usc.edu. Alumni, any email.", strong: "@usc.edu")
    }

    // MARK: Requesting

    private var address: String? { Self.finished(email) }

    /// A valid address, unless its domain could still become usc.edu. Otherwise `name@usc.ed` would
    /// briefly look like an alum's address.
    private static func finished(_ raw: String) -> String? {
        guard let address = PilotAuth.normalizedEmail(raw), let domain = address.split(separator: "@").last else { return nil }
        return domain != "usc.edu" && "usc.edu".hasPrefix(domain) ? nil : address
    }

    private var replyAnimation: Animation { AccountReply.animation(reduceMotion: reduceMotion) }
    private var focusAnimation: Animation { reduceMotion ? .easeInOut(duration: 0.2) : .smooth(duration: 0.35) }

    private func send() {
        guard request == nil else { return }
        guard let address else {
            typing = true
            let nothing = email.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            withAnimation(replyAnimation) {
                problem = .problem(nothing ? "Type your email first." : "That address looks unfinished.")
            }
            return
        }
        // The service refuses a second request within a minute. The first code is still good.
        if let sent, sent.address == address, sent.secondsLeft(at: .now) > 0 {
            codeAddress = address
            return
        }
        withAnimation(replyAnimation) { problem = nil }
        request = Task {
            do {
                try await store.requestCode(email: address)
                sent = SentCode(address: address, date: .now)
                guard !Task.isCancelled else { return }
                request = nil
                codeAddress = address
            } catch {
                guard !Task.isCancelled else { return }
                request = nil
                withAnimation(replyAnimation) { problem = .problem(error.localizedDescription) }
            }
        }
    }
}

/// The campus photo as an inset card. The crop keeps three whole faces in view.
private struct CampusPhoto: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var settled = false
    let verticalCrop: CGFloat

    var body: some View {
        GeometryReader { frame in
            let photo = CGSize(width: 1500, height: 1000)
            let scale = max(frame.size.width / photo.width, frame.size.height / photo.height)
            let width = photo.width * scale, height = photo.height * scale
            Image(decorative: "CampusWelcome").resizable()
                .frame(width: width, height: height)
                .offset(x: (frame.size.width - width) * 0.22, y: (frame.size.height - height) * verticalCrop)
                .frame(width: frame.size.width, height: frame.size.height, alignment: .topLeading)
                .scaleEffect(settled || reduceMotion ? 1 : 1.06)
        }
        .environment(\.layoutDirection, .leftToRight)
        .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
        .allowsHitTesting(false).accessibilityHidden(true)
        .onAppear { withAnimation(.easeOut(duration: 0.9)) { settled = true } }
    }
}

/// Three people you meet inside the sample community.
private struct SamplePortraits: View {
    @Environment(\.brandTheme) private var theme
    private static let people = ["demo-organizer", "demo-omar", "demo-lina"].compactMap { id in
        CommunityState.sample().members.first { $0.id == id }
    }

    var body: some View {
        HStack(spacing: -9) {
            ForEach(Self.people) { person in
                MemberPortrait(name: person.name, imageData: person.photoData, diameter: 32)
                    .background { Circle().fill(theme.canvas).padding(-2) }
            }
        }
        .accessibilityHidden(true)
    }
}
