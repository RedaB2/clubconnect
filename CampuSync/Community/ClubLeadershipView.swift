import SwiftUI

struct ClubLeadershipView: View {
    @Environment(ClubStore.self) private var store
    @Environment(\.brandTheme) private var theme
    @Environment(\.dismiss) private var dismiss
    let club: Club
    @State private var leadership: ClubGovernance?
    @State private var busy = false
    @State private var failure: String?
    @State private var decision: Confirmation?

    private enum Confirmation {
        case offer(Member), accept(OwnershipOffer), close, stepDown

        var title: String {
            switch self {
            case .offer(let member): "Offer ownership to " + member.name + "?"
            case .accept: "Accept full ownership of this club?"
            case .close: "Permanently close this club?"
            case .stepDown: "Step down as admin?"
            }
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Group {
                    Section { Text(club.name).font(BrandTypography.title2) }
                    if let leadership, store.club.id == club.id {
                        roles(leadership)
                        board(leadership)
                        transfer(leadership)
                        if leadership.canClose {
                            Section {
                                Button("Close club permanently", role: .destructive) { decision = .close }
                            } footer: {
                                Text("As the only member, you can close the club and remove its events, tickets, and membership requests.")
                            }
                        }
                    } else if failure == nil {
                        ProgressView("Loading leadership…")
                    }
                    if let failure {
                        Section {
                            Text(failure)
                            Button("Try again") { Task { await reload() } }
                        }
                    }
                }.listRowBackground(theme.surface)
            }
            .disabled(busy)
            .brandListBackground()
            .navigationTitle("Club leadership")
            .navigationBarTitleDisplayMode(.inline)
            .refreshable { await reload() }
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() }.disabled(busy) } }
            .task {
                do {
                    if store.club.id != club.id { try await store.selectClub(club.id) }
                    try Task.checkCancellation()
                    await reload()
                } catch is CancellationError { return }
                catch { failure = error.localizedDescription }
            }
            .onChange(of: store.club.id) { previous, current in
                if previous == club.id && current != club.id { dismiss() }
            }
            .confirmationDialog(decision?.title ?? "Confirm", isPresented: Binding(get: { decision != nil }, set: { if !$0 { decision = nil } }),
                                titleVisibility: .visible, presenting: decision) { action in
                switch action {
                case .offer(let member): Button("Offer ownership") { update(.offer(member.id)) }
                case .accept(let offer): Button("Become owner") { update(.respond(offer.id, accept: true)) }
                case .close: Button("Permanently close club", role: .destructive) {
                    perform { try await store.closeOwnedClub(club.id); dismiss() }
                }
                case .stepDown: Button("Step down", role: .destructive) {
                    perform { try await store.stepDown(in: club.id); await reload() }
                }
                }
                Button("Cancel", role: .cancel) {}
            }
        }
        .brandScope(club)
        .interactiveDismissDisabled(busy)
    }

    @ViewBuilder private func roles(_ roles: ClubGovernance) -> some View {
        Section("Club owner") {
            if let id = roles.ownerID { Text(name(for: id)) }
            else { Text("No owner assigned") }
        }
        Section {
            ForEach(roles.adminIDs, id: \.self) { id in
                HStack {
                    Text(name(for: id))
                    Spacer()
                    if roles.canManage && store.me.effectiveKind() == .student {
                        Button("Remove", role: .destructive) { update(.remove(id)) }.accessibilityLabel("Remove admin " + name(for: id))
                    }
                }
            }
            if roles.adminIDs.isEmpty { Text("No additional admins").foregroundStyle(.secondary) }
            if roles.canManage && store.me.effectiveKind() == .student && roles.adminIDs.count < 2 {
                let choices = candidates(roles).filter { !roles.adminIDs.contains($0.id) }
                if !choices.isEmpty {
                    NavigationLink {
                        CandidateList(title: "Add admin", members: choices) { update(.appoint($0.id)) }
                    } label: {
                        Label("Add admin", systemImage: "person.badge.plus")
                    }
                }
            }
            if roles.adminIDs.contains(store.me.id) {
                Button("Step down as admin", role: .destructive) { decision = .stepDown }
            }
        } header: { Text("Admins (\(roles.adminIDs.count)/2)") }
        footer: { Text("Admins manage events, admissions, and club settings. The owner appoints admins and chooses the next owner.") }
    }

    @ViewBuilder private func board(_ roles: ClubGovernance) -> some View {
        let boardIDs = roles.eBoardIDs ?? []
        let canAppoint = roles.canManage && store.me.effectiveKind() == .student
        Section {
            if boardIDs.isEmpty { Text("No e-board members yet").foregroundStyle(.secondary) }
            ForEach(boardIDs, id: \.self) { id in
                HStack {
                    Text(name(for: id))
                    Spacer()
                    if canAppoint {
                        Button("Remove", role: .destructive) { update(.setBoard(id, enabled: false)) }
                            .accessibilityLabel("Remove e-board member " + name(for: id))
                    }
                }
            }
            if canAppoint {
                let choices = candidates(roles).filter { !roles.adminIDs.contains($0.id) && !boardIDs.contains($0.id) }
                if !choices.isEmpty {
                    NavigationLink {
                        CandidateList(title: "Add e-board member", members: choices) { update(.setBoard($0.id, enabled: true)) }
                    } label: { Label("Add e-board member", systemImage: "person.badge.plus") }
                }
            }
        } header: { Text("E-board") } footer: {
            Text("E-board members can post club announcements and have a title on their profile. Event and membership management stays with the owner and admins.")
        }
    }

    @ViewBuilder private func transfer(_ roles: ClubGovernance) -> some View {
        if let offer = roles.pendingTransfer, offer.toID == store.me.id {
            Section("Ownership offer") {
                Text(name(for: offer.fromID) + " invited you to become the owner of " + club.name + ".")
                if store.me.effectiveKind() == .student {
                    Button("Accept ownership") { decision = .accept(offer) }
                        .accessibilityIdentifier("review-ownership-accept")
                }
                Button("Decline offer", role: .destructive) { update(.respond(offer.id, accept: false)) }
            }
        }
        if roles.canManage {
            Section {
                if let offer = roles.pendingTransfer {
                    Text("Waiting for " + name(for: offer.toID) + " to accept.")
                    Button("Cancel ownership offer", role: .destructive) { update(.cancel) }
                } else {
                    let people = candidates(roles)
                    if people.isEmpty {
                        Text("Invite a current student with a verified USC address to join this club, then offer them ownership.")
                        if store.club.admissionsOpen == false {
                            Button("Reopen admissions") {
                                perform { try await store.reopenAdmissions(for: club.id); await reload() }
                            }
                        }
                    } else {
                        Menu("Choose successor", systemImage: "person.2") {
                            ForEach(people) { member in Button(member.name) { decision = .offer(member) } }
                        }
                    }
                }
            } header: { Text("Transfer ownership") }
            footer: {
                if store.me.effectiveKind() == .alumni {
                    Text("Your graduation term has ended. Choose a current student to take over. They gain full ownership when they accept.")
                } else {
                    Text("You can offer ownership at any time. When the student accepts, they become the owner and you return to regular membership.")
                }
            }
        }
    }

    private func candidates(_ roles: ClubGovernance) -> [Member] {
        let ids = Set(roles.eligibleIDs)
        return store.members.filter { $0.id != roles.ownerID && ids.contains($0.id) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    private func name(for id: String) -> String {
        store.members.first { $0.id == id }?.name ?? "Club member"
    }

    private func reload() async {
        do {
            guard store.club.id == club.id else { dismiss(); return }
            leadership = try await store.governance(for: club.id)
            failure = nil
        } catch is CancellationError { return }
        catch { failure = error.localizedDescription }
    }

    private func update(_ action: LeadershipAction) {
        perform { leadership = try await store.updateLeadership(action, clubID: club.id) }
    }

    private func perform(_ operation: @escaping @MainActor () async throws -> Void) {
        guard !busy else { return }
        busy = true
        failure = nil
        Task {
            defer { busy = false }
            do { try await operation() }
            catch {
                let message = error.localizedDescription
                await reload()
                failure = message
            }
        }
    }
}

private struct CandidateList: View {
    let title: String
    @Environment(\.dismiss) private var dismiss
    let members: [Member]
    let choose: (Member) -> Void
    @State private var search = ""

    var body: some View {
        List(members.filter { search.isEmpty || $0.name.localizedStandardContains(search) }) { member in
            Button(member.name) {
                dismiss()
                choose(member)
            }
        }
        .navigationTitle(title)
        .searchable(text: $search, prompt: "Find a student")
    }
}

private struct ClubLeadershipPrompts: ViewModifier {
    @Environment(ClubStore.self) private var store
    @State private var reviewing: Club?

    func body(content: Content) -> some View {
        content
            .safeAreaInset(edge: .top, spacing: 0) {
                if store.phase == .community {
                    TimelineView(.periodic(from: .now, by: 60)) { context in
                        let entries = store.catalog.filter { reason(for: $0, now: context.date) != nil }
                        if entries.count == 1, let entry = entries.first, let reason = reason(for: entry, now: context.date) {
                            Button { reviewing = entry.club } label: {
                                Label(entry.club.name + " · " + reason, systemImage: "person.2.badge.gearshape")
                            }.buttonStyle(.bordered).padding(.horizontal).padding(.vertical, 3)
                        } else if entries.count > 1 {
                            Menu("Review club leadership (\(entries.count))", systemImage: "person.2.badge.gearshape") {
                                ForEach(entries) { entry in
                                    Button(entry.club.name + " · " + (reason(for: entry, now: context.date) ?? "")) { reviewing = entry.club }
                                }
                            }.buttonStyle(.bordered).padding(.vertical, 3)
                        }
                    }
                }
            }
            .sheet(item: $reviewing) { ClubLeadershipView(club: $0) }
            .onChange(of: store.phase) { _, phase in if phase != .community { reviewing = nil } }
    }

    private func reason(for entry: ClubListing, now: Date) -> String? {
        if entry.incomingOwnership == true { return "Review ownership offer" }
        guard entry.isOwner == true else { return nil }
        let cutoff = store.me.graduationCutoff
        let due = entry.needsSuccession == true || cutoff.map { $0 <= now } == true
        let soon = cutoff.map { GraduationTerm.isHandoffApproaching(cutoff: $0, at: now) } == true
        guard due || soon else { return nil }
        if entry.outgoingOwnership == true { return "Ownership offer pending" }
        return due ? "Choose your successor" : "Plan your graduation handoff"
    }
}

extension View {
    func clubLeadershipPrompts() -> some View { modifier(ClubLeadershipPrompts()) }
}
