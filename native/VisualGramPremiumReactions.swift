import Foundation
import Postbox
import SwiftSignalKit

// Keep Telegram message attributes, saved-message tags and the outgoing action
// queue untouched. These selections are overlays on cloud messages only.
public struct VisualGramReactions {
    private let account: PeerId
    private let choices: [String: [String]]
    private let titles: [String: String]
    private let threads: [String: Int64]

    public init?(account: PeerId, realPremium: Bool) {
        guard !realPremium else { return nil }
        let profile = VisualGramLocalAppearance.shared.appearance(accountId: account)
        guard profile.enabled && profile.premium else { return nil }
        self.account = account
        self.choices = profile.premiumReactionChoices ?? [:]
        self.titles = profile.premiumTagTitles ?? [:]
        self.threads = profile.premiumTagThreads ?? [:]
    }

    private static func key(_ reaction: MessageReaction.Reaction) -> String? {
        switch reaction {
        case let .builtin(value): return "b" + value
        case let .custom(id): return "c" + String(id)
        case .stars: return nil
        }
    }

    private static func reaction(_ key: String) -> MessageReaction.Reaction? {
        guard key.count > 1 else { return nil }
        switch key.first {
        case "b": return .builtin(String(key.dropFirst()))
        case "c":
            guard let id = Int64(key.dropFirst()), id > 0 else { return nil }
            return .custom(id)
        default: return nil
        }
    }

    public func toggle(_ reaction: MessageReaction.Reaction, message: Message) -> Bool {
        guard message.id.namespace == Namespaces.Message.Cloud, let raw = Self.key(reaction) else { return false }
        let id = VisualGramLocalAppearance.visualPaidReactionKey(message.id)
        let saved = message.id.peerId == self.account
        var selected = self.choices[id] ?? []
        if let index = selected.firstIndex(of: raw) {
            selected.remove(at: index)
        } else {
            let current = message.attributes.compactMap { $0 as? ReactionsMessageAttribute }.first?.reactions ?? []
            if !saved {
                if case .custom = reaction {
                    if let channel = message.peers[message.id.peerId] as? TelegramChannel, case .broadcast = channel.info, selected.isEmpty {
                        return false
                    }
                } else if selected.isEmpty && !current.contains(where: { $0.isSelected && $0.value != .stars && $0.value != reaction }) {
                    return false
                }
            }
            // Never send an existing local selection together with a server reaction.
            if current.contains(where: { $0.isSelected && $0.value == reaction }) {
                return saved || !selected.isEmpty
            }
            if !saved && selected.count >= 3 { selected.removeFirst() }
            if selected.count < 20 { selected.append(raw) }
        }
        VisualGramLocalAppearance.shared.update(accountId: self.account) { state in
            var values = state.premiumReactionChoices ?? [:]
            values[id] = selected.isEmpty ? nil : selected
            state.premiumReactionChoices = values
            if saved {
                var threads = state.premiumTagThreads ?? [:]
                threads[id] = selected.isEmpty ? nil : message.threadId
                state.premiumTagThreads = threads
            }
        }
        return true
    }

    public func render(_ message: Message) -> Message {
        guard !self.choices.isEmpty, message.id.namespace == Namespaces.Message.Cloud,
              let values = self.choices[VisualGramLocalAppearance.visualPaidReactionKey(message.id)] else { return message }
        let previous = message.attributes.compactMap { $0 as? ReactionsMessageAttribute }.first
        var reactions = previous?.reactions ?? []
        for (index, raw) in values.enumerated() {
            guard let value = Self.reaction(raw) else { continue }
            if let i = reactions.firstIndex(where: { $0.value == value }) {
                if !reactions[i].isSelected {
                    reactions[i].chosenOrder = index
                    reactions[i].count = Int32(clamping: Int64(reactions[i].count) + 1)
                }
            } else {
                reactions.append(MessageReaction(value: value, count: 1, chosenOrder: index))
            }
        }
        var attributes = message.attributes.filter { !($0 is ReactionsMessageAttribute) }
        attributes.append(ReactionsMessageAttribute(canViewList: previous?.canViewList ?? false,
            isTags: message.id.peerId == self.account, reactions: reactions, recentPeers: previous?.recentPeers ?? [], topPeers: previous?.topPeers ?? []))
        return message.withUpdatedAttributes(attributes).withUpdatedStableVersion(stableVersion: message.stableVersion &+ (UInt32(truncatingIfNeeded: values.hashValue) | 1))
    }

    private var savedPrefix: String { "\(self.account.toInt64()):\(Namespaces.Message.Cloud):" }

    public func counts(_ original: [MessageReaction.Reaction: Int], thread: Int64?) -> [MessageReaction.Reaction: Int] {
        var result = original
        let prefix = self.savedPrefix
        for (key, selected) in self.choices where key.hasPrefix(prefix) && (thread == nil || self.threads[key] == thread) {
            for raw in selected {
                if let reaction = Self.reaction(raw) { result[reaction, default: 0] += 1 }
            }
        }
        return result
    }

    public func tags(_ original: SavedMessageTags?) -> SavedMessageTags {
        let remote = original?.tags ?? []
        let counts = self.counts([:], thread: nil)
        var tags: [SavedMessageTags.Tag] = []
        var seen: Set<MessageReaction.Reaction> = []
        for value in remote.map(\.reaction) + counts.keys.sorted() where seen.insert(value).inserted {
            let item = remote.first { $0.reaction == value }
            let title = Self.key(value).flatMap { self.titles[$0] } ?? item?.title
            tags.append(SavedMessageTags.Tag(reaction: value, title: title == "" ? nil : title, count: (item?.count ?? 0) + (counts[value] ?? 0)))
        }
        return SavedMessageTags(hash: original?.hash ?? 0, tags: tags)
    }

    public func setTitle(_ title: String?, for reaction: MessageReaction.Reaction) {
        guard let key = Self.key(reaction) else { return }
        VisualGramLocalAppearance.shared.update(accountId: self.account) { state in
            var values = state.premiumTagTitles ?? [:]
            values[key] = title ?? ""
            state.premiumTagTitles = values
        }
    }

    public func includingLocalTags(in view: MessageHistoryView, account: Account, reaction: MessageReaction.Reaction, thread: Int64?) -> Signal<MessageHistoryView, NoError> {
        guard account.peerId == self.account, let raw = Self.key(reaction) else { return .single(view) }
        let prefix = self.savedPrefix
        let skip = Set(view.entries.map { $0.message.id })
        let ids = self.choices.compactMap { key, selected -> MessageId? in
            guard key.hasPrefix(prefix), selected.contains(raw), let id = Int32(key.dropFirst(prefix.count)) else { return nil }
            let messageId = MessageId(peerId: self.account, namespace: Namespaces.Message.Cloud, id: id)
            return skip.contains(messageId) ? nil : messageId
        }
        guard !ids.isEmpty else { return .single(view) }
        return account.postbox.transaction { transaction in
            var entries = view.entries
            for id in ids {
                guard let message = transaction.getMessage(id), thread == nil || message.threadId == thread else { continue }
                entries.append(MessageHistoryEntry(message: message, isRead: true, location: nil, monthLocation: nil, attributes: MutableMessageHistoryEntryAttributes(authorIsContact: false)))
            }
            entries.sort { $0.message.index < $1.message.index }
            return MessageHistoryView(tag: view.tag, namespaces: view.namespaces, entries: entries, holeEarlier: view.holeEarlier, holeLater: view.holeLater, isLoading: view.isLoading && entries.isEmpty)
        }
    }
}
