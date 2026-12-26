import SwiftUI

/// The measurements shared by every sign-in screen. See design/sign-in.md.
enum AccountLayout {
    static let margin: CGFloat = 24
    static let columnWidth: CGFloat = 480
    static let controlHeight: CGFloat = 56
    // Circular corners, so a control of the usual height ends in true half circles.
    static let controlShape = RoundedRectangle(cornerRadius: 28, style: .circular)

    /// iPad shows the number pad in a popover that covers the cells and whatever is below them.
    /// Its full keyboard stays at the bottom and opens on the numbers.
    @MainActor static var digitKeyboard: UIKeyboardType {
        UIDevice.current.userInterfaceIdiom == .pad ? .numbersAndPunctuation : .numberPad
    }

    /// Two columns need room for a photo beside the form.
    static func usesColumns(in size: CGSize, typeSize: DynamicTypeSize) -> Bool {
        size.width >= 740 && size.width > size.height && !typeSize.isAccessibilitySize
    }
}

extension BrandTheme {
    func supportingInk(_ contrast: ColorSchemeContrast) -> Color { contrast == .increased ? ink : ink.opacity(0.76) }
    func placeholderInk(_ contrast: ColorSchemeContrast) -> Color { contrast == .increased ? ink : ink.opacity(0.63) }
    func restingStroke(_ contrast: ColorSchemeContrast) -> Color { ink.opacity(contrast == .increased ? 0.7 : 0.2) }
}

extension View {
    /// Two-line titles in the brand face read as one shape with tighter lines than its default.
    @ViewBuilder func displayLineHeight() -> some View {
        if #available(iOS 26, *) { lineHeight(.multiple(factor: 1.07)) } else { self }
    }
}

struct AccountWordmark: View {
    @Environment(\.brandTheme) private var theme
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        HStack(spacing: 8) {
            CampuSyncMark().frame(width: 28, height: 28)
            if !typeSize.isAccessibilitySize {
                Text("CampuSync").font(BrandTypography.wordmark).foregroundStyle(theme.ink)
            }
        }
        .fixedSize(horizontal: true, vertical: false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("CampuSync")
    }
}

// MARK: Fields

/// The shell around a text field. Tapping anywhere in it starts typing.
struct AccountField<Content: View>: View {
    let isFocused: Bool
    var onTap: () -> Void = {}
    @ViewBuilder let content: Content

    var body: some View {
        content
            .accountShell(isFocused: isFocused)
            .onTapGesture(perform: onTap)
    }
}

extension View {
    /// The shape every field shares. Use it directly for a toggle, date or color control, which handles its own taps.
    func accountShell(isFocused: Bool = false) -> some View { modifier(AccountShell(isFocused: isFocused)) }
}

private struct AccountShell: ViewModifier {
    @Environment(\.brandTheme) private var theme
    @Environment(\.colorSchemeContrast) private var contrast
    let isFocused: Bool

    func body(content: Content) -> some View {
        content
            .font(.body).foregroundStyle(theme.ink).tint(theme.accent)
            .padding(.horizontal, 20).padding(.vertical, 12)
            .frame(maxWidth: .infinity, minHeight: AccountLayout.controlHeight, alignment: .leading)
            .background(theme.surface, in: AccountLayout.controlShape)
            .overlay {
                ZStack {
                    AccountLayout.controlShape.strokeBorder(theme.restingStroke(contrast), lineWidth: 1)
                    // Only the stroke fades. Animating the whole field here would move it ahead of the title.
                    AccountLayout.controlShape.strokeBorder(theme.accent, lineWidth: 2)
                        .animation(.easeOut(duration: 0.15)) { $0.opacity(isFocused ? 1 : 0) }
                }
                .allowsHitTesting(false)
            }
            .contentShape(AccountLayout.controlShape)
    }
}

/// A menu in the same shell as a text field.
struct AccountMenuField<Value: Hashable>: View {
    @Environment(\.brandTheme) private var theme
    @Environment(\.colorSchemeContrast) private var contrast
    let prompt: String
    let label: String
    @Binding var selection: Value?
    let options: [Value]
    let title: (Value) -> String

    var body: some View {
        Menu {
            Picker(label, selection: $selection) {
                ForEach(options, id: \.self) { Text(title($0)).tag(Optional($0)) }
            }
        } label: {
            AccountField(isFocused: false) {
                HStack(spacing: 8) {
                    Text(selection.map(title) ?? prompt)
                        .foregroundStyle(selection == nil ? theme.placeholderInk(contrast) : theme.ink)
                        .multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.footnote.weight(.semibold)).foregroundStyle(theme.accent)
                }
            }
            .allowsHitTesting(false)
            .contentShape(AccountLayout.controlShape)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityValue(selection.map(title) ?? "Not chosen")
    }
}

// MARK: Actions

struct AccountAction: View {
    @Environment(\.brandTheme) private var theme
    let title: String
    let busyTitle: String?
    let action: () -> Void

