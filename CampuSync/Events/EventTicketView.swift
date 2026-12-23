import PassKit
import SwiftUI

struct EventTicketView: View {
    @Environment(ClubStore.self) private var store
    @Environment(\.brandTheme) private var theme
    @Environment(\.dismiss) private var dismiss
    @State private var cancelling = false
    @State private var saving = false
    @State private var failure: String?
    let eventID: String

    var body: some View {
        NavigationStack {
            ScrollView {
                if let event = store.events.first(where: { $0.id == eventID }),
                   let ticket = store.tickets.first(where: { $0.eventID == eventID }) {
                    VStack(spacing: 14) {
                        Label(event.canceledAt != nil ? "Event canceled" : (ticket.checkedIn ? "Checked in" : "Going"),
                              systemImage: event.canceledAt == nil ? "checkmark.circle.fill" : "calendar.badge.minus")
                            .font(.subheadline.weight(.semibold)).foregroundStyle(theme.accent)
                        Text(event.title).font(BrandTypography.title).multilineTextAlignment(.center)
                        Text(event.startsAt.formatted(date: .abbreviated, time: .shortened))
                        Text(event.location).foregroundStyle(.secondary)
                        if event.canceledAt == nil, event.endsAt > .now, !ticket.checkedIn {
                            NavigationLink { MemberPassContent().navigationTitle("Member pass") } label: {
                                Label("Show member pass", systemImage: "qrcode")
                            }.buttonStyle(.borderedProminent)
                            Button("Cancel RSVP", role: .destructive) { cancelling = true }.disabled(saving)
                        }
                    }
                    .padding(24).frame(maxWidth: 460)
                    .background(theme.surface, in: RoundedRectangle(cornerRadius: 24)).padding()
                } else {
                    ContentUnavailableView("RSVP unavailable", systemImage: "calendar")
                }
            }
            .frame(maxWidth: .infinity)
            .refreshable { await store.refresh() }
            .background(theme.canvas)
            .navigationTitle("Your RSVP").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            .confirmationDialog("Cancel your RSVP?", isPresented: $cancelling, titleVisibility: .visible) {
                Button("Cancel RSVP", role: .destructive) {
                    Task {
                        saving = true
                        defer { saving = false }
                        do { try await store.setRSVP(eventID: eventID, attending: false); dismiss() }
                        catch { failure = error.localizedDescription }
                    }
                }
                Button("Keep RSVP", role: .cancel) {}
            } message: { Text("This releases your place at the event. You’ll keep your member pass.") }
            .alert("RSVP update failed", isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {
                Button("OK", role: .cancel) {}
            } message: { Text(failure ?? "") }
        }
    }
}

struct MemberPassView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            MemberPassContent()
                .navigationTitle("Member pass").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }
}

private struct MemberPassContent: View {
    @Environment(ClubStore.self) private var store
    @Environment(\.brandTheme) private var theme
    @State private var pass: MemberPass?
    @State private var error: String?
    @State private var loadingWallet = false
    @State private var walletError: String?
    @State private var walletSheet: WalletSheet?

    var body: some View {
        ScrollView {
            if let pass {
                VStack(spacing: 16) {
                    Label("CampuSync member", systemImage: "person.crop.rectangle")
                        .font(.subheadline.weight(.semibold)).foregroundStyle(theme.accent)
                    Text(pass.name).font(BrandTypography.title).multilineTextAlignment(.center)
                    if let qr = MemberBarcode.image(payload: MemberBarcode.payload(code: pass.code)) {
                        Image(decorative: qr, scale: 1).interpolation(.none).resizable().scaledToFit()
                            .frame(maxWidth: 202).padding(20)
                            .background(.white, in: RoundedRectangle(cornerRadius: 12))
                            .accessibilityHidden(true)
                    }
                    Text(pass.displayCode).font(.system(.headline, design: .monospaced))
                        .textSelection(.enabled).accessibilityIdentifier("member-pass-code")
                    Text("Show this code at any of your club events. The organizer can look up your RSVP and check you in.")
                        .font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    if store.isPreview || !PKAddPassesViewController.canAddPasses() {
                        Text(store.isPreview ? "This sample pass works in the demo. Sign in to add your personal member pass to Apple Wallet."
                             : "Open this pass on a compatible iPhone to add it to Apple Wallet.")
                            .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
                            .accessibilityIdentifier("wallet-status")
                    } else {
                        WalletButton { Task { await openWallet() } }
                            .frame(width: 168, height: 50).disabled(loadingWallet)
                            .accessibilityLabel("Add to Apple Wallet").accessibilityIdentifier("add-member-to-wallet")
                        if loadingWallet { ProgressView("Preparing pass").font(.footnote) }
                    }
                }
                .padding(24).frame(maxWidth: 460)
                .background(theme.surface, in: RoundedRectangle(cornerRadius: 24)).padding()
            } else if let error {
                ContentUnavailableView {
                    Label("Member pass unavailable", systemImage: "qrcode")
                } description: { Text(error) } actions: { Button("Try again") { Task { await load() } } }
            } else { ProgressView("Loading member pass").padding() }
        }
        .frame(maxWidth: .infinity).background(theme.canvas)
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
        .sheet(item: $walletSheet) { sheet in WalletPassPresenter(controller: sheet.controller) }
        .alert("Couldn’t open Wallet", isPresented: Binding(get: { walletError != nil }, set: { if !$0 { walletError = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(walletError ?? "") }
    }

    private func load() async {
        error = nil
        do { pass = try await store.memberPass() }
        catch { self.error = error.localizedDescription }
    }

    @MainActor private func openWallet() async {
        guard !loadingWallet else { return }
        loadingWallet = true
        defer { loadingWallet = false }
        do {
            let data = try await store.memberWalletPass()
            let pass = try PKPass(data: data)
            guard let controller = PKAddPassesViewController(pass: pass) else {
                throw ClubFailure("Wallet could not open the pass.")
            }
            walletSheet = WalletSheet(controller: controller)
        } catch { walletError = error.localizedDescription }
    }
}

private struct WalletSheet: Identifiable {
    let id = UUID()
    let controller: PKAddPassesViewController
}

private struct WalletButton: UIViewRepresentable {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.isEnabled) private var isEnabled
    let action: () -> Void

    func makeUIView(context: Context) -> PKAddPassButton {
        let button = PKAddPassButton(addPassButtonStyle: colorScheme == .dark ? .blackOutline : .black)
        button.addAction(UIAction { _ in action() }, for: .touchUpInside)
        return button
    }

    func updateUIView(_ button: PKAddPassButton, context: Context) {
        button.addPassButtonStyle = colorScheme == .dark ? .blackOutline : .black
        button.isEnabled = isEnabled
    }
}

private struct WalletPassPresenter: UIViewControllerRepresentable {
    @Environment(\.dismiss) private var dismiss
    let controller: PKAddPassesViewController

    final class Coordinator: NSObject, PKAddPassesViewControllerDelegate {
        let dismiss: () -> Void
        init(_ dismiss: @escaping () -> Void) { self.dismiss = dismiss }
        func addPassesViewControllerDidFinish(_ controller: PKAddPassesViewController) { dismiss() }
    }

    func makeCoordinator() -> Coordinator { Coordinator { dismiss() } }
    func makeUIViewController(context: Context) -> PKAddPassesViewController {
        controller.delegate = context.coordinator
        return controller
    }

    func updateUIViewController(_ controller: PKAddPassesViewController, context: Context) {}
}
