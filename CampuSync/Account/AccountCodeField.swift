import SwiftUI

enum SignInCode {
    static let length = 6

    /// Finds the code in typed, pasted or autofilled text. A whole message may hold other numbers,
    /// such as a date or how many minutes the code lasts. Six digits in a row win, then six with
    /// spaces or hyphens between them. Anything shorter only counts when there are no words around it.
    static func digits(in text: String) -> String {
        // Arabic and Persian number pads type their own digits.
        let western = String(text.map { character in
            character.wholeNumberValue.flatMap { (0...9).contains($0) ? Character(String($0)) : nil } ?? character
        })
        let patterns = [#"(?<![0-9])[0-9]{6}(?![0-9])"#,
                        #"(?<![0-9])(?<![0-9][\h-])[0-9](?:[\h-]?[0-9]){5}(?![\h-]?[0-9])"#,
                        #"^[\s-]*(?:[0-9][\s-]*){1,5}$"#]
        let match = patterns.lazy.compactMap { western.range(of: $0, options: .regularExpression) }.first
        return match.map { western[$0].filter { ("0"..."9").contains($0) } } ?? ""
    }
}

/// Six cells that draw what one real text field holds. They close into a bar while the code is checked,
/// then fold into the app icon or spring apart again.
struct AccountCodeField: View {
    enum Stage { case entering, checking, verified }
    /// A refused code. Its digits stay on screen for the shake while the field is already empty and typable.
    struct Rejection: Equatable { let id = UUID(); let code: String }

    @Environment(\.brandTheme) private var theme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.layoutDirection) private var direction
    @ScaledMetric(relativeTo: .title) private var scaledDigit: CGFloat = 30

    @Binding var code: String
    @Binding var isFocused: Bool
    let stage: Stage
    let isLocked: Bool
    let rejection: Rejection?
    let onSubmit: () -> Void

    @State private var clearedRejection: UUID?
    @State private var landedCount = 0
    @State private var closed = false
    @State private var folded = false
    @State private var digitsHidden = false
    @State private var markShown = false
    @State private var shakes: CGFloat = 0
    @State private var waveStart: Date?
    @State private var lastInput = Date.now

    private let gap: CGFloat = 8
    private let closedWidth: CGFloat = 42
    private let tileSide: CGFloat = 88
    private var digitSize: CGFloat { min(scaledDigit, 40) }
    private var cellHeight: CGFloat { max(64, digitSize + 34) }
    /// Refused digits that are still being shaken off.
    private var leaving: String {
        guard let rejection, rejection.id != clearedRejection, !reduceMotion else { return "" }
        return rejection.code
    }
    private var shown: [Character] { Array(code.isEmpty ? leaving : code) }
    private var closing: Animation { .spring(duration: 0.4, bounce: 0.15) }

    var body: some View {
        GeometryReader { area in
            let open = (area.size.width - gap * 5) / 6
            let bar = closedWidth * 6
            // Digits always run left to right, but the bar waits at the reader's leading edge.
            let edge = direction == .rightToLeft ? area.size.width : 0
            let barStart = edge == 0 ? 0 : edge - bar
            ZStack(alignment: .topLeading) {
                ForEach(0..<6, id: \.self) { index in
                    cellBackground(index)
                        .frame(width: closed ? closedWidth : open, height: cellHeight)
                        .offset(x: closed ? barStart + closedWidth * CGFloat(index) : (open + gap) * CGFloat(index))
                }
                .opacity(stage == .verified && !reduceMotion ? 0 : digitsHidden ? 0 : 1)
                .animation(reduceMotion ? .easeInOut(duration: 0.2) : nil, value: stage)

                tile
                    .frame(width: folded || reduceMotion ? tileSide : bar, height: folded || reduceMotion ? tileSide : cellHeight)
                    .offset(x: edge == 0 ? 0 : edge - (folded || reduceMotion ? tileSide : bar))
                    .opacity(stage == .verified && (folded || !reduceMotion) ? 1 : 0)
                    .animation(reduceMotion ? .easeInOut(duration: 0.2) : nil, value: stage)

                TimelineView(.animation(paused: waveStart == nil)) { timeline in
                    ZStack(alignment: .topLeading) {
                        ForEach(0..<6, id: \.self) { index in
                            digit(index)
                                .opacity(waveOpacity(index, at: timeline.date))
                                .frame(width: closed ? closedWidth : open, height: cellHeight)
                                .offset(x: closed ? barStart + closedWidth * CGFloat(index) : (open + gap) * CGFloat(index))
                        }
                    }
                }
                .opacity(digitsHidden ? 0 : 1)
            }
            .modifier(Shake(count: shakes))
        }
        .environment(\.layoutDirection, .leftToRight)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .overlay {
            CodeInput(code: $code, isFocused: $isFocused, isEditable: stage == .entering && !isLocked, onSubmit: onSubmit)
                .accessibilityHidden(stage == .verified)
        }
        .frame(height: folded ? tileSide : cellHeight)
        .onChange(of: code) { old, new in
            landedCount = old.count
            lastInput = .now
            // The next digit is on its way, so the refused ones stop shaking at once.
            if !new.isEmpty, clearedRejection != rejection?.id {
                clearedRejection = rejection?.id
                shakes = 0
            }
        }
        .onChange(of: stage) { _, stage in move(to: stage) }
        .task(id: rejection?.id) { await shakeOff() }
    }

