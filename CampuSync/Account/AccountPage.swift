import SwiftUI

/// A form in the sign-in style. A leading column with its main button above the keyboard,
/// or at its end when the text is very large or an iPhone is on its side. See design/forms.md.
struct AccountPage<Place: Hashable, Content: View, Actions: View>: View {
    @Environment(\.brandTheme) private var theme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.refresh) private var refresh
    @AccessibilityFocusState private var titleFocused: Bool
    @State private var hasOpened = false

    let title: String
    let detail: String
    /// Read out by the back button of the next screen. Never drawn, because the page shows its own title.
    let navigationTitle: String
    /// What concerns the whole page, shown at its end. A field's own reply sits under the field.
    let reply: AccountMessage?
    let typing: Place?
    /// What the last tap found missing, or what typing just revealed.
    let needs: Place?
    /// The field that answers it. Someone typing anywhere else keeps their own field in view.
    let answer: Place?
    /// Counts taps on the main button, so a second tap scrolls back to the same reply.
    let attempt: Int
    let isBusy: Bool
    let showsActions: Bool
    let content: Content
    let actions: Actions

    init(title: String, detail: String = "", navigationTitle: String? = nil, reply: AccountMessage? = nil,
         typing: Place?, need: AccountNeed<Place>? = nil, needs: Place? = nil, attempt: Int = 0, isBusy: Bool = false, showsActions: Bool = true,
         @ViewBuilder content: () -> Content, @ViewBuilder actions: () -> Actions) {
        self.title = title
        self.detail = detail
        self.navigationTitle = navigationTitle ?? title
        self.reply = reply
        self.typing = typing
        self.needs = need?.place ?? needs
        self.answer = need == nil ? typing : need?.typing
        self.attempt = attempt
        self.isBusy = isBusy
        self.showsActions = showsActions && Actions.self != EmptyView.self
        self.content = content()
        self.actions = actions()
    }

    var body: some View {
        // Above the keyboard, a pinned button would leave no room for the field itself.
        let scrollsActions = typeSize.isAccessibilitySize || verticalSizeClass == .compact
        // An iPad sheet has no home indicator below its button to keep it off the edge.
        let isPad = UIDevice.current.userInterfaceIdiom == .pad
        ScrollViewReader { scroll in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    AccountPageTitle(text: title).accessibilityFocused($titleFocused)
                    if !detail.isEmpty {
                        Text(detail).foregroundStyle(theme.supportingInk(contrast)).padding(.top, 8)
                    }
                    content.disabled(isBusy)
                    AccountReply(message: reply).padding(.top, 10).id(End.reply)
                        .animation(AccountReply.animation(reduceMotion: reduceMotion), value: reply)
                    if scrollsActions, showsActions { actions.padding(.top, 20) }
                }
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: AccountLayout.columnWidth - 2 * AccountLayout.margin, alignment: .leading)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, AccountLayout.margin).padding(.top, 10).padding(.bottom, showsActions && !scrollsActions ? 12 : 28)
            }
            // Pulling to refresh needs a bounce, even on a short page.
            .scrollBounceBehavior(refresh == nil ? .basedOnSize : .always)
            .scrollDismissesKeyboard(.interactively)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if !scrollsActions, showsActions {
                    actions
                        .frame(maxWidth: AccountLayout.columnWidth - 2 * AccountLayout.margin)
                        .frame(maxWidth: .infinity)
                        .padding(.horizontal, AccountLayout.margin)
                        .padding(.top, 8).padding(.bottom, isPad ? 20 : typing == nil ? 12 : 4)
                        .background(theme.canvas)
                }
            }
            // Lets the layout settle first, and starts over when something else needs attention.
            .task(id: Attention(typing: typing, needs: needs, reply: reply, attempt: attempt)) {
                do { try await Task.sleep(for: .seconds(0.4)) } catch { return }
                reveal(in: scroll)
            }
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardDidShowNotification)) { _ in
                reveal(in: scroll)
            }
        }
        .background(theme.canvas.ignoresSafeArea())
        .allowsHitTesting(!isBusy)
        .navigationTitle(navigationTitle).navigationBarTitleDisplayMode(.inline)
        // Solid, so a scrolled form doesn't show through Cancel.
        .toolbarBackground(theme.canvas, for: .navigationBar).toolbarBackground(.visible, for: .navigationBar)
        .toolbar { ToolbarItem(placement: .principal) { Color.clear.frame(width: 1, height: 1).accessibilityHidden(true) } }
        .task {
            // Coming back from a pushed screen, VoiceOver returns to where the person was.
            guard !hasOpened else { return }
            do { try await Task.sleep(for: .seconds(0.6)) } catch { return }
            hasOpened = true
            titleFocused = true
        }
    }

    private enum End { case reply }

    private struct Attention: Equatable { let typing: Place?; let needs: Place?; let reply: AccountMessage?; let attempt: Int }

    /// Where the field and its reply can't both fit, the field wins.
    private func reveal(in scroll: ScrollViewProxy) {
        withAnimation(AccountLayout.change(reduceMotion: reduceMotion)) {
            if let typing, typeSize.isAccessibilitySize || verticalSizeClass == .compact {
                // Near the top there is still room for what is needed under it.
                scroll.scrollTo(AccountFieldID(place: typing), anchor: needs != nil ? UnitPoint(x: 0.5, y: 0.2) : nil)
            }
            // A form that counts attempts stops typing before it saves, so its reply came first.
            else if reply != nil, typing == nil || attempt == 0 { scroll.scrollTo(End.reply) }
            else if let needs, typing == nil || typing == answer || typing == needs { scroll.scrollTo(needs) }
            else if let typing { scroll.scrollTo(AccountFieldID(place: typing)) }
        }
    }
}

