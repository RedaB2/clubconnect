import SwiftUI

struct CommunityAbout: View {
    @Environment(ClubStore.self) private var store
    @Environment(\.brandTheme) private var theme
    @State private var leaders: ClubGovernance?
    @State private var failure: String?

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 0) {
                    ClubCover(club: store.club).frame(height: 145)
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            ClubBadge(club: store.club, side: 52)
                            Text(store.club.name).font(BrandTypography.title)
                        }
                        if store.club.fullName != store.club.name {
                            Text(store.club.fullName).font(.headline)
                        }
                        if !store.club.about.isEmpty { Text(store.club.about).textSelection(.enabled) }
                        Label(store.members.count == 1 ? "1 member" : "\(store.members.count) members",
                              systemImage: "person.2.fill")
                            .font(.subheadline.weight(.medium)).foregroundStyle(theme.accent)
                    }.padding(16)
                }
                .foregroundStyle(theme.ink).listRowInsets(EdgeInsets())
            }.listRowBackground(theme.surface)

            Section {
                if let leaders {
                    let board = [leaders.ownerID].compactMap { $0 } + leaders.adminIDs + (leaders.eBoardIDs ?? [])
                    if board.isEmpty { Text("No board members yet").foregroundStyle(.secondary) }
                    ForEach(board, id: \.self) { id in
                        if let person = store.members.first(where: { $0.id == id }) {
                            let role: ClubRole = id == leaders.ownerID ? .owner : leaders.adminIDs.contains(id) ? .admin : .eBoard
                            NavigationLink {
                                MemberProfile(member: person) {
                                    if person.id != store.me.id {
                                        Section { MessageMemberButton(member: person) }.listRowBackground(theme.surface)
                                    }
                                }.navigationTitle("Member profile").navigationBarTitleDisplayMode(.inline)
                            } label: {
                                HStack(spacing: 12) {
                                    MemberPortrait(name: person.name, imageData: person.photoData, diameter: 46)
                                    VStack(alignment: .leading) {
                                        Text(person.name).font(.headline)
                                        Text(role.title).font(.subheadline).foregroundStyle(.secondary)
                                    }
                                }
                            }
                        }
                    }
                } else if let failure {
                    Text(failure)
                    Button("Try again") { Task { await load() } }
                } else {
                    ProgressView("Loading board…")
                }
            } header: { Text("Board members") } footer: {
                if let leaders, leaders.ownerID != store.me.id || !leaders.adminIDs.isEmpty || !(leaders.eBoardIDs ?? []).isEmpty {
                    Text("Open a board member’s profile to send a private message.")
                }
            }.listRowBackground(theme.surface)
            Section("Rules and regulations") {
                if let rules = store.club.rules, !rules.isEmpty {
                    Text(rules).textSelection(.enabled)
                } else {
                    Text("No rules posted yet.").foregroundStyle(.secondary)
                }
            }.listRowBackground(theme.surface)
            Section {
                NavigationLink { AnnouncementBoard(club: store.club) } label: {
                    Label("Announcements and alerts", systemImage: "megaphone")
                }
            }.listRowBackground(theme.surface)
        }
        .brandListBackground()
        .navigationTitle("About").navigationBarTitleDisplayMode(.inline)
        .task { await load() }.refreshable { await load() }
    }

    private func load() async {
        failure = nil
        do { leaders = try await store.governance(for: store.club.id) }
        catch { leaders = nil; failure = error.localizedDescription }
    }
}