    // MARK: Drawing

    private func cellBackground(_ index: Int) -> some View {
        let radius: CGFloat = 18
        let left = closed && index > 0 ? 0 : radius
        let right = closed && index < 5 ? 0 : radius
        let shape = UnevenRoundedRectangle(topLeadingRadius: left, bottomLeadingRadius: left,
                                           bottomTrailingRadius: right, topTrailingRadius: right, style: .continuous)
        let filled = index < shown.count
        let busy = stage != .entering
        let active = isActive(index)
        return shape
            .fill(busy ? theme.accent : filled ? theme.wash : theme.surface)
            // Neighbors overlap by a hair so no seam shows while the spring settles.
            .padding(.trailing, closed && index < 5 ? -1 : 0)
            .animation(.easeOut(duration: 0.15), value: filled)
            .animation(.easeOut(duration: 0.2), value: busy)
            // The ring and caret jump straight to the next cell, as a caret does.
            .overlay {
                if !busy && (active || !filled) {
                    shape.strokeBorder(active ? theme.accent : theme.restingStroke(contrast), lineWidth: active ? 2 : 1)
                }
            }
            .overlay { if active { Caret(since: lastInput) } }
    }

    private func digit(_ index: Int) -> some View {
        let value = index < shown.count ? shown[index] : nil
        let delay = Double(max(0, index - landedCount)) * 0.03
        return ZStack {
            if let value {
                Text(String(value))
                    .font(BrandTypography.fixed(size: digitSize))
                    .foregroundStyle(stage == .entering ? theme.ink : BrandTheme.label(on: theme.accent))
                    .animation(.easeOut(duration: 0.2), value: stage)
                    .id(value)
                    .transition(.asymmetric(insertion: .scale(scale: 0.6).combined(with: .opacity), removal: .opacity))
            }
        }
        .animation(reduceMotion ? nil : value == nil ? .easeOut(duration: 0.1)
                   : .spring(duration: 0.25, bounce: 0.35).delay(delay), value: value)
    }

    private var tile: some View {
        RoundedRectangle(cornerRadius: folded || reduceMotion ? 24 : 18, style: .continuous)
            .fill(theme.accent)
            .overlay {
                CampuSyncMark(initial: theme.wash, sync: BrandTheme.label(on: theme.accent))
                    .frame(width: 58, height: 58)
                    .scaleEffect(markShown || reduceMotion ? 1 : 0.7)
                    .opacity(markShown || reduceMotion ? 1 : 0)
            }
    }

    private func isActive(_ index: Int) -> Bool { stage == .entering && isFocused && index == code.count && leaving.isEmpty }

    private func waveOpacity(_ index: Int, at date: Date) -> Double {
        guard let waveStart else { return 1 }
        let progress = date.timeIntervalSince(waveStart) / 1.1 - Double(index) * 0.09
        guard progress > 0 else { return 1 }
        let position = progress.truncatingRemainder(dividingBy: 1)
        return position < 0.5 ? 1 - 0.45 * sin(position * 2 * .pi) : 1
    }

    // MARK: Moments

    private func move(to stage: Stage) {
        switch stage {
        case .checking:
            guard !reduceMotion else { return }
            withAnimation(closing) { closed = true }
            waveStart = .now.addingTimeInterval(0.4)
        case .entering:
            waveStart = nil
            withAnimation(closing) { closed = false }
        case .verified:
            waveStart = nil
            guard !reduceMotion else {
                withAnimation(.easeInOut(duration: 0.2)) { folded = true; digitsHidden = true }
                return
            }
            withAnimation(.easeOut(duration: 0.12)) { digitsHidden = true }
            withAnimation(.spring(duration: 0.45, bounce: 0.3)) { folded = true }
            withAnimation(.spring(duration: 0.45, bounce: 0.3).delay(0.08)) { markShown = true }
        }
    }

    private func shakeOff() async {
        guard let rejection, !reduceMotion else { return }
        defer { clearedRejection = rejection.id }
        do {
            try await Task.sleep(for: .seconds(0.3))
            guard clearedRejection != rejection.id else { return }
            withAnimation(.linear(duration: 0.36)) { shakes += 3 }
            try await Task.sleep(for: .seconds(0.38))
        } catch {}
    }