/// Very large text can make one word wider than the column. The title then shrinks until its longest word fits,
/// because the system would break the word in two.
private struct AccountPageTitle: View {
    @Environment(\.brandTheme) private var theme
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .largeTitle) private var size: CGFloat = 34
    let text: String

    var body: some View {
        Group {
            if typeSize.isAccessibilitySize {
                ViewThatFits(in: .horizontal) {
                    sized(1)
                    sized(0.85)
                    sized(0.7)
                }
                .accessibilityElement(children: .ignore).accessibilityLabel(text).accessibilityAddTraits(.isStaticText)
            } else {
                Text(text).font(BrandTypography.largeTitle)
            }
        }
        .tracking(-0.6).foregroundStyle(theme.ink)
        .accessibilityAddTraits(.isHeader)
    }

    private func sized(_ scale: CGFloat) -> some View {
        let words: [Substring] = text.split(whereSeparator: \.isWhitespace)
        let longest = String(words.max { $0.count < $1.count } ?? "")
        return ZStack(alignment: .topLeading) {
            Text(longest).fixedSize().hidden()
            Text(text).fixedSize(horizontal: false, vertical: true)
                .frame(minWidth: 0, idealWidth: 0, maxWidth: .infinity, alignment: .leading)
        }
        .font(BrandTypography.fixed(size: size * scale))
    }
}

extension AccountPage where Place == Never {
    /// A page without fields.
    init(title: String, detail: String = "", navigationTitle: String? = nil, reply: AccountMessage? = nil, isBusy: Bool = false,
         @ViewBuilder content: () -> Content, @ViewBuilder actions: () -> Actions) {
        self.init(title: title, detail: detail, navigationTitle: navigationTitle, reply: reply, typing: nil, isBusy: isBusy,
                  content: content, actions: actions)
    }
}

/// Finds the field itself, without its label and reply.
struct AccountFieldID<Place: Hashable>: Hashable { let place: Place }

