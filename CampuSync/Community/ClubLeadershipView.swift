import SwiftUI

struct ClubLeadershipView: View {
    @Environment(ClubStore.self) private var store
    @Environment(\.brandTheme) private var theme
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let club: Club
    @State private var leadership: ClubGovernance?
    @State private var busy = false
    @State private var failure: String?
    @State private var attempt = 0
    @State private var decision: Confirmation?

    private enum Place { case failure }

    private enum Confirmation {
        case remove(String, name: String, fromBoard: Bool), accept(OwnershipOffer), close, stepDown

        var title: String {
            switch self {
            case .remove(_, let name, let fromBoard): fromBoard ? "Remove \(name) from the e-board?" : "Remove \(name) as admin?"
            case .accept: "Accept full ownership of this club?"
            case .close: "Permanently close this club?"
            case .stepDown: "Step down as admin?"
            }
        }

        var message: String {
            if case .remove = self { "They stay a member of the club." } else { "" }
        }

        /// The button that asks. The dialog points at it.
        var source: String {
            switch self {
            case .remove(let id, _, let fromBoard): (fromBoard ? "board-" : "admin-") + id
            case .accept: "accept"
            case .close: "close"
            case .stepDown: "step-down"
            }
        }
    }

    var body: some View {
        NavigationStack {
            AccountPage(title: "Club leadership", detail: club.name, typing: nil,
                        needs: failure == nil ? nil : Place.failure, isBusy: busy) {
                if let leadership, store.club.id == club.id {
                    offer(leadership)
                    roles(leadership)
                    board(leadership)
                    transfer(leadership)
                    if leadership.canClose {
                        AccountHeading("Close club")
                        ask(.close) { AccountTextAction("Close club permanently", action: $0) }
                        AccountNote("As the only member, you can close the club and remove its events, tickets, and membership requests.")
                    }
                } else if failure == nil {
                    ProgressView("Loading leadership…").tint(theme.accent).padding(.top, 28)
                }
                VStack(alignment: .leading, spacing: 4) {
                    AccountReply(message: failure.map { .problem($0) })
                        .animation(AccountReply.animation(reduceMotion: reduceMotion), value: failure)
                    if failure != nil {
                        AccountTextAction("Try again") {
                            failure = nil
                            attempt += 1
                        }
                    }
                }
                .padding(.top, 20)
                .id(Place.failure)
            } actions: {}
            .refreshable { await load() }
            .toolbar {
                if busy { ToolbarItem(placement: .topBarLeading) { ProgressView().accessibilityLabel("Saving") } }
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() }.disabled(busy) }
            }
            .task(id: attempt) { await load() }
            .onChange(of: store.club.id) { previous, current in
                if previous == club.id && current != club.id { dismiss() }
            }
        }
        .brandScope(club)
        .interactiveDismissDisabled(busy)
    }

    private func ask(_ question: Confirmation, @ViewBuilder button: (@escaping () -> Void) -> some View) -> some View {
        button { decision = question }
            .confirmationDialog(question.title, isPresented: Binding(get: { decision?.source == question.source }, set: { if !$0 { decision = nil } }),
                                titleVisibility: .visible) {
                switch question {
                case .remove(let id, _, let fromBoard):
                    Button(fromBoard ? "Remove from e-board" : "Remove admin", role: .destructive) {
                        update(fromBoard ? .setBoard(id, enabled: false) : .remove(id))
                    }
                case .accept(let offer): Button("Become owner") { update(.respond(offer.id, accept: true)) }
                case .close: Button("Permanently close club", role: .destructive) {
                    perform { try await store.closeOwnedClub(club.id); dismiss() }
                }
                case .stepDown: Button("Step down", role: .destructive) {
                    perform { try await store.stepDown(in: club.id); await reload() }
                }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                if !question.message.isEmpty { Text(question.message) }
            }
    }

    @ViewBuilder private func offer(_ roles: ClubGovernance) -> some View {
        if let offer = roles.pendingTransfer, offer.toID == store.me.id {
            AccountHeading("Ownership offer")
            VStack(alignment: .leading, spacing: 14) {
                Text(name(for: offer.fromID) + " invited you to become the owner of " + club.name + ".")
                if store.me.effectiveKind() == .student {
                    ask(.accept(offer)) { AccountAction("Accept ownership", action: $0).accessibilityIdentifier("review-ownership-accept") }
                }
                AccountTextAction("Decline offer") { update(.respond(offer.id, accept: false)) }
            }
            .accountCard()
        }
    }

    @ViewBuilder private func roles(_ roles: ClubGovernance) -> some View {
        let canAppoint = roles.canManage && store.me.effectiveKind() == .student
        AccountHeading("Club owner")
        people([roles.ownerID].compactMap { $0 }, none: "No owner assigned")
        AccountHeading("Admins (\(roles.adminIDs.count)/2)")
        people(roles.adminIDs, none: "No additional admins", canRemove: canAppoint)
        if canAppoint && roles.adminIDs.count < 2 {
            let choices = candidates(roles).filter { !roles.adminIDs.contains($0.id) }
            if !choices.isEmpty {
                NavigationLink {
                    CandidateList(title: "Add admin", members: choices) { update(.appoint($0.id)) }
                } label: { AccountRowLabel(title: "Add admin", systemImage: "person.badge.plus") }
                    .buttonStyle(.plain).padding(.top, 10)
            }
        }
        if roles.adminIDs.contains(store.me.id) {
            ask(.stepDown) { AccountTextAction("Step down as admin", action: $0) }.padding(.top, 6)
        }
        AccountNote("Admins manage events, admissions, and club settings. The owner appoints admins and chooses the next owner.")
    }

    @ViewBuilder private func board(_ roles: ClubGovernance) -> some View {
        let boardIDs = roles.eBoardIDs ?? []
        let canAppoint = roles.canManage && store.me.effectiveKind() == .student
        AccountHeading("E-board")
        people(boardIDs, none: "No e-board members yet", canRemove: canAppoint, fromBoard: true)
        if canAppoint {
            let choices = candidates(roles).filter { !roles.adminIDs.contains($0.id) && !boardIDs.contains($0.id) }
            if !choices.isEmpty {
                NavigationLink {
                    CandidateList(title: "Add e-board member", members: choices) { update(.setBoard($0.id, enabled: true)) }
                } label: { AccountRowLabel(title: "Add e-board member", systemImage: "person.badge.plus") }
                    .buttonStyle(.plain).padding(.top, 10)
            }
        }
        AccountNote("E-board members can post club announcements and have a title on their profile. Event and membership management stays with the owner and admins.")
    }

    @ViewBuilder private func transfer(_ roles: ClubGovernance) -> some View {
        if roles.canManage {
            AccountHeading("Transfer ownership")
            if let offer = roles.pendingTransfer {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Waiting for " + name(for: offer.toID) + " to accept.")
                    AccountTextAction("Cancel ownership offer") { update(.cancel) }
                }
                .accountCard()
            } else {
                let people = candidates(roles)
                if people.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Invite a current student with a verified USC address to join this club, then offer them ownership.")
                        if store.club.admissionsOpen == false {
                            AccountTextAction("Reopen admissions") {
                                perform { try await store.reopenAdmissions(for: club.id); await reload() }
                            }
                        }
                    }
                    .accountCard()
                } else {
                    NavigationLink {
                        CandidateList(title: "Choose successor", members: people,
                                      question: { "Offer ownership to " + $0.name + "?" }, confirmation: "Offer ownership") { update(.offer($0.id)) }
                    } label: { AccountRowLabel(title: "Choose successor", systemImage: "person.2") }
                        .buttonStyle(.plain)
                }
            }
            AccountNote(store.me.effectiveKind() == .alumni
                ? "Your graduation term has ended. Choose a current student to take over. They gain full ownership when they accept."
                : "You can offer ownership at any time. When the student accepts, they become the owner and you return to regular membership.")
        }
    }

    /// Only the Remove button acts. The rest of a row is not a control.
    private func people(_ ids: [String], none: String, canRemove: Bool = false, fromBoard: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if ids.isEmpty { Text(none).foregroundStyle(theme.supportingInk(contrast)) }
            ForEach(ids, id: \.self) { id in
                if id != ids.first { Divider() }
                let row = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(spacing: 12))
                row {
                    if let member = store.members.first(where: { $0.id == id }) { DirectoryPersonRow(member: member) }
                    else { Text(name(for: id)).font(.headline) }
                    if canRemove {
                        if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
                        ask(.remove(id, name: name(for: id), fromBoard: fromBoard)) {
                            AccountTextAction("Remove", action: $0)
                                .accessibilityLabel((fromBoard ? "Remove e-board member " : "Remove admin ") + name(for: id))
                        }
                    }
                }
            }
        }
        .accountCard()
    }

    private func candidates(_ roles: ClubGovernance) -> [Member] {
        let ids = Set(roles.eligibleIDs)
        return store.members.filter { $0.id != roles.ownerID && ids.contains($0.id) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    private func name(for id: String) -> String {
        store.members.first { $0.id == id }?.name ?? "Club member"
    }

    /// Opens this club first when another one is selected, so trying again repeats a switch that failed.
    private func load() async {
        do {
            if store.club.id != club.id { try await store.selectClub(club.id) }
            try Task.checkCancellation()
            await reload()
        } catch {
            if !Task.isCancelled, !(error is CancellationError) { failure = error.localizedDescription }
        }
    }

    /// Never switches clubs. Someone who opened another club meanwhile meant to leave this one.
    private func reload() async {
        guard store.club.id == club.id else { return }
        do {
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
    @Environment(\.brandTheme) private var theme
    @Environment(\.dismiss) private var dismiss
    let title: String
    let members: [Member]
    /// Asks before choosing, for a choice that is hard to take back.
    var question: ((Member) -> String)?
    var confirmation = ""
    let choose: (Member) -> Void
    @State private var search = ""
    @State private var asking: Member?

    var body: some View {
        let query = search.communityTrimmed
        let matches = members.filter { query.isEmpty || $0.name.localizedStandardContains(query) }
        List {
            ForEach(matches) { member in
                Button {
                    if question == nil { pick(member) } else { asking = member }
                } label: {
                    DirectoryPersonRow(member: member)
                        .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .confirmationDialog(question?(member) ?? title, isPresented: Binding(get: { asking?.id == member.id }, set: { if !$0 { asking = nil } }),
                                    titleVisibility: .visible) {
                    Button(confirmation) { pick(member) }
                    Button("Cancel", role: .cancel) {}
                }
                .listRowBackground(theme.surface)
            }
        }
        .brandListBackground()
        .overlay {
            if matches.isEmpty {
                ContentUnavailableView {
                    Label("No students found", systemImage: "person.2").font(BrandTypography.title2)
                } description: {
                    Text("Nobody here matches “\(query)”. Only current students in this club can be chosen.")
                }
                .foregroundStyle(theme.ink)
            }
        }
        .navigationTitle(title).navigationBarTitleDisplayMode(.inline)
        .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: "Find a student")
    }

    private func pick(_ member: Member) {
        dismiss()
        choose(member)
    }
}

/// Asks someone to answer an ownership offer or plan a handoff. It sits in the feed, so it never covers
/// navigation, and it covers every club, whichever one is selected.
struct ClubLeadershipReminder: View {
    @Environment(ClubStore.self) private var store
    @Environment(\.brandTheme) private var theme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.dynamicTypeSize) private var typeSize
    let now: Date
    let review: (Club) -> Void

    var body: some View {
        let entries = store.catalog.filter { reason(for: $0) != nil }
        if !entries.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                Label(entries.count == 1 ? "Club leadership" : "Club leadership (\(entries.count))", systemImage: "person.2.fill")
                    .font(.subheadline.weight(.semibold)).foregroundStyle(theme.accent)
                    .accessibilityAddTraits(.isHeader)
                ForEach(entries) { entry in
                    if entry.id != entries.first?.id { Divider() }
                    Button { review(entry.club) } label: { row(entry, reason: reason(for: entry) ?? "") }
                        .buttonStyle(.plain)
                        .accessibilityLabel(entry.club.name + " · " + (reason(for: entry) ?? ""))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading).padding(18)
            .background(theme.wash, in: .rect(cornerRadius: 22))
        }
    }

    private func row(_ entry: ClubListing, reason: String) -> some View {
        HStack(spacing: 12) {
            if !typeSize.isAccessibilitySize { ClubBadge(club: entry.club, side: 42) }
            VStack(alignment: .leading, spacing: 3) {
                Text(reason).font(BrandTypography.title3).foregroundStyle(theme.ink)
                Text(entry.club.name).font(.subheadline).foregroundStyle(theme.supportingInk(contrast))
            }
            .multilineTextAlignment(.leading)
            Spacer(minLength: 0)
            Image(systemName: "chevron.forward").font(.footnote.weight(.semibold)).foregroundStyle(theme.accent)
        }
        .frame(minHeight: 44)
        .contentShape(Rectangle())
    }

    private func reason(for entry: ClubListing) -> String? {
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