    private struct Shake: GeometryEffect {
        var count: CGFloat
        var animatableData: CGFloat { get { count } set { count = newValue } }
        func effectValue(size: CGSize) -> ProjectionTransform {
            ProjectionTransform(CGAffineTransform(translationX: 8 * sin(count * 2 * .pi), y: 0))
        }
    }

    private struct Caret: View {
        @Environment(\.brandTheme) private var theme
        /// Solid right after a digit, like the system's caret.
        let since: Date

        var body: some View {
            TimelineView(.periodic(from: since, by: 0.55)) { timeline in
                let beat = Int((timeline.date.timeIntervalSince(since) / 0.55).rounded())
                Capsule().fill(theme.accent).frame(width: 2, height: 30)
                    .opacity(beat % 2 == 0 ? 1 : 0)
                    .animation(.easeInOut(duration: 0.15), value: beat)
            }
        }
    }
}

/// The real field behind the cells. SwiftUI's own TextField is one line tall and moves its caret to
/// wherever it is touched, so a tap on the first cell would insert the next digit there. This one fills
/// the cells, keeps its caret at the end, and keeps the keyboard up while a code is checked.
private struct CodeInput: UIViewRepresentable {
    @Binding var code: String
    @Binding var isFocused: Bool
    let isEditable: Bool
    let onSubmit: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> Field {
        let field = Field()
        field.delegate = context.coordinator
        field.textContentType = .oneTimeCode
        field.keyboardType = AccountLayout.digitKeyboard
        field.textColor = .clear
        field.tintColor = .clear
        field.backgroundColor = .clear
        field.borderStyle = .none
        field.autocorrectionType = .no
        field.semanticContentAttribute = .forceLeftToRight
        field.accessibilityLabel = "Six-digit code"
        field.accessibilityIdentifier = "account-otp"
        field.setContentHuggingPriority(.defaultLow, for: .vertical)
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return field
    }

    func updateUIView(_ field: Field, context: Context) {
        context.coordinator.input = self
        if field.text != code { field.text = code }
        field.wantsFocus = isFocused
        guard field.window != nil, field.isFirstResponder != isFocused else { return }
        DispatchQueue.main.async {
            guard field.wantsFocus != field.isFirstResponder else { return }
            _ = field.wantsFocus ? field.becomeFirstResponder() : field.resignFirstResponder()
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: Field, context: Context) -> CGSize? {
        proposal.replacingUnspecifiedDimensions(by: CGSize(width: 252, height: 64))
    }

    final class Coordinator: NSObject, UITextFieldDelegate {
        var input: CodeInput

        init(_ input: CodeInput) { self.input = input }

        func textField(_ field: UITextField, shouldChangeCharactersIn range: NSRange, replacementString: String) -> Bool {
            guard input.isEditable else { return false }
            let current = field.text ?? ""
            var next = SignInCode.digits(in: replacementString)
            // A whole code replaces whatever was typed before it. Anything shorter joins it.
            if next.count < SignInCode.length {
                guard replacementString.isEmpty || !next.isEmpty else { return false }
                next = String((current as NSString).replacingCharacters(in: range, with: next).prefix(SignInCode.length))
            }
            if next != current {
                field.text = next
                input.code = next
            }
            return false
        }

        func textFieldDidBeginEditing(_ field: UITextField) { follow(field) }
        func textFieldDidEndEditing(_ field: UITextField) { follow(field) }

        func textFieldShouldReturn(_ field: UITextField) -> Bool {
            input.onSubmit()
            return false
        }

        /// Focus can change during a view update, when state must not.
        private func follow(_ field: UITextField) {
            DispatchQueue.main.async {
                if self.input.isFocused != field.isFirstResponder { self.input.isFocused = field.isFirstResponder }
            }
        }
    }

    final class Field: UITextField {
        var wantsFocus = false

        override func didMoveToWindow() {
            super.didMoveToWindow()
            if window != nil, wantsFocus { becomeFirstResponder() }
        }

        override func caretRect(for position: UITextPosition) -> CGRect { .zero }
        override func selectionRects(for range: UITextRange) -> [UITextSelectionRect] { [] }
        override func closestPosition(to point: CGPoint) -> UITextPosition? { endOfDocument }
        override func closestPosition(to point: CGPoint, within range: UITextRange) -> UITextPosition? { endOfDocument }

        override func canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool {
            let hidden: [Selector] = [#selector(select(_:)), #selector(selectAll(_:)), #selector(cut(_:)), #selector(copy(_:))]
            return !hidden.contains(action) && super.canPerformAction(action, withSender: sender)
        }

        // Read one digit at a time instead of as a number in the thousands.
        override var accessibilityAttributedValue: NSAttributedString? {
            get {
                guard let text, !text.isEmpty else { return nil }
                return NSAttributedString(string: text, attributes: [.accessibilitySpeechSpellOut: true])
            }
            set {}
        }
    }
}
