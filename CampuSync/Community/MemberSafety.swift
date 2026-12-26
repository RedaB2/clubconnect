import SwiftUI

extension Member {
    var named: NamedPerson { NamedPerson(id: id, name: name) }
    var firstName: String { name.split(whereSeparator: \.isWhitespace).first.map(String.init) ?? name }
}

extension View {
    /// Asks before blocking. Attach it to the control that opens it, because iPad points there.
    func asksToBlock(_ person: NamedPerson, in clubID: String, isPresented: Binding<Bool>,
                     onProblem: @escaping (String) -> Void) -> some View {
        modifier(BlockQuestion(person: person, clubID: clubID, isPresented: isPresented, onProblem: onProblem))
    }
}

private struct BlockQuestion: ViewModifier {
    @Environment(ClubStore.self) private var store
    let person: NamedPerson
    let clubID: String
    @Binding var isPresented: Bool
    let onProblem: (String) -> Void

    func body(content: Content) -> some View {
        content.confirmationDialog("Block \(person.name)?", isPresented: $isPresented, titleVisibility: .visible) {
            Button("Block", role: .destructive) {
                Task {
                    do { try await store.block(person, in: clubID) }
                    catch is CancellationError { return }
                    catch { onProblem(error.localizedDescription) }
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("You won’t get direct messages from each other, and you won’t see what they write in club chats. They aren’t told. They can still see your profile in clubs you share.")
        }
    }
}

/// Stands where someone could otherwise write to a person they blocked.
struct BlockedNotice: View {
    @Environment(ClubStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    let member: Member
    @State private var working = false
    @State private var problem: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(spacing: 12))
            layout {
                Text("You blocked \(member.firstName).")
                if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
                AccountTextAction("Unblock", busyTitle: working ? "Unblocking…" : nil) {
                    working = true
                    problem = nil
                    Task {
                        defer { working = false }
                        do { try await store.unblock(member.id) }
                        catch is CancellationError { return }
                        catch { problem = error.localizedDescription }
                    }
                }
                .accessibilityIdentifier("unblock-" + member.id)
            }
            .padding(.vertical, -4)
            .accountCard()
            AccountReply(message: problem.map { .problem($0) })
                .animation(AccountReply.animation(reduceMotion: reduceMotion), value: problem)
        }
    }
}

/// The end of someone else's profile: report, block and, for organizers, remove.
struct ProfileActions: View {
    @Environment(ClubStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let member: Member
    let club: Club
    @State private var blocking = false
    @State private var removing = false
    @State private var working = false
    @State private var problem: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                PostActions(post: ClubPost(kind: .profile, id: member.id, clubID: club.id, mine: false)) { actions in
                    AccountTextAction("Report profile") { actions.report?() }
                }
                if !store.isBlocked(member.id) {
                    Divider()
                    AccountTextAction("Block \(member.firstName)") { problem = nil; blocking = true }
                        .asksToBlock(member.named, in: club.id, isPresented: $blocking) { problem = $0 }
                }
                if store.club.id == club.id, store.canRemove(member) {
                    Divider()
                    AccountTextAction("Remove from \(club.name)", busyTitle: working ? "Removing…" : nil) { problem = nil; removing = true }
                        .accessibilityIdentifier("remove-member")
                        .confirmationDialog("Remove \(member.name) from \(club.name)?", isPresented: $removing, titleVisibility: .visible) {
                            Button("Remove", role: .destructive, action: remove)
                            Button("Cancel", role: .cancel) {}
                        } message: {
                            Text("Their RSVPs, votes and messages in this club are deleted. They can only come back if an organizer lets them.")
                        }
                }
            }
            .padding(.vertical, -8)
            .accountCard()
            AccountReply(message: problem.map { .problem($0) })
                .animation(AccountReply.animation(reduceMotion: reduceMotion), value: problem)
        }
    }

    private func remove() {
        guard !working else { return }
        working = true
        Task {
            defer { working = false }
            do {
                try await store.remove(member)
                dismiss()
            } catch is CancellationError { return }
            catch { problem = error.localizedDescription }
        }
    }
}

struct BlockedPeopleView: View {
    @Environment(ClubStore.self) private var store

    var body: some View {
        RestoreList(title: "Blocked people",
                    detail: "You won’t get direct messages from each other, and you won’t see what they write in club chats.",
                    empty: "You haven’t blocked anyone. To block someone, open their profile.",
                    action: "Unblock", busyAction: "Unblocking…") { try await store.blockedPeople() } restore: { try await store.unblock($0.id) }
            // It concerns every club, so none of them lends it a color.
            .brandScope()
    }
}

struct RemovedPeopleView: View {
    @Environment(ClubStore.self) private var store
    let club: Club

    var body: some View {
        RestoreList(title: "Removed members",
                    detail: "They can’t join \(club.name) again until you let them. Alumni ask to join instead, so they aren’t listed here.",
                    empty: "Nobody has been removed. To remove someone, open their profile in People.",
                    action: "Let back in", busyAction: "Saving…") { try await store.removedPeople() } restore: { try await store.readmit($0.id) }
            .brandScope(club)
    }
}

/// People who were blocked or removed, each with the button that takes it back.
private struct RestoreList: View {
    @Environment(\.brandTheme) private var theme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.dismiss) private var dismiss
    @Environment(ClubStore.self) private var store
    let title: String
    let detail: String
    let empty: String
    let action: String
    let busyAction: String
    let load: () async throws -> [NamedPerson]
    let restore: (NamedPerson) async throws -> Void
    @State private var people: [NamedPerson]?
    @State private var working: String?
    @State private var problem: String?

    var body: some View {
        NavigationStack {
            AccountPage(title: title, detail: people?.isEmpty == true ? "" : detail, reply: problem.map { .problem($0) }) {
                if let people {
                    if people.isEmpty {
                        Text(empty).foregroundStyle(theme.supportingInk(contrast)).padding(.top, 8)
                    } else {
                        LazyVStack(alignment: .leading, spacing: 6) {
                            ForEach(people) { person in
                                if person.id != people.first?.id { Divider() }
                                row(person)
                            }
                        }
                        .accountCard().padding(.top, 20)
                    }
                } else if problem == nil {
                    ProgressView("Loading…").tint(theme.accent).padding(.top, 28)
                } else {
                    AccountTextAction("Try again") { Task { await reload() } }.padding(.top, 14)
                }
            } actions: {}
            .refreshable { await reload() }
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .task { await reload() }
        }
    }

    private func row(_ person: NamedPerson) -> some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(spacing: 12))
        return layout {
            HStack(spacing: 12) {
                MemberPortrait(name: person.name, imageData: store.members.first { $0.id == person.id }?.photoData, diameter: 42)
                Text(person.name).font(.headline).foregroundStyle(theme.ink)
            }
            .accessibilityElement(children: .combine)
            if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
            AccountTextAction(action, busyTitle: working == person.id ? busyAction : nil) { giveBack(person) }
                .accessibilityLabel(action + ", " + person.name)
        }
    }

    private func reload() async {
        do {
            people = try await load()
            problem = nil
        } catch is CancellationError { return }
        catch { if !Task.isCancelled { problem = error.localizedDescription } }
    }

    private func giveBack(_ person: NamedPerson) {
        guard working == nil else { return }
        working = person.id
        problem = nil
        Task {
            defer { working = nil }
            do {
                try await restore(person)
                people?.removeAll { $0.id == person.id }
            } catch is CancellationError { return }
            catch { problem = error.localizedDescription }
        }
    }
}
