import SwiftUI

struct CodeEntryView: View {
    @Environment(ClubStore.self) private var store
    @Environment(\.brandTheme) private var theme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let email: String
    @Binding var sent: SentCode?
    let changeAddress: () -> Void

    @State private var code = ""
    @State private var isTyping = true
    @State private var stage = AccountCodeField.Stage.entering
    @State private var rejection: AccountCodeField.Rejection?
    @State private var reply: AccountMessage?
    @State private var canRetry = false
    @State private var resending = false
    @AccessibilityFocusState private var titleFocused: Bool

    var body: some View {
        ScrollViewReader { scroll in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Text(stage == .verified ? "You’re in." : "Check your email.")
                        .font(BrandTypography.largeTitle).tracking(-0.6).foregroundStyle(theme.ink)
                        .contentTransition(.opacity)
                        .accessibilityAddTraits(.isHeader).accessibilityFocused($titleFocused)
                    Text(instruction)
                        .font(.body).foregroundStyle(theme.supportingInk(contrast))
                        .contentTransition(.opacity)
                        .textSelection(.enabled)
                        .padding(.top, 8)
                    AccountCodeField(code: $code, isFocused: $isTyping, stage: stage, rejection: rejection, onSubmit: verify)
                        .padding(.top, 26)
                    AccountReply(message: reply).padding(.top, 12).id(Part.reply)
                    if canRetry {
                        AccountAction("Try again", action: verify)
                            .accessibilityIdentifier("account-retry").id(Part.retry)
                            .padding(.top, 20)
                            .transition(.opacity)
                    } else {
                        VStack(alignment: .leading, spacing: 0) {
                            resend
                            AccountTextAction("Use a different address", action: changeAddress)
                        }
                        .opacity(stage == .entering ? 1 : 0)
                        .disabled(stage != .entering)
                        .accessibilityHidden(stage != .entering)
                        .padding(.top, reply == nil ? 0 : 8)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: AccountLayout.columnWidth - 2 * AccountLayout.margin, alignment: .leading)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, AccountLayout.margin).padding(.top, 10).padding(.bottom, 24)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollDismissesKeyboard(.interactively)
            // The keyboard leaves little room in landscape or with very large text.
            .onChange(of: reply) { _, reply in
                guard reply != nil else { return }
                Task {
                    try? await Task.sleep(for: .seconds(0.4))
                    revealReply(in: scroll)
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardDidShowNotification)) { _ in
                revealReply(in: scroll)
            }
        }
        .background(theme.canvas.ignoresSafeArea())
        .navigationTitle("").navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .navigationBarBackButtonHidden(stage != .entering)
        .onChange(of: code) { _, code in
            guard stage == .entering, !code.isEmpty || canRetry else { return }
            withAnimation(replyAnimation) { reply = nil; canRetry = false }
            if code.count == SignInCode.length { verify() }
        }
        .task {
            // Let the push finish, or VoiceOver stays on the back button.
            try? await Task.sleep(for: .seconds(0.6))
            titleFocused = true
        }
        .sensoryFeedback(trigger: stage) { _, stage in
            switch stage {
            case .entering: nil
            case .checking: .impact(weight: .light)
            case .verified: .success
            }
        }
        .sensoryFeedback(.error, trigger: rejection) { _, new in new != nil }
    }

    private enum Part { case reply, retry }

    private func revealReply(in scroll: ScrollViewProxy) {
        guard let reply, reply.kind != .progress else { return }
        withAnimation(replyAnimation) { scroll.scrollTo(canRetry ? Part.retry : Part.reply) }
    }

    private var instruction: AttributedString {
        var text = AttributedString(stage == .verified ? "\(email) is verified." : "Enter the six digits we sent to \(email).")
        if let range = text.range(of: email) {
            text[range].font = .body.weight(.semibold)
            text[range].foregroundColor = theme.ink
            // Not a word in any language, so a long address never gains a hyphen where it wraps.
            text[range].languageIdentifier = "zxx"
        }
        return text
    }

    private var resend: some View {
        TimelineView(.periodic(from: sent?.date ?? .now, by: 1)) { tick in
            let seconds = sent.map { $0.address == email ? $0.secondsLeft(at: tick.date) : 0 } ?? 0
            if resending || seconds > 0 {
                Text(resending ? "Sending…" : "Send a new code in \(seconds)s")
                    .font(.body.monospacedDigit()).foregroundStyle(theme.placeholderInk(contrast))
                    .frame(minHeight: 44, alignment: .leading)
            } else {
                AccountTextAction("Send a new code", action: requestAnother)
            }
        }
    }

    private var replyAnimation: Animation { AccountReply.animation(reduceMotion: reduceMotion) }

    private func say(_ message: AccountMessage?) {
        withAnimation(replyAnimation) { reply = message }
    }

    private func requestAnother() {
        guard !resending, stage == .entering else { return }
        resending = true
        Task {
            defer { resending = false }
            do {
                try await store.requestCode(email: email)
                sent = SentCode(address: email, date: .now)
                // A code can be on its way to the service already. Let that answer speak for itself.
                guard stage == .entering else { return }
                code = ""
                say(.hint("New code sent. Only the newest one works.", strong: "New code sent."))
                isTyping = true
            } catch {
                if stage == .entering { say(.problem(error.localizedDescription)) }
            }
        }
    }

    private func verify() {
        guard stage == .entering, code.count == SignInCode.length else { return }
        let attempt = code
        // A quick answer would make the checking bar flicker.
        let earliest = ContinuousClock.now + .seconds(0.4)
        stage = .checking
        withAnimation(replyAnimation) { canRetry = false; reply = .progress("Getting you in sync…") }
        Task {
            do {
                try await store.verifyCode(email: email, code: attempt) {
                    try? await Task.sleep(until: earliest, clock: .continuous)
                    await welcome()
                }
            } catch {
                try? await Task.sleep(until: earliest, clock: .continuous)
                explain(error, attempt: attempt)
            }
        }
    }

    /// The store removes this screen as soon as this returns.
    private func welcome() async {
        withAnimation(.easeOut(duration: 0.2)) { reply = nil }
        withAnimation(.easeInOut(duration: 0.2)) { stage = .verified }
        isTyping = false
        var announcement = AttributedString("You’re in.")
        announcement.accessibilitySpeechAnnouncementPriority = .high
        AccessibilityNotification.Announcement(announcement).post()
        try? await Task.sleep(for: .seconds(0.8))
    }

    private func explain(_ error: Error, attempt: String) {
        stage = .entering
        let message: AccountMessage
        var keepsCode = false
        switch PilotAuth.codeProblem(error) {
        case .wrongCode:
            message = .problem("That code didn’t work. Use the newest email, or send a new code.", strong: "That code didn’t work.")
        case .tooManyAttempts:
            message = .problem("Too many tries. Wait a minute, then try again.", strong: "Too many tries.")
        case .unreachable:
            message = .problem("Couldn’t reach CampuSync. Your code is still here.", strong: "Couldn’t reach CampuSync.")
            keepsCode = true
        case .other(let reason):
            message = .problem(reason)
            keepsCode = true
        }
        if !keepsCode {
            rejection = .init(code: attempt)
            code = ""
            isTyping = true
        }
        withAnimation(replyAnimation) { reply = message; canRetry = keepsCode }
    }
}
