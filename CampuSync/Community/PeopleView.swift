import SwiftUI

private struct DirectoryMatch: Identifiable {
    let member: Member
    let shared: [ProfileInterest]
    var id: String { member.id }
}

struct PeopleView: View {
    @Environment(ClubStore.self) private var store
    @Environment(\.brandTheme) private var theme
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var filter = DirectoryFilter.everyone
    @State private var query = ""
    @State private var selectedID: String?
    @State private var compactColumn = NavigationSplitViewColumn.sidebar
    @State private var editing = false

    /// Scope recommendations to the active membership. Search uses name and major too,
    /// but only choices from the interest picker can contribute to someone's score.
    private var matches: [DirectoryMatch] {
        let words = query.communityTrimmed.split(whereSeparator: \.isWhitespace)
        let me = store.me
        let topics = Set(me.topics)
        return store.members.compactMap { member -> DirectoryMatch? in
            // Organizers keep seeing everyone, so they can still manage the club.
            let blocked = store.isBlocked(member.id)
            if blocked, filter == .forYou || !store.isAdmin { return nil }
            let choices = member.topics
            let shared = member.id == me.id || blocked ? [] : choices.filter { topics.contains($0) }
            switch filter {
            case .students where member.effectiveKind() != .student: return nil
            case .alumni where member.effectiveKind() != .alumni: return nil
            case .forYou where shared.isEmpty: return nil
            default: break
            }
            if !words.isEmpty {
                let fields = [member.name, member.major] + choices.map(\.rawValue)
                guard words.allSatisfy({ word in fields.contains { $0.localizedStandardContains(String(word)) } })
                else { return nil }
            }
            return DirectoryMatch(member: member, shared: shared)
        }
        .sorted { lhs, rhs in
            if filter == .forYou, lhs.shared.count != rhs.shared.count { return lhs.shared.count > rhs.shared.count }
            let comparison = lhs.member.name.localizedStandardCompare(rhs.member.name)
            return comparison == .orderedSame ? lhs.id < rhs.id : comparison == .orderedAscending
        }
    }

