import Foundation
import Postbox

extension VisualGramChatSnapshot {
    // Telegram assigns different message IDs in the two private histories.
    // A pair-specific digest avoids sending message text to DuckGram.
    func anchor(author: Int64, date: Int32, text: String, media: String = "") -> String {
        let input = "chat-v1:\(author):\(date):\(media)\n" + text
        return VisualGramEmojiRecord.fingerprint(key: key, content: Data(input.utf8))
    }

    func anchor(_ message: Message, account: PeerId) -> String? {
        guard message.id.namespace == Namespaces.Message.Cloud, message.forwardInfo == nil,
              !message.attributes.contains(where: { $0 is PaidStarsMessageAttribute }) else { return nil }
        let incoming = message.flags.contains(.Incoming)
        guard message.author?.id == (incoming ? message.id.peerId : account) else { return nil }
        var media = ""
        for item in message.media {
            if let file = item as? TelegramMediaFile { media += "f\(file.fileId.id)" }
            else if let image = item as? TelegramMediaImage { media += "i\(image.imageId.id)" }
            else if !(item is TelegramMediaWebpage) { return nil }
        }
        guard !message.text.isEmpty || !media.isEmpty else { return nil }
        return anchor(author: incoming ? pair.peer : pair.account, date: message.timestamp, text: message.text, media: media)
    }
}

public enum VisualGramChatEffects {
    private struct Ticket {
        let pair: VisualGramChatPair
        let effect: Int64
        let expires: TimeInterval
    }
    private static let lock = NSLock()
    private static var pending: [Int64: Ticket] = [:]
    private static var outgoing: [Int64: Ticket] = [:]

    public static func reserve(account: PeerId, peer: PeerId, correlation: Int64, effect: Int64) {
        guard effect > 0, VisualGramSharedChat.shared.canSend(account, peer),
              let pair = VisualGramChatPair.pair(account, peer) else { return }
        let now = ProcessInfo.processInfo.systemUptime
        lock.lock()
        defer { lock.unlock() }
        pending = pending.filter { $0.value.expires > now }
        outgoing = outgoing.filter { $0.value.expires > now }
        pending[correlation] = Ticket(pair: pair, effect: effect, expires: now + 300)
    }

    static func enqueue(_ message: EnqueueMessage, account: TelegramUser, peer: PeerId, random: Int64) {
        guard !account.isPremium,
              case let .message(text, attributes, _, nil, nil, _, nil, nil, correlation?, _) = message,
              !text.isEmpty, !attributes.contains(where: { $0 is EffectMessageAttribute || $0 is PaidStarsMessageAttribute }),
              let pair = VisualGramChatPair.pair(account.id, peer) else { return }
        lock.lock()
        defer { lock.unlock() }
        guard let ticket = pending.removeValue(forKey: correlation), ticket.pair == pair,
              ticket.expires > ProcessInfo.processInfo.systemUptime else { return }
        outgoing[random] = ticket
    }

    static func delivered(account: PeerId, message: Message, random: Int64, date: Int32, text: String) {
        lock.lock()
        let ticket = outgoing.removeValue(forKey: random)
        lock.unlock()
        guard let ticket, ticket.expires > ProcessInfo.processInfo.systemUptime,
              message.text.utf8.elementsEqual(text.utf8),
              VisualGramSharedChat.shared.canSend(account, message.id.peerId),
              let state = VisualGramSharedChat.shared.snapshot(account, message.id.peerId), ticket.pair == state.pair else { return }
        let key = state.anchor(author: state.pair.account, date: date, text: text)
        state.send("effect", key: key, body: ["file": ticket.effect])
    }
}

public struct VisualGramChatDecorations {
    private let account: PeerId
    private let state: VisualGramChatSnapshot
    private var matches: [MessageId: [VisualGramChatEvent]] = [:]

    public init?(account: PeerId, peer: PeerId, messages: [Message], engine: TelegramEngine, realPremium: Bool = false) {
        guard let state = VisualGramSharedChat.shared.snapshot(account, peer) else { return nil }
        self.account = account
        self.state = state
        if state.events.contains(where: { $0.kind == "sticker" }) {
            VisualGramSharedChat.shared.resolve(state, engine: engine)
        }
        let canSelect = !realPremium && VisualGramLocalAppearance.shared.hasVisualPremium(accountId: account)
        let groups = Dictionary(grouping: state.events.filter {
            $0.kind == "effect" || ($0.kind == "reaction" && ($0.sender != state.pair.account || canSelect))
        }, by: { $0.key })
        guard !groups.isEmpty else { return }
        var found: [String: MessageId] = [:]
        // Refuse ambiguous matches rather than decorating an adjacent copy.
        for message in messages where message.id.peerId == peer {
            guard let key = state.anchor(message, account: account), let group = groups[key] else { continue }
            if let previous = found[key] {
                matches.removeValue(forKey: previous)
            } else {
                found[key] = message.id
                matches[message.id] = group
            }
        }
    }

    public func overridesLocal(_ id: MessageId) -> Bool {
        matches[id]?.contains(where: { $0.kind == "reaction" && $0.sender == state.pair.account }) == true
    }

    public func render(_ message: Message) -> Message {
        guard let events = matches[message.id] else { return message }
        var attributes = message.attributes
        let original = attributes.compactMap { $0 as? ReactionsMessageAttribute }.first
        var reactions = original?.reactions ?? []
        var changed = false
        var version = message.stableVersion
        for event in events {
            let mine = event.sender == state.pair.account
            if event.kind == "effect", let effect = event.body.file,
               message.author?.id == (mine ? account : message.id.peerId),
               !attributes.contains(where: { $0 is EffectMessageAttribute || $0 is EditedMessageAttribute }) {
                attributes.append(EffectMessageAttribute(id: effect))
            } else if event.kind == "reaction", let values = event.body.values {
                for (order, raw) in values.enumerated() {
                    guard let value = VisualGramReactions.reaction(raw) else { continue }
                    if let i = reactions.firstIndex(where: { $0.value == value }) {
                        if mine && reactions[i].isSelected { continue }
                        if !mine && reactions[i].count > (reactions[i].isSelected ? 1 : 0) { continue }
                        if mine { reactions[i].chosenOrder = order }
                        reactions[i].count = Int32(clamping: Int64(reactions[i].count) + 1)
                    } else {
                        reactions.append(MessageReaction(value: value, count: 1, chosenOrder: mine ? order : nil))
                    }
                    changed = true
                }
            } else { continue }
            version = (version &* 16777619) &+ UInt32(event.id) &+ (event.version &* 31)
        }
        if changed {
            attributes.removeAll { $0 is ReactionsMessageAttribute }
            attributes.append(ReactionsMessageAttribute(canViewList: original?.canViewList ?? false, isTags: false,
                reactions: reactions, recentPeers: original?.recentPeers ?? [], topPeers: original?.topPeers ?? []))
        }
        return message.withUpdatedAttributes(attributes).withUpdatedStableVersion(stableVersion: version)
    }
}
