import Foundation

struct RecipientPage: Decodable {
    static let size = 40
    let total: Int
    let members: [Member]
}

struct RecipientListing {
    let clubID: String
    let search: String
    private(set) var members: [Member]
    /// Everyone who matches, including people on pages that haven't loaded.
    private(set) var total: Int
    private(set) var isComplete: Bool
    /// Local matches standing in for a search that is still running.
    private(set) var isPartial = false
    var position: [String] { [clubID, search, String(members.count), String(isPartial)] }

    init(clubID: String, search: String, page: RecipientPage) {
        self.clubID = clubID
        self.search = search
        members = page.members
        total = page.total
        isComplete = page.members.count < RecipientPage.size
    }

    mutating func append(_ page: RecipientPage) {
        let known = Set(members.map(\.id))
        members += page.members.filter { !known.contains($0.id) }
        total = page.total
        isComplete = page.members.count < RecipientPage.size
    }

    /// Once the whole club has loaded, this is already the full answer.
    func narrowed(to search: String) -> Self {
        var matches = self
        matches.members = members.filter { $0.matchesRecipientSearch(search) }
        matches.total = matches.members.count
        matches.isPartial = !isComplete || !self.search.isEmpty
        return matches
    }
}

private extension Member {
    func matchesRecipientSearch(_ search: String) -> Bool {
        search.isEmpty || name.localizedStandardContains(search) || major.localizedStandardContains(search)
    }
}

extension ClubStore {
    /// The open club's roster is already on the device, as is every sample club's.
    func hasFullRoster(of id: String) -> Bool { isPreview || club.id == id }

    func messageRecipients(in id: String, matching search: String, after last: Member? = nil) async throws -> RecipientPage {
        guard hasFullRoster(of: id) else {
            struct Input: Encodable { let c: String; let search: String; let after_name: String?; let after_id: String? }
            let body = try JSONEncoder().encode(Input(c: id, search: search, after_name: last?.name, after_id: last?.id))
            return try JSONDecoder().decode(RecipientPage.self, from: await rpc("message_recipient_page", body: body))
        }
        let people = (isPreview ? sampleMessageMembers(in: id) : members)
            .filter { $0.id != me.id && !isBlocked($0.id) && $0.matchesRecipientSearch(search) }
            .sorted { Self.precedes($0, $1) }
        let rest = last.map { last in people.drop { !Self.precedes(last, $0) } } ?? people[...]
        return RecipientPage(total: people.count, members: Array(rest.prefix(RecipientPage.size)))
    }

    private static func precedes(_ lhs: Member, _ rhs: Member) -> Bool {
        let order = lhs.name.localizedStandardCompare(rhs.name)
        return order == .orderedSame ? lhs.id < rhs.id : order == .orderedAscending
    }
}

#if DEBUG
extension Member {
    /// Fictional members for trying a club of several hundred people in the sample community.
    static var longSampleRoster: [Member] {
        let first = ["Adam", "Amal", "Dina", "Elias", "Farah", "Hana", "Idris", "Jude", "Karim", "Layla", "Malik", "Nadia",
                     "Rami", "Salma", "Tariq", "Yara", "Ziad", "Zoë"]
        let last = ["Amari", "Barakat", "Darwish", "Farouk", "Ghanem", "Hakim", "Idrissi", "Jaber", "Kassem", "Lahlou",
                    "Mahfouz", "Nasser", "Qasim", "Rahal", "Sabbagh", "Tahan", "Wahbi", "Zaki"]
        let majors = ["Economics", "Biology", "History", "Data Science", "Journalism"]
        let year = GraduationTerm.campusCalendar.component(.year, from: .now) + 1
        return first.enumerated().flatMap { i, given in
            last.enumerated().map { j, family in
                Member(id: "demo-roster-\(i)-\(j)", name: given + " " + family, kind: .student, major: majors[(i + j) % majors.count],
                       graduationTerm: .spring, graduationYear: year + (i + j) % 3, classStanding: [.senior, .junior, .sophomore][(i + j) % 3])
            }
        }
    }
}
#endif
