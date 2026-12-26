import SwiftUI

/// Who has an RSVP and who has arrived, for the people who can check members in.
struct EventAttendeesView: View {
    @Environment(ClubStore.self) private var store
    @Environment(\.brandTheme) private var theme
    @Environment(\.dismiss) private var dismiss
    let event: ClubEvent
    @State private var people: [EventAttendee]?
    @State private var problem: String?
    @State private var search = ""

    var body: some View {
        let query = search.communityTrimmed
        let matches = (people ?? []).filter { query.isEmpty || $0.name.localizedStandardContains(query) }
        let arrived = matches.filter(\.checkedIn)
        let expected = matches.filter { !$0.checkedIn }
        NavigationStack {
            List {
                if let problem {
                    VStack(alignment: .leading, spacing: 6) {
                        AccountReply(message: .problem(problem))
                        AccountTextAction("Try again") { Task { await load() } }
                    }
                    .listRowBackground(Color.clear).listRowInsets(EdgeInsets()).listRowSeparator(.hidden)
                }
                section(arrived.isEmpty ? "Going" : event.endsAt > .now ? "Not here yet" : "Didn’t check in", expected)
                section("Checked in", arrived)
            }
            .brandListBackground()
            .scrollDismissesKeyboard(.immediately)
            .overlay {
                if people == nil, problem == nil { ProgressView("Loading RSVPs…").tint(theme.accent) }
                else if people != nil, matches.isEmpty {
                    ContentUnavailableView {
                        Label(query.isEmpty ? "No RSVPs yet" : "Nobody found", systemImage: "person.2").font(BrandTypography.title2)
                    } description: {
                        Text(query.isEmpty ? "Members appear here once they RSVP." : "Nobody with an RSVP matches “\(query)”.")
                    }
                    .foregroundStyle(theme.ink)
                }
            }
            .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: "Find a member")
            .refreshable { await load() }
            .navigationTitle("RSVPs").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .task { await load() }
        }
        .brandScope(store.club)
    }

    @ViewBuilder private func section(_ title: LocalizedStringKey, _ people: [EventAttendee]) -> some View {
        if !people.isEmpty {
            Section {
                ForEach(people) { person in row(person).listRowBackground(theme.surface) }
            } header: { SocialSectionHeading(title: title, count: people.count) }
        }
    }

    @ViewBuilder private func row(_ person: EventAttendee) -> some View {
        // Someone who joined after the last refresh has only a name here.
        if let member = store.members.first(where: { $0.id == person.id }) { DirectoryPersonRow(member: member) }
        else {
            HStack(spacing: 13) {
                MemberPortrait(name: person.name, imageData: nil, diameter: 46)
                Text(person.name).font(.headline).foregroundStyle(theme.ink)
            }
            .padding(.vertical, 4).accessibilityElement(children: .combine)
        }
    }

    private func load() async {
        do {
            people = try await store.attendees(of: event.id)
            problem = nil
        } catch is CancellationError { return }
        catch { if !Task.isCancelled { problem = error.localizedDescription } }
    }
}

/// The totals on an event's page. Opens the list.
struct EventAttendanceRow: View {
    @Environment(\.brandTheme) private var theme
    let attendance: EventAttendance
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: "person.2.fill").foregroundStyle(theme.accent).accessibilityHidden(true)
                Text(attendance.summary).font(.headline).foregroundStyle(theme.ink).multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                Image(systemName: "chevron.forward").font(.footnote.weight(.semibold)).foregroundStyle(theme.accent)
                    .accessibilityHidden(true)
            }
            .frame(minHeight: 28)
            .padding(16)
            .background(theme.surface, in: RoundedRectangle(cornerRadius: 17))
            .contentShape(RoundedRectangle(cornerRadius: 17))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("event-attendance")
    }
}