    var body: some View {
        NavigationSplitView(preferredCompactColumn: $compactColumn) {
            List(selection: $selectedID) {
                Section {
                    if typeSize > .xLarge {
                        filterPicker.pickerStyle(.menu).labelsHidden()
                    } else {
                        filterPicker.pickerStyle(.segmented)
                    }
                }
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)

                let people = matches
                if people.isEmpty {
                    emptyResults
                } else if filter == .forYou {
                    membersSection("People for you", people: people)
                } else {
                    if filter == .everyone && query.communityTrimmed.isEmpty {
                        suggestions(people)
                    }
                    let groups = Dictionary(grouping: people) { $0.member.effectiveKind() }
                    membersSection("Students", people: groups[.student] ?? [])
                    membersSection("Alumni", people: groups[.alumni] ?? [])
                    membersSection("Members", people: groups[nil] ?? [])
                }
            }
            .listStyle(.insetGrouped)
            .brandListBackground()
            .refreshable { await store.refresh() }
            .navigationTitle("People")
            .navigationBarTitleDisplayMode(.large)
            .toolbar { ToolbarItem(placement: .topBarLeading) { ActiveClubMenu() } }
            .navigationSplitViewColumnWidth(min: 300, ideal: 380, max: 520)
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Name, major, or interest")
            .sheet(isPresented: $editing) { ProfileEditor(member: store.me) }
            .onChange(of: store.members.map(\.id)) { _, ids in
                // Someone who has left or was removed has no profile to go back to.
                guard let selectedID, !ids.contains(selectedID) else { return }
                self.selectedID = nil
                compactColumn = .sidebar
            }
        } detail: {
            if let selectedID, let member = store.members.first(where: { $0.id == selectedID }) {
                // Push conversations above the profile. Replacing the collapsed split detail
                // instead skips the profile on Back and leaves the directory without its tabs.
                NavigationStack {
                    MemberProfile(member: member) {
                        if member.id != store.me.id {
                            MessageMemberButton(member: member)
                        }
                    }
                    .navigationTitle("Member profile")
                    .navigationBarTitleDisplayMode(.inline)
                }
                .id(member.id)
            } else {
                ContentUnavailableView("Member profiles", systemImage: "person.crop.rectangle.stack", description: Text("Choose someone from the directory."))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(theme.canvas)
            }
        }
    }

    private var filterPicker: some View {
        Picker("Member type", selection: $filter) {
            ForEach(DirectoryFilter.allCases, id: \.self) { item in
                Text(item.rawValue).tag(item)
            }
        }
    }

    private var emptyResults: some View {
        let personal = filter == .forYou && query.communityTrimmed.isEmpty
        return ContentUnavailableView {
            Label(personal ? "No shared interests yet" : "No members found", systemImage: "person.2")
        } description: {
            if personal {
                Text("Choose interests to find members of \(store.club.name) who share them.")
            } else {
                Text(query.isEmpty ? "No members match this group yet." : "Try another name, major, or interest.")
            }
        } actions: {
            if personal { Button("Edit interests") { editing = true } }
        }
        .listRowBackground(Color.clear)
    }

    @ViewBuilder
    private func suggestions(_ people: [DirectoryMatch]) -> some View {
        let picks = people.filter { !$0.shared.isEmpty }.sorted { $0.shared.count > $1.shared.count }.prefix(2)
        if !picks.isEmpty && typeSize.isAccessibilitySize {
            // At accessibility sizes a preview can fill multiple screens. Keep
            // both the matching list and the first directory row within reach.
            Button { filter = .forYou } label: {
                Label("People for you", systemImage: "sparkles")
            }
            .listRowBackground(theme.surface)
        } else if !picks.isEmpty {
            Section {
                let layout = typeSize > .xLarge ? AnyLayout(VStackLayout(spacing: 12)) : AnyLayout(HStackLayout(alignment: .top, spacing: 10))
                layout {
                    ForEach(picks) { pick in
                        Button {
                            selectedID = pick.id
                            compactColumn = .detail
                        } label: {
                            SuggestedMemberCard(pick: pick, fullWidth: picks.count == 1 || typeSize > .xLarge)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("recommendation-" + pick.id)
                    }
                }
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
                .listRowSeparator(.hidden)
            } header: {
                VStack(alignment: .leading, spacing: 2) {
                    Text("People for you").font(BrandTypography.title3).foregroundStyle(theme.ink)
                    Text("Shared interests in \(store.club.name)").font(.subheadline)
                }
                .textCase(nil)
                .accessibilityAddTraits(.isHeader)
            }
        } else if store.me.topics.isEmpty {
            Button { editing = true } label: {
                Label("Add interests to meet people", systemImage: "sparkles")
            }
            .listRowBackground(theme.surface)
        }
    }

    @ViewBuilder
    private func membersSection(_ title: LocalizedStringKey, people: [DirectoryMatch]) -> some View {
        if !people.isEmpty {
            Section {
                ForEach(people) { person in
                    NavigationLink(value: person.id) {
                        DirectoryPersonRow(member: person.member, showsInterests: true, shared: person.shared,
                                           isBlocked: store.isBlocked(person.id))
                    }
                    .listRowBackground(selectedID == person.id ? theme.wash : theme.surface)
                    .accessibilityIdentifier("member-" + person.id)
                }
            } header: {
                SocialSectionHeading(title: title, count: people.count)
            }
        }
    }
}

private struct SuggestedMemberCard: View {
    @Environment(\.brandTheme) private var theme
    let pick: DirectoryMatch
    let fullWidth: Bool

