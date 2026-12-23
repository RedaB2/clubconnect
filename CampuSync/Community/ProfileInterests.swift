import SwiftUI

/// Stored names match the choices accepted by the structured_interests migration.
/// Older profiles retain their own text until the member changes the selection.
enum ProfileInterest: String, CaseIterable, Identifiable {
    case design = "Design", film = "Film", music = "Music", photography = "Photography"
    case writing = "Writing", dance = "Dance", art = "Art", books = "Books"
    case mentorship = "Mentorship", volunteering = "Volunteering", languages = "Languages", culture = "Culture"
    case coffee = "Arabic coffee", food = "Food", gardens = "Community gardens", cooking = "Cooking"
    case hiking = "Hiking", soccer = "Soccer", cycling = "Cycling", running = "Running"
    case games = "Board games", technology = "Technology", robotics = "Robotics", entrepreneurship = "Entrepreneurship"

    var id: String { rawValue }
    static let limit = 6

    var symbol: String {
        switch self {
        case .design: "pencil.and.ruler"
        case .film: "film"
        case .music: "music.note"
        case .photography: "camera"
        case .writing: "pencil"
        case .dance: "figure.dance"
        case .art: "paintpalette"
        case .books: "book"
        case .mentorship: "person.2"
        case .volunteering: "heart"
        case .languages: "globe"
        case .culture: "theatermasks"
        case .coffee: "cup.and.saucer"
        case .food: "fork.knife"
        case .gardens: "leaf"
        case .cooking: "frying.pan"
        case .hiking: "figure.hiking"
        case .soccer: "soccerball"
        case .cycling: "bicycle"
        case .running: "figure.run"
        case .games: "dice"
        case .technology: "desktopcomputer"
        case .robotics: "cpu"
        case .entrepreneurship: "lightbulb"
        }
    }

    private static let lookup = Dictionary(uniqueKeysWithValues: allCases.map { ($0.rawValue.lowercased(), $0) })

    static func recognized(in labels: [String]) -> [Self] {
        var seen: Set<Self> = []
        return labels.compactMap { label in
            let key = label.communityTrimmed.lowercased()
            // "Cinema" was used in the original sample.
            guard let choice = lookup[key == "cinema" ? "film" : key],
                  seen.insert(choice).inserted else { return nil }
            return choice
        }
    }
}

extension Member {
    var topics: [ProfileInterest] { ProfileInterest.recognized(in: interests) }
}

struct InterestPicker: View {
    @Environment(\.brandTheme) private var theme
    @Environment(\.dismiss) private var dismiss
    @Binding var selection: [ProfileInterest]
    let hasOlderEntries: Bool

    var body: some View {
        List {
            Section {
                ForEach(ProfileInterest.allCases) { topic in
                    let chosen = selection.contains(topic)
                    Button {
                        if chosen {
                            selection.removeAll { $0 == topic }
                        } else if selection.count < ProfileInterest.limit {
                            selection.append(topic)
                        }
                    } label: {
                        HStack {
                            Label(topic.rawValue, systemImage: topic.symbol)
                            Spacer()
                            if chosen { Image(systemName: "checkmark").fontWeight(.semibold).accessibilityHidden(true) }
                        }
                        .foregroundStyle(chosen ? theme.accent : theme.ink)
                        .contentShape(Rectangle())
                    }
                    .accessibilityAddTraits(chosen ? .isSelected : [])
                    .accessibilityIdentifier("interest-" + topic.rawValue)
                    .disabled(!chosen && selection.count >= ProfileInterest.limit)
                }
            } header: {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Choose up to \(ProfileInterest.limit) interests to share with members of your communities.")
                    if hasOlderEntries {
                        Text("Changing your selection replaces any older interests outside this list.")
                    }
                }
                .textCase(nil)
                .padding(.bottom, 6)
            }.listRowBackground(theme.surface)
        }
        .brandListBackground()
        .navigationTitle("Interests (\(selection.count))")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
    }
}

/// Uses the available width of the list row, including on split-screen iPad.
struct ProfileTopics: View {
    @Environment(\.brandTheme) private var theme
    @Environment(\.dynamicTypeSize) private var typeSize
    let topics: [ProfileInterest]
    let shared: Set<ProfileInterest>

    var body: some View {
        LazyVGrid(columns: [.init(typeSize > .xLarge ? .flexible() : .adaptive(minimum: 135), alignment: .leading)],
                  alignment: .leading, spacing: 14) {
            ForEach(topics) { topic in
                let inCommon = shared.contains(topic)
                HStack(spacing: 7) {
                    Image(systemName: topic.symbol)
                        .foregroundStyle(theme.accent)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(topic.rawValue).font(.subheadline.weight(.medium))
                        if inCommon { Text("In common").font(.caption).foregroundStyle(theme.secondaryAccent) }
                    }
                }
                .accessibilityElement(children: .combine)
            }
        }
        .padding(.vertical, 6)
    }
}