extension AccountLayout {
    static func change(reduceMotion: Bool) -> Animation {
        reduceMotion ? .easeOut(duration: 0.15) : .spring(duration: 0.35, bounce: 0.15)
    }
}

// MARK: What a form still needs

struct AccountNeed<Place: Hashable>: Equatable {
    /// Where the reply appears.
    let place: Place
    let request: String
    /// The field to focus. Nil for a menu, photo or date, which the keyboard can't fill in.
    let typing: Place?
    /// Filling in more can't fix it, so it doesn't wait for a tap on the main button.
    let isPressing: Bool

    init(_ place: Place, _ request: String, typing: Place?, isPressing: Bool = false) {
        self.place = place
        self.request = request
        self.typing = typing
        self.isPressing = isPressing
    }
}

/// Decides which one of a form's needs is asked for, and remembers why the last attempt failed.
struct AccountNeeds<Place: Hashable> {
    private(set) var asked: AccountNeed<Place>?
    private(set) var attempt = 0
    var failure: String?

    func shown(_ needs: [AccountNeed<Place>]) -> AccountNeed<Place>? {
        guard failure == nil else { return nil }
        return needs.first { $0 == asked } ?? needs.first(where: \.isPressing)
    }

    /// Call when the main button is tapped. Nil means the form is complete.
    mutating func ask(_ needs: [AccountNeed<Place>]) -> AccountNeed<Place>? {
        failure = nil
        attempt += 1
        asked = needs.first
        return asked
    }
}

extension Optional {
    func message<Place>(at place: Place) -> AccountMessage? where Wrapped == AccountNeed<Place> {
        flatMap { $0.place == place ? .problem($0.request) : nil }
    }
}

// MARK: Labeled fields

/// A control with a label that stays visible once it is filled in. A reply takes the place of the detail.
struct AccountLabeled<Place: Hashable, Content: View>: View {
    @Environment(\.brandTheme) private var theme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let label: String
    let place: Place
    var detail = ""
    var need: AccountNeed<Place>?
    @ViewBuilder let content: Content

    var body: some View {
        let reply = need.message(at: place)
        VStack(alignment: .leading, spacing: 0) {
            if !label.isEmpty {
                // The control reads the same words.
                Text(label).font(.subheadline.weight(.semibold)).foregroundStyle(theme.supportingInk(contrast))
                    .padding(.bottom, 6).accessibilityHidden(true)
            }
            content.id(AccountFieldID(place: place))
            if !detail.isEmpty, reply == nil {
                Text(detail).font(.footnote).foregroundStyle(theme.supportingInk(contrast)).padding(.top, 8)
            }
            AccountReply(message: reply).padding(.top, reply == nil ? 0 : 8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .animation(AccountReply.animation(reduceMotion: reduceMotion), value: reply)
        .id(place)
    }
}

struct AccountTextField<Place: Hashable>: View {
    @Environment(\.brandTheme) private var theme
    @Environment(\.colorSchemeContrast) private var contrast
    let label: String
    @Binding var text: String
    let place: Place
    let focus: FocusState<Place?>.Binding
    var prompt = ""
    var detail = ""
    var need: AccountNeed<Place>?
    /// Several lines, or one when nil.
    var lines: ClosedRange<Int>?
    var identifier = ""

    var body: some View {
        AccountLabeled(label: label, place: place, detail: detail, need: need) {
            AccountField(isFocused: focus.wrappedValue == place, onTap: { focus.wrappedValue = place }) {
                let prompt = Text(prompt).foregroundStyle(theme.placeholderInk(contrast))
                if let lines {
                    // The system gives a placeholder one line, which cuts it off when the text is large.
                    ZStack(alignment: .topLeading) {
                        if text.isEmpty { prompt.fixedSize(horizontal: false, vertical: true).accessibilityHidden(true) }
                        described(TextField(label, text: $text, prompt: Text(verbatim: ""), axis: .vertical).lineLimit(lines))
                    }
                    .padding(.vertical, 4)
                } else {
                    described(TextField(label, text: $text, prompt: prompt)
                        // Only a long placeholder shrinks. What someone types keeps its size.
                        .minimumScaleFactor(text.isEmpty ? 0.6 : 1))
                }
            }
        }
    }

    private func described(_ field: some View) -> some View {
        field
            .focused(focus, equals: place)
            .accessibilityLabel(label)
            .accessibilityHint(need.message(at: place)?.text ?? detail)
            .accessibilityIdentifier(identifier)
    }
}

/// The system's date and time pickers. They stack once the text is too large for one row.
struct AccountDateField: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let label: String
    @Binding var selection: Date
    var earliest = Date.distantPast

    var body: some View {
        Group {
            if typeSize > .xLarge {
                VStack(alignment: .leading, spacing: 10) {
                    Text(label).accessibilityHidden(true)
                    DatePicker(label + ", date", selection: $selection, in: earliest..., displayedComponents: .date)
                    DatePicker(label + ", time", selection: $selection, in: earliest..., displayedComponents: .hourAndMinute)
                }
                .labelsHidden()
            } else {
                DatePicker(label, selection: $selection, in: earliest...)
            }
        }
        .accountShell()
    }
}

// MARK: Page parts

struct AccountHeading: View {
    @Environment(\.brandTheme) private var theme
    let title: String

