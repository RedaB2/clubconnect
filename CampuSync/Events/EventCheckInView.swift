import SwiftUI

struct EventCheckInView: View {
    @Environment(\.brandTheme) private var theme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(ClubStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var entry = ""
    @State private var scanning = false
    @State private var typesCodeInstead = false
    @State private var submitting: Step?
    @State private var result: EventMemberStatus?
    @State private var lastCode: String?
    @State private var needs = AccountNeeds<Place>()
    @FocusState private var typing: Place?
    let event: ClubEvent

    private enum Place { case code, result }
    private enum Step { case lookUp, checkIn }

    private var missing: [AccountNeed<Place>] {
        if entry.communityTrimmed.isEmpty { return [.init(.code, "Type the member’s code first.", typing: .code)] }
        return MemberBarcode.normalizedCode(entry) == nil
            ? [.init(.code, "That isn’t a member code. It’s under the QR code on the member’s pass.", typing: .code)] : []
    }

    var body: some View {
        let need = needs.shown(missing)
        NavigationStack {
            AccountPage(title: "Check-in", detail: "Scan or type a member’s code to see their RSVP for this event.",
                        reply: needs.failure.map { .problem($0) }, typing: typing,
                        need: need, needs: result == nil ? nil : .result, attempt: needs.attempt, isBusy: submitting != nil) {
                HStack(spacing: 14) {
                    if !typeSize.isAccessibilitySize { EventDateTile(date: event.startsAt) }
                    VStack(alignment: .leading, spacing: 4) {
                        Text(event.title).font(.headline)
                        Text(event.location).font(.subheadline).foregroundStyle(theme.supportingInk(contrast))
                    }
                }
                .accessibilityElement(children: .combine)
                .accountCard()
                .padding(.top, 20)
                AccountTextField(label: "Member code", text: Binding(get: { entry }, set: {
                    entry = $0
                    result = nil; lastCode = nil; needs.failure = nil
                }), place: .code, focus: $typing, prompt: "0000-0000-0000-0000", need: need)
                    .textInputAutocapitalization(.characters).autocorrectionDisabled()
                    .submitLabel(.go).onSubmit(lookUp)
                    .padding(.top, 24)
                if let result { status(result).id(Place.result) }
            } actions: { actions }
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .sheet(isPresented: $scanning, onDismiss: {
                // Focus can only move here once the scanner is gone.
                if typesCodeInstead { typing = .code }
                typesCodeInstead = false
            }) {
                EventScannerSheet(typeCode: { typesCodeInstead = true }) { payload in
                    guard let code = MemberBarcode.code(in: payload) else {
                        result = nil; lastCode = nil
                        needs.failure = "That isn’t a CampuSync member pass."
                        return
                    }
                    entry = code
                    Task { await submit(code, admit: false) }
                }
            }
        }
    }

    /// The main button is the next step. Scanning stays one tap away in every state.
    @ViewBuilder private var actions: some View {
        let admits = result?.status == .going
        let looksUp = !admits && (typing == .code || (result == nil && !entry.communityTrimmed.isEmpty))
        VStack(alignment: .leading, spacing: 6) {
            if admits {
                AccountAction("Check in member", busyTitle: submitting == .checkIn ? "Checking in…" : nil) {
                    if let lastCode { Task { await submit(lastCode, admit: true) } }
                }
            } else if looksUp || submitting != nil {
                AccountAction("Look up member", busyTitle: submitting.map { $0 == .lookUp ? "Looking up…" : "Checking in…" }, action: lookUp)
            }
            if admits || looksUp { AccountTextAction("Scan member pass", action: scan) }
            else if submitting == nil { AccountAction("Scan member pass", action: scan) }
        }
    }

    private func status(_ result: EventMemberStatus) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            AccountHeading("Member status")
            VStack(alignment: .leading, spacing: 6) {
                Text(result.name).font(BrandTypography.title2)
                Text(result.kind.communityTitle).font(.subheadline).foregroundStyle(theme.supportingInk(contrast))
                Label(statusText(result.status), systemImage: result.status == .noRSVP ? "calendar.badge.minus" : "checkmark.circle.fill")
                    .font(.body.weight(.semibold)).foregroundStyle(theme.accent)
                    .accessibilityIdentifier("member-rsvp-status")
                    .padding(.top, 4)
            }
            .accountCard()
        }
    }

    private func scan() {
        guard canCheckIn() else { return }
        typing = nil
        scanning = true
    }

    private func lookUp() {
        if let need = needs.ask(missing) { typing = need.typing; return }
        guard let code = MemberBarcode.normalizedCode(entry) else { return }
        Task { await submit(code, admit: false) }
    }

    private func canCheckIn() -> Bool {
        if !store.isAdmin { needs.failure = "Only the owner and admins can check in members." }
        return store.isAdmin
    }

    private func statusText(_ status: EventMemberStatus.Status) -> String {
        switch status {
        case .going: "RSVP confirmed"
        case .noRSVP: "No RSVP for this event"
        case .alreadyCheckedIn: "Already checked in"
        case .checkedIn: "Checked in"
        }
    }

    @MainActor private func submit(_ code: String, admit: Bool) async {
        guard submitting == nil, canCheckIn() else { return }
        submitting = admit ? .checkIn : .lookUp
        typing = nil
        result = nil; lastCode = nil; needs.failure = nil
        defer { submitting = nil }
        do {
            let status = try await store.eventMemberStatus(eventID: event.id, code: code, admit: admit)
            result = status
            lastCode = code
            UIAccessibility.post(notification: .announcement, argument: status.name + ". " + statusText(status.status))
        } catch { needs.failure = error.localizedDescription }
    }
}