    var body: some View {
        Group {
            if fullWidth {
                HStack(spacing: 12) {
                    portrait
                    details
                    Spacer()
                    arrow
                }
            } else {
                VStack(alignment: .leading, spacing: 9) {
                    HStack { portrait; Spacer(); arrow }
                    details
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(theme.surface, in: RoundedRectangle(cornerRadius: 20))
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private var portrait: some View {
        MemberPortrait(name: pick.member.name, imageData: pick.member.photoData, diameter: 48)
    }

    private var arrow: some View {
        Image(systemName: "chevron.right")
            .font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
            .accessibilityHidden(true)
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(pick.member.name).font(.subheadline.bold()).foregroundStyle(theme.ink)
            if let topic = pick.shared.first {
                HStack(spacing: 6) {
                    Image(systemName: topic.symbol)
                    Text(topic.rawValue)
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(theme.secondaryAccent)
                .padding(.horizontal, 9).padding(.vertical, 5)
                .background(theme.secondaryAccent.opacity(0.09), in: RoundedRectangle(cornerRadius: 10))
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Shared interest, " + topic.rawValue)
            }
        }
    }
}

private enum DirectoryFilter: String, CaseIterable {
    case everyone = "Everyone"
    case students = "Students"
    case alumni = "Alumni"
    case forYou = "For you"
}

struct SocialSectionHeading: View {
    @Environment(\.brandTheme) private var theme
    let title: LocalizedStringKey
    let count: Int

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(title)
                .font(BrandTypography.title3)
            Text(count, format: .number)
                .font(.subheadline.weight(.medium).monospacedDigit())
                .foregroundStyle(theme.ink.opacity(0.68))
        }
        .textCase(nil)
        .foregroundStyle(theme.ink)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

struct DirectoryPersonRow: View {
    @Environment(\.brandTheme) private var theme
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.colorSchemeContrast) private var contrast
    let member: Member
    var showsInterests = false
    var shared: [ProfileInterest] = []
    var isBlocked = false
    var portraitDiameter: CGFloat?
    /// Shown in lighter ink while a new profile has no name yet.
    var placeholderName = ""

    private var academicLine: String {
        let relationship: String
        switch member.effectiveKind() {
        case .student: relationship = member.classStanding?.title ?? "Student"
        case .alumni: relationship = member.graduationYear.map { "Class of \($0)" } ?? "Alumni"
        case nil: relationship = ""
        }
        return [member.major, relationship].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    var body: some View {
        HStack(alignment: typeSize.isAccessibilitySize ? .top : .center, spacing: 13) {
            MemberPortrait(name: member.name, imageData: member.photoData, diameter: portraitDiameter ?? (showsInterests ? 54 : 46))
            VStack(alignment: .leading, spacing: 4) {
                Text(member.name.isEmpty ? placeholderName : member.name)
                    .font(.headline)
                    .foregroundStyle(member.name.isEmpty ? theme.placeholderInk(contrast) : theme.ink)
                ForEach(member.boardTitles, id: \.self) { club in
                    Text("E-board · " + club).font(.subheadline.weight(.semibold)).foregroundStyle(theme.accent)
                }
                if !academicLine.isEmpty {
                    Text(academicLine)
                        .font(.subheadline)
                        .foregroundStyle(contrast == .increased ? theme.ink : theme.ink.opacity(0.8))
                }
                if isBlocked {
                    // A label in a list row would leave a wide gap after its icon.
                    HStack(spacing: 5) {
                        // Beside very large text the word needs the whole width on iPad.
                        if !typeSize.isAccessibilitySize { Image(systemName: "hand.raised.fill").accessibilityHidden(true) }
                        Text("Blocked")
                    }
                    .font(.caption.weight(.semibold)).foregroundStyle(theme.accent)
                } else if showsInterests {
                    if !shared.isEmpty {
                        HStack(spacing: 5) {
                            Image(systemName: "sparkles").accessibilityHidden(true)
                            Text("Shared · " + shared.prefix(2).map(\.rawValue).joined(separator: " · "))
                        }
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(theme.secondaryAccent)
                    } else if !member.topics.isEmpty {
                        Text(member.topics.prefix(2).map(\.rawValue).joined(separator: " · "))
                            .font(.caption)
                            .foregroundStyle(theme.accent)
                    }
                }
            }
        }
        .padding(.vertical, showsInterests ? 6 : 4)
        .accessibilityElement(children: .combine)
    }
}

extension MemberKind {
    var communityTitle: String { self == .student ? "Student" : "Alumni" }
}