    init(_ title: String) { self.title = title }

    var body: some View {
        Text(title)
            .font(BrandTypography.title3).foregroundStyle(theme.ink)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
            .padding(.top, 26).padding(.bottom, 10)
    }
}

/// Explains the group above it.
struct AccountNote: View {
    @Environment(\.brandTheme) private var theme
    @Environment(\.colorSchemeContrast) private var contrast
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text).font(.footnote).foregroundStyle(theme.supportingInk(contrast))
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 8)
    }
}

extension View {
    func accountCard(padding: CGFloat = 16) -> some View { modifier(AccountCard(padding: padding)) }
}

private struct AccountCard: ViewModifier {
    @Environment(\.brandTheme) private var theme
    @Environment(\.colorSchemeContrast) private var contrast
    let padding: CGFloat

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        content
            .foregroundStyle(theme.ink)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(padding)
            .background(theme.surface, in: shape)
            .overlay {
                if contrast == .increased { shape.strokeBorder(theme.restingStroke(contrast), lineWidth: 1).allowsHitTesting(false) }
            }
            .contentShape(shape)
    }
}

/// A row in the shape of a field that opens something else.
struct AccountRowLabel: View {
    @Environment(\.brandTheme) private var theme
    @Environment(\.dynamicTypeSize) private var typeSize
    let title: String
    let systemImage: String

    var body: some View {
        HStack(spacing: 12) {
            if !typeSize.isAccessibilitySize {
                Image(systemName: systemImage).foregroundStyle(theme.accent).accessibilityHidden(true)
            }
            Text(title).fontWeight(.semibold).multilineTextAlignment(.leading)
            Spacer(minLength: 0)
            Image(systemName: "chevron.forward").font(.footnote.weight(.semibold)).foregroundStyle(theme.accent)
                .accessibilityHidden(true)
        }
        .accountShell()
    }
}

/// A club as a card: its mark, its name and one line about it.
struct AccountClubCard<Trailing: View>: View {
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.brandTheme) private var theme
    let club: Club
    let detail: String
    @ViewBuilder let trailing: Trailing

    var body: some View {
        HStack(spacing: 12) {
            ClubBadge(club: club, side: 42)
            VStack(alignment: .leading, spacing: 3) {
                Text(club.name).font(.headline)
                if !detail.isEmpty, detail != club.name {
                    Text(detail).font(.subheadline).foregroundStyle(theme.supportingInk(contrast))
                }
            }
            .multilineTextAlignment(.leading)
            Spacer(minLength: 0)
            trailing
        }
        .accountCard()
    }
}
