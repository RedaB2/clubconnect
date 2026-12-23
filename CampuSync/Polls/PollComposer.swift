import SwiftUI

struct PollComposer: View {
    @Environment(ClubStore.self) private var store
    @Environment(\.brandTheme) private var theme
    @Environment(\.dismiss) private var dismiss
    let club: Club
    let onPost: (CommunityPoll) -> Void

    private struct DraftChoice: Identifiable {
        let id = UUID()
        var text = ""
    }

    @State private var pollID = UUID()
    @State private var prompt = ""
    @State private var choices = [DraftChoice(), DraftChoice()]
    @State private var days = 3
    @State private var saving = false
    @State private var problem: String?
    @FocusState private var editingOption: UUID?

    private var question: String { prompt.communityTrimmed }
    private var options: [String] { choices.map { $0.text.communityTrimmed } }
    private var duplicate: Bool {
        let filled = options.filter { !$0.isEmpty }.map { $0.lowercased() }
        return filled.count != Set(filled).count
    }

    private var edited: Bool { !prompt.communityTrimmed.isEmpty || options.contains { !$0.isEmpty } }

    private var valid: Bool {
        (1...160).contains(question.unicodeScalars.count) && !duplicate &&
            options.allSatisfy { (1...60).contains($0.unicodeScalars.count) }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Ask a question", text: $prompt, axis: .vertical)
                        .lineLimit(2...6)
                        .accessibilityIdentifier("poll-prompt")
                } header: { Text("Ask \(club.name)") } footer: {
                    if question.unicodeScalars.count > 160 { Text("Use up to 160 characters.").foregroundStyle(.red) }
                }.listRowBackground(theme.surface)
                Section {
                    ForEach($choices) { $choice in
                        HStack {
                            let id = choice.id
                            let position = (choices.firstIndex { $0.id == id } ?? 0) + 1
                            TextField("Option \(position)", text: $choice.text)
                                .focused($editingOption, equals: id)
                                .accessibilityIdentifier("poll-option-\(position)")
                            if choices.count > 2 {
                                Button(role: .destructive) {
                                    choices.removeAll { $0.id == id }
                                } label: {
                                    Image(systemName: "minus.circle").frame(minWidth: 44, minHeight: 44)
                                }
                                .buttonStyle(.borderless)
                                .accessibilityLabel("Remove option \(position)")
                            }
                        }
                    }
                    if choices.count < 5 {
                        Button {
                            let next = DraftChoice()
                            choices.append(next)
                            editingOption = next.id
                        } label: { Label("Add option", systemImage: "plus.circle") }
                    }
                } header: { Text("Options") } footer: {
                    if duplicate {
                        Text("Give each option a different name.").foregroundStyle(.red)
                    } else if options.contains(where: { $0.unicodeScalars.count > 60 }) {
                        Text("Use up to 60 characters per option.").foregroundStyle(.red)
                    } else { Text("Add two to five options.") }
                }.listRowBackground(theme.surface)
                Section {
                    Picker("Voting ends in", selection: $days) {
                        Text("1 day").tag(1)
                        Text("3 days").tag(3)
                        Text("7 days").tag(7)
                    }
                } footer: {
                    Text("Members can change their vote until the poll closes. Only totals are shared.")
                }.listRowBackground(theme.surface)
                if let problem { Text(problem).foregroundStyle(.red) }
            }
            .brandListBackground()
            .disabled(saving)
            .navigationTitle("New poll")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { DiscardingCancelButton(hasChanges: edited).disabled(saving) }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Post", action: publish)
                        .accessibilityIdentifier("post-poll")
                        .disabled(!valid || saving)
                }
            }
        }
        .keepsUnsavedChanges(edited, saving: saving)
    }

    private func publish() {
        guard valid, !saving else { return }
        saving = true
        problem = nil
        Task {
            defer { saving = false }
            do {
                let poll = try await store.publishPoll(club.id, id: pollID, prompt: question, options: options, days: days)
                onPost(poll)
                dismiss()
            } catch { problem = error.localizedDescription }
        }
    }
}