    /// Pass `busyTitle` while the action runs. Further taps do nothing until it is nil again.
    init(_ title: String, busyTitle: String? = nil, action: @escaping () -> Void) {
        self.title = title
        self.busyTitle = busyTitle
        self.action = action
    }

    var body: some View {
        Button { if busyTitle == nil { action() } } label: {
            HStack(spacing: 10) {
                if busyTitle != nil {
                    ProgressView().tint(BrandTheme.label(on: theme.accent)).accessibilityHidden(true)
                }
                Text(busyTitle ?? title).multilineTextAlignment(.center)
            }
        }
        .buttonStyle(AccountActionStyle(theme: theme))
    }
}

private struct AccountActionStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let theme: BrandTheme

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.semibold))
            .foregroundStyle(BrandTheme.label(on: theme.accent))
            .padding(.horizontal, 20).padding(.vertical, 12)
            .frame(maxWidth: .infinity, minHeight: AccountLayout.controlHeight)
            .background(theme.accent, in: AccountLayout.controlShape)
            .contentShape(AccountLayout.controlShape)
            .opacity(configuration.isPressed ? 0.9 : 1)
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.98 : 1)
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
    }
}

/// A quiet action that lines up with the text above it.
struct AccountTextAction: View {
    @Environment(\.brandTheme) private var theme
    let title: String
    let busyTitle: String?
    let action: () -> Void

    /// Pass `busyTitle` while the action runs. Further taps do nothing until it is nil again.
    init(_ title: String, busyTitle: String? = nil, action: @escaping () -> Void) {
        self.title = title
        self.busyTitle = busyTitle
        self.action = action
    }

    var body: some View {
        Button { if busyTitle == nil { action() } } label: {
            HStack(spacing: 10) {
                if busyTitle != nil { ProgressView().tint(theme.accent).accessibilityHidden(true) }
                Text(busyTitle ?? title).foregroundStyle(theme.accent)
            }
        }
        .buttonStyle(AccountTextActionStyle())
    }
}

struct AccountTextActionStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.semibold))
            .multilineTextAlignment(.leading)
            .frame(minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
            .opacity(configuration.isPressed ? 0.6 : 1)
    }
}

// MARK: Reply

struct AccountMessage: Hashable {
    enum Kind { case hint, progress, problem }
    let kind: Kind
    let text: String
    /// The part of `text` that carries the point.
    var strong = ""

    static func hint(_ text: String, strong: String = "") -> Self { .init(kind: .hint, text: text, strong: strong) }
    static func progress(_ text: String) -> Self { .init(kind: .progress, text: text) }
    static func problem(_ text: String, strong: String = "") -> Self { .init(kind: .problem, text: text, strong: strong) }
}

/// CampuSync's side of the conversation: one bubble under the field, shaped like a received message.
struct AccountReply: View {
    @Environment(\.brandTheme) private var theme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.layoutDirection) private var direction
    let message: AccountMessage?

    var body: some View {
        ZStack(alignment: .topLeading) {
            if let message {
                bubble(message)
                    .id(message)
                    .transition(.asymmetric(insertion: arrival, removal: .opacity.animation(.easeOut(duration: 0.08))))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onChange(of: message) { _, message in
            if let message { AccessibilityNotification.Announcement(message.text).post() }
        }
    }

    static func animation(reduceMotion: Bool) -> Animation {
        reduceMotion ? .easeOut(duration: 0.15) : .spring(duration: 0.35, bounce: 0.25)
    }

    private var arrival: AnyTransition {
        guard !reduceMotion else { return .opacity }
        return .scale(scale: 0.94, anchor: direction == .rightToLeft ? .topTrailing : .topLeading).combined(with: .opacity)
    }

    private func bubble(_ message: AccountMessage) -> some View {
        let shape = UnevenRoundedRectangle(topLeadingRadius: 5, bottomLeadingRadius: 19, bottomTrailingRadius: 19,
                                           topTrailingRadius: 19, style: .continuous)
        let isProblem = message.kind == .problem
        var text = AttributedString(message.text)
        if let range = text.range(of: message.strong) {
            text[range].font = .subheadline.weight(.semibold)
            text[range].foregroundColor = theme.ink
        }
        return HStack(alignment: .firstTextBaseline, spacing: 10) {
            if isProblem {
                Image(systemName: "exclamationmark.circle.fill").foregroundStyle(theme.accent).accessibilityHidden(true)
            }
            Text(text).foregroundStyle(isProblem ? theme.ink : theme.supportingInk(contrast))
                .fixedSize(horizontal: false, vertical: true)
        }
        .font(.subheadline)
        .padding(.horizontal, 14).padding(.vertical, 10)
        .background(isProblem ? theme.wash : theme.surface, in: shape)
        .overlay {
            if contrast == .increased { shape.strokeBorder(theme.restingStroke(contrast), lineWidth: 1) }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(message.text)
        .accessibilityAddTraits(.isStaticText)
        .accessibilityIdentifier("account-reply")
    }
}
