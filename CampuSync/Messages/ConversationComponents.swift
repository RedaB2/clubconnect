import SwiftUI

struct MessageComposer: View {
    @Environment(\.brandTheme) private var theme
    @Binding var draft: String
    let recipientLabel: String
    var isCommunity = false
    let problem: String?
    /// Nil when trying again can't help.
    let retry: (() -> Void)?
    let send: () -> Void

    // Counts what is sent, without the spaces around it.
    private var isTooLong: Bool { draft.communityTrimmed.unicodeScalars.count > 4000 }
    private var canSend: Bool {
        !draft.communityTrimmed.isEmpty && !isTooLong
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let problem {
                HStack {
                    Text(problem).font(.footnote)
                    Spacer()
                    if let retry { Button("Retry", action: retry) }
                }
            }
            HStack(alignment: .bottom, spacing: 3) {
                TextField("Message", text: $draft,
                          prompt: Text(isCommunity ? "Message everyone" : "Message").foregroundStyle(theme.ink.opacity(0.63)),
                          axis: .vertical)
                    .lineLimit(1...5).textFieldStyle(.plain)
                    .foregroundStyle(theme.ink)
                    .padding(.leading, 16).padding(.vertical, 12)
                    .accessibilityLabel(recipientLabel)
                    .accessibilityIdentifier(isCommunity ? "community-chat-composer" : recipientLabel)
                Button(action: send) {
                    Image(systemName: "arrow.up")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(canSend ? BrandTheme.label(on: theme.accent) : theme.ink.opacity(0.5))
                        .frame(width: 34, height: 34)
                        .background(canSend ? theme.accent : theme.wash, in: Circle())
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(isCommunity ? "Send to community" : "Send message")
                .accessibilityIdentifier(isCommunity ? "community-chat-send" : "Send message")
                .disabled(!canSend)
            }
            .padding(2)
            .background(theme.surface, in: .rect(cornerRadius: 25))
            .overlay {
                RoundedRectangle(cornerRadius: 25).strokeBorder(theme.ink.opacity(0.2), lineWidth: 1)
                    .allowsHitTesting(false)
            }
            if isTooLong { Text("Messages can contain up to 4,000 characters.").font(.caption) }
        }
        .frame(maxWidth: 710)
        .padding(.horizontal, 14).padding(.vertical, 7)
        .frame(maxWidth: .infinity)
        .background(theme.canvas)
    }
}

struct MessageDayDivider: View {
    @Environment(\.brandTheme) private var theme
    let date: Date

    var body: some View {
        HStack(spacing: 10) {
            Rectangle().fill(theme.ink.opacity(0.16)).frame(height: 1)
            Text(date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day().year()))
                .font(.caption.weight(.semibold)).foregroundStyle(theme.ink.opacity(0.72))
                .fixedSize(horizontal: false, vertical: true)
                .layoutPriority(1)
            Rectangle().fill(theme.ink.opacity(0.16)).frame(height: 1)
        }
        .padding(.vertical, 4)
        .accessibilityAddTraits(.isHeader)
    }
}

struct MessageBubble<Actions: View>: View {
    @Environment(\.brandTheme) private var theme
    @Environment(\.dynamicTypeSize) private var typeSize
    let text: String
    let sentAt: Date
    let mine: Bool
    var senderName: String? = nil
    var status = ""
    var isRemoved = false
    /// A long-press menu on the bubble. It replaces text selection, so include a way to copy.
    let actions: Actions

    var body: some View {
        let bubbleShape = UnevenRoundedRectangle(topLeadingRadius: 19, bottomLeadingRadius: mine ? 19 : 5,
            bottomTrailingRadius: mine ? 5 : 19, topTrailingRadius: 19)
        let margin: CGFloat = typeSize.isAccessibilitySize ? 12 : 46
        HStack {
            if mine { Spacer(minLength: margin) }
            VStack(alignment: mine ? .trailing : .leading, spacing: 4) {
                if let senderName, !mine {
                    Text(senderName).font(.subheadline.weight(.semibold)).foregroundStyle(theme.accent)
                }
                if isRemoved {
                    Text(text).font(.subheadline).italic().foregroundStyle(theme.ink.opacity(0.7))
                        .padding(.horizontal, 14).padding(.vertical, 9)
                        .overlay { bubbleShape.strokeBorder(theme.ink.opacity(0.16)) }
                } else {
                    let bubble = Text(text)
                        .foregroundStyle(mine ? BrandTheme.label(on: theme.accent) : theme.ink)
                        .padding(.horizontal, 14).padding(.vertical, 10)
                        .background(mine ? theme.accent : theme.surface, in: bubbleShape)
                    if Actions.self == EmptyView.self { bubble.textSelection(.enabled) }
                    else { bubble.contentShape(.contextMenuPreview, bubbleShape).contextMenu { actions } }
                }
                HStack(spacing: 5) {
                    Text(sentAt.formatted(date: .omitted, time: .shortened))
                    if !status.isEmpty { Text(status) }
                }.font(.caption).foregroundStyle(theme.ink.opacity(0.73))
            }
            if !mine { Spacer(minLength: margin) }
        }
    }
}

extension MessageBubble where Actions == EmptyView {
    init(text: String, sentAt: Date, mine: Bool, status: String) {
        self.init(text: text, sentAt: sentAt, mine: mine, status: status, actions: EmptyView())
    }
}

struct ThreadClubSubtitle: ViewModifier {
    let memberName: String
    let clubName: String

    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(iOS 26, *) { content.navigationSubtitle(Text(clubName)) }
        else {
            content.toolbar {
                ToolbarItem(placement: .principal) {
                    VStack(spacing: 1) {
                        Text(memberName).font(.headline)
                        Text(clubName).font(.caption).foregroundStyle(.secondary)
                    }
                    .lineLimit(1).accessibilityElement(children: .combine)
                }
            }
        }
    }
}
