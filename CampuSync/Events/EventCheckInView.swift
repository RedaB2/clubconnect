import SwiftUI

struct EventCheckInView: View {
    @Environment(\.brandTheme) private var theme
    @Environment(ClubStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var entry = ""
    @State private var scanning = false
    @State private var submitting = false
    @State private var result: EventMemberStatus?
    @State private var lastCode: String?
    @State private var problem: String?
    @FocusState private var focused: Bool
    let event: ClubEvent

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text(event.title).font(BrandTypography.title2)
                    Label(event.location, systemImage: "mappin").font(.subheadline).foregroundStyle(.secondary)
                }.listRowBackground(theme.surface)
                Section {
                    Button("Scan member pass", systemImage: "qrcode.viewfinder") { scanning = true }
                    TextField("Member code", text: Binding(get: { entry }, set: {
                        entry = $0
                        result = nil; lastCode = nil; problem = nil
                    }))
                        .textInputAutocapitalization(.characters).autocorrectionDisabled()
                        .focused($focused).submitLabel(.go).onSubmit { lookUp(entry) }
                    Button("Look up member") { lookUp(entry) }.disabled(entry.communityTrimmed.isEmpty)
                } footer: {
                    Text("Scan or enter the member’s code to see their RSVP for this event.")
                }.listRowBackground(theme.surface)
                if let result {
                    Section("Member status") {
                        Text(result.name).font(.headline)
                        LabeledContent("Membership", value: result.kind.communityTitle)
                        Label(statusText(result.status), systemImage: result.status == .noRSVP ? "calendar.badge.minus" : "checkmark.circle")
                            .accessibilityIdentifier("member-rsvp-status")
                        if result.status == .going, let code = lastCode {
                            Button("Check in member") { Task { await submit(code, admit: true) } }
                        }
                    }.listRowBackground(theme.surface)
                }
                if let problem { Section { Text(problem) }.listRowBackground(theme.surface) }
                if submitting { ProgressView() }
            }
            .disabled(!store.isAdmin || submitting)
            .brandListBackground().navigationTitle("Check-in").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .sheet(isPresented: $scanning) {
                EventScannerSheet { payload in
                    guard let code = MemberBarcode.code(in: payload) else { invalidCode(); return }
                    entry = code
                    Task { await submit(code, admit: false) }
                }
            }
        }
    }

    private func lookUp(_ entry: String) {
        guard let code = MemberBarcode.normalizedCode(entry) else { invalidCode(); return }
        Task { await submit(code, admit: false) }
    }

    private func invalidCode() {
        result = nil; lastCode = nil
        problem = "Enter a member code or scan a CampuSync member pass."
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
        guard store.isAdmin, !submitting else { return }
        submitting = true
        focused = false
        result = nil; lastCode = nil; problem = nil
        defer { submitting = false }
        do {
            let status = try await store.eventMemberStatus(eventID: event.id, code: code, admit: admit)
            result = status
            lastCode = code
            UIAccessibility.post(notification: .announcement, argument: status.name + ". " + statusText(status.status))
        } catch { problem = error.localizedDescription }
    }
}
