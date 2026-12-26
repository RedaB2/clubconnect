import SwiftUI

/// Shown while a signed-in member's clubs load. The saved pass is offered once that takes a while.
struct OpeningView: View {
    @Environment(\.brandTheme) private var theme
    let offersPass: Bool
    let showPass: () -> Void

    var body: some View {
        VStack(spacing: 16) {
            CampuSyncMark().frame(width: 72, height: 72)
            ProgressView { Text("Opening CampuSync…").multilineTextAlignment(.center).font(BrandTypography.title3).foregroundStyle(theme.ink) }
                .tint(theme.accent)
            // Room for the button, so nothing moves when it appears.
            Text("Show member pass").font(.body.weight(.semibold)).multilineTextAlignment(.center).frame(minHeight: 44).hidden()
                .overlay {
                    if offersPass {
                        Button(action: showPass) {
                            Text("Show member pass").foregroundStyle(theme.accent).multilineTextAlignment(.center)
                                .frame(maxHeight: .infinity)
                        }
                        .buttonStyle(AccountTextActionStyle())
                        .transition(.opacity)
                    }
                }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, AccountLayout.margin)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(theme.canvas.ignoresSafeArea())
    }
}

/// Welcome's layout for someone who is signed in but can't be let in yet.
struct ReconnectView: View {
    @Environment(ClubStore.self) private var store
    @Environment(\.brandTheme) private var theme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .largeTitle) private var titleSize: CGFloat = 41
    @State private var retrying = false
    @State private var leaving = false
    @State private var reply: AccountMessage?
    @AccessibilityFocusState private var titleFocused: Bool
    let showPass: () -> Void

    var body: some View {
        GeometryReader { area in
            let columns = AccountLayout.usesColumns(in: area.size, typeSize: typeSize)
            HStack(spacing: 0) {
                if columns { CampusPhotoColumn(area: area) }
                message(columns: columns, spacious: columns || area.size.width >= 600)
            }
        }
        .background(theme.canvas.ignoresSafeArea())
        .animation(AccountReply.animation(reduceMotion: reduceMotion), value: reply)
        .task {
            try? await Task.sleep(for: .seconds(0.6))
            titleFocused = true
        }
    }

    private func message(columns: Bool, spacious: Bool) -> some View {
        let actionsFollowText = spacious || typeSize.isAccessibilitySize
        return GeometryReader { area in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    AccountWordmark().frame(minHeight: 44).padding(.bottom, 5)
                    if !columns {
                        CampusPhoto(verticalCrop: 0.4)
                            .frame(minHeight: typeSize.isAccessibilitySize ? 120 : 160, maxHeight: typeSize.isAccessibilitySize ? 120 : 420)
                            .padding(.bottom, 10)
                    }
                    Text("Couldn’t load your club.")
                        .font(BrandTypography.fixed(size: min(titleSize, 54))).tracking(-0.9).displayLineHeight()
                        .foregroundStyle(theme.ink)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader).accessibilityFocused($titleFocused)
                    Text(store.isOffline ? "Check your connection and try again." : "CampuSync isn’t answering right now. Try again in a minute.")
                        .foregroundStyle(theme.supportingInk(contrast))
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 8)
                    AccountReply(message: reply).padding(.top, 14)
                    if actionsFollowText { actions.padding(.top, 14).padding(.bottom, 12) }
                }
                .frame(maxWidth: columns ? 440 : AccountLayout.columnWidth - 2 * AccountLayout.margin, alignment: .leading)
                .frame(maxWidth: .infinity)
                .frame(minHeight: area.size.height, alignment: spacious ? .center : .top)
                .padding(.horizontal, AccountLayout.margin)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if !actionsFollowText {
                actions
                    .padding(.horizontal, AccountLayout.margin).padding(.top, 14).padding(.bottom, 12)
                    .background(theme.canvas)
            }
        }
    }

    private var actions: some View {
        VStack(alignment: .leading, spacing: 4) {
            AccountAction("Try again", busyTitle: retrying ? "Trying again…" : nil, action: retry)
                .disabled(leaving).opacity(leaving ? 0.5 : 1)
                .padding(.bottom, 4)
            if store.loadedPass != nil { AccountTextAction("Show member pass", action: showPass) }
            // One at a time. Getting in would replace this screen before it could say that signing out failed.
            AccountTextAction("Sign out", busyTitle: leaving ? "Signing out…" : nil, action: signOut)
                .disabled(retrying).opacity(retrying ? 0.5 : 1)
        }
    }

    private func retry() {
        guard !retrying, !leaving else { return }
        retrying = true
        reply = nil
        Task {
            defer { retrying = false }
            await store.loadMembership(showingProgress: false)
            // Success replaces this screen.
            guard store.phase == .reconnect else { return }
            reply = store.isOffline ? .problem("Still no connection. Check your Wi‑Fi or cellular data.", strong: "Still no connection.")
                : .problem("Still no answer. Your clubs and messages are safe. Try again in a minute.", strong: "Still no answer.")
        }
    }

    private func signOut() {
        guard !leaving, !retrying else { return }
        leaving = true
        reply = nil
        Task {
            defer { leaving = false }
            do { try await store.leaveSession() }
            catch is CancellationError {}
            catch { reply = .problem("You’re still signed in. " + error.localizedDescription, strong: "You’re still signed in.") }
        }
    }
}
