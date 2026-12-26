import CryptoKit
import Foundation
import Postbox
import SwiftSignalKit

/// Message IDs are account-local in one-to-one chats. The sender's ID is useful
/// only on their own devices. The remote match also checks date, direction,
/// text, UTF-16 ranges and document IDs with a per-conversation key.
public struct VisualGramEmojiRecord: Codable, Equatable {
    struct Item: Codable, Equatable {
        let offset: Int
        let length: Int
        let fileId: Int64
    }

    let sender: Int64
    let messageId: Int32
    let date: Int32
    let digest: String
    let items: [Item]

    static func valid(_ items: [Item], in text: String) -> Bool {
        guard (1...100).contains(items.count), text.utf16.count <= 4096 else { return false }
        // Only accept a complete Character. Foundation may round a UTF-16
        // range that splits a surrogate pair or a joined emoji on Darwin.
        var cursor = text.startIndex
        var offset = 0
        for item in items {
            guard item.fileId > 0, item.offset >= offset, item.offset <= 4096,
                  (1...64).contains(item.length) else { return false }
            while cursor < text.endIndex && offset < item.offset {
                let next = text.index(after: cursor)
                offset += text[cursor..<next].utf16.count
                cursor = next
            }
            guard offset == item.offset, cursor < text.endIndex else { return false }
            let next = text.index(after: cursor)
            let character = text[cursor..<next]
            guard character.utf16.count == item.length,
                  character.unicodeScalars.contains(where: { $0.value > 127 && ($0.properties.isEmoji || $0.value == 0x20e3) })
            else { return false }
            cursor = next
            offset += item.length
        }
        return true
    }

    static func content(sender: Int64, recipient: Int64, id: Int32, date: Int32, items: [Item], text: String) -> Data {
        var header = "duckgram-emoji-v1:\(sender):\(recipient):\(id):\(date)"
        for item in items {
            header += ":\(item.offset),\(item.length),\(item.fileId)"
        }
        return Data(SHA256.hash(data: Data((header + "\n" + text).utf8)))
    }

    static func fingerprint(key: Data, content: Data) -> String {
        let mac = HMAC<SHA256>.authenticationCode(for: content, using: SymmetricKey(data: key))
        return mac.map { String(format: "%02x", $0) }.joined()
    }
}

public enum VisualGramPremiumEmoji {
    public static func canCompose(accountId: PeerId, peerId: PeerId?) -> Bool {
        guard let peerId, peerId != accountId, peerId.namespace == Namespaces.Peer.CloudUser else { return false }
        return VisualGramLocalAppearance.shared.hasVisualPremium(accountId: accountId)
    }

    public static func observe(accountId: PeerId, peerId: PeerId) {
        guard peerId.namespace == Namespaces.Peer.CloudUser, peerId != accountId else { return }
        VisualGramCloudSync.shared.observeEmojiChat(accountId: accountId.toInt64(), peerId: peerId.toInt64())
    }

    private struct Pending {
        let account: PeerId
        let peer: PeerId
        let items: [VisualGramEmojiRecord.Item]
        let expires: TimeInterval
    }

    // The only value crossing the enqueue/ack boundary is the random outgoing
    // ID and its emoji metadata. No draft, message text or key is persisted.
    private static let lock = NSLock()
    private static var pending: [Int64: Pending] = [:]

    static func normalize(_ message: EnqueueMessage, account: TelegramUser, peer: PeerId, randomId: Int64, cached: (MediaId) -> Media?) -> EnqueueMessage {
        guard !account.isPremium, account.id != peer, peer.namespace == Namespaces.Peer.CloudUser,
              case let .message(text, attributes, stickers, media, thread, reply, story, group, correlation, _) = message,
              let entities = attributes.compactMap({ $0 as? TextEntitiesMessageAttribute }).first?.entities,
              entities.contains(where: { if case .CustomEmoji = $0.type { return true }; return false }),
              canCompose(accountId: account.id, peerId: peer) else { return message }

        var items: [VisualGramEmojiRecord.Item] = []
        var filtered = stickers
        let plain = entities.filter { entity in
            guard case let .CustomEmoji(_, fileId) = entity.type else { return true }
            let id = MediaId(namespace: Namespaces.Media.CloudFile, id: fileId)
            let file = (stickers[id] ?? cached(id)) as? TelegramMediaFile
            if let file, file.isCustomEmoji && !file.isPremiumEmoji { return true }
            filtered.removeValue(forKey: id)
            if file?.isPremiumEmoji == true, entity.range.lowerBound >= 0, entity.range.upperBound <= 4096 {
                items.append(.init(offset: entity.range.lowerBound, length: entity.range.count, fileId: fileId))
            }
            return false
        }
        guard plain.count != entities.count else { return message }
        var result = attributes.filter { !($0 is TextEntitiesMessageAttribute) }
        if !plain.isEmpty { result.append(TextEntitiesMessageAttribute(entities: plain)) }
        items.sort { $0.offset < $1.offset }
        if media == nil, thread == nil, story == nil, group == nil,
           !attributes.contains(where: { $0 is PaidStarsMessageAttribute || $0 is OutgoingScheduleInfoMessageAttribute || $0 is OutgoingQuickReplyMessageAttribute }),
           VisualGramEmojiRecord.valid(items, in: text) {
            let now = ProcessInfo.processInfo.systemUptime
            lock.lock()
            pending = pending.filter { $0.value.expires > now }
            if pending.count < 512 {
                pending[randomId] = Pending(account: account.id, peer: peer, items: items, expires: now + 1800)
            }
            lock.unlock()
        }
        // Only the Unicode fallback and normal formatting enter Telegram's
        // outgoing queue. In particular no pack 'bubble up' hint is forwarded.
        return .message(text: text, attributes: result, inlineStickers: filtered, mediaReference: media,
                        threadId: thread, replyToMessageId: reply, replyToStoryId: story,
                        localGroupingKey: group, correlationId: correlation, bubbleUpEmojiOrStickersets: [])
    }

    /// Selection in a rendered bubble can include the local emoji layer.
    /// Retain only emoji that the original Telegram message actually contains.
    static func cleanQuote(_ quote: EngineMessageReplyQuote, original: Message) -> EngineMessageReplyQuote {
        guard quote.richText == nil, original.id.peerId.namespace == Namespaces.Peer.CloudUser else { return quote }
        let originals = Set((original.textEntitiesAttribute?.entities ?? []).compactMap { entity -> Int64? in
            if case let .CustomEmoji(_, fileId) = entity.type { return fileId }
            return nil
        })
        var clean = quote
        clean.entities.removeAll { entity in
            if case let .CustomEmoji(_, fileId) = entity.type { return !originals.contains(fileId) }
            return false
        }
        return clean
    }

    static func delivered(account: PeerId, outgoing: Message, id: Int32, date: Int32, text: String) {
        guard outgoing.id.namespace == Namespaces.Message.Local, id > 0, date > 0,
              let info = outgoing.attributes.compactMap({ $0 as? OutgoingMessageInfoAttribute }).first else { return }
        lock.lock()
        let item = pending.removeValue(forKey: info.uniqueId)
        lock.unlock()
        guard let item, item.account == account, item.peer == outgoing.id.peerId,
              item.expires > ProcessInfo.processInfo.systemUptime, text.utf8.elementsEqual(outgoing.text.utf8),
              let sender = VisualGramCloudIdentity.accountId(localPeerId: account.toInt64()),
              let recipient = VisualGramCloudIdentity.accountId(localPeerId: item.peer.toInt64()) else { return }
        let content = VisualGramEmojiRecord.content(sender: sender, recipient: recipient, id: id, date: date, items: item.items, text: text)
        self.observe(accountId: account, peerId: item.peer)
        self.publish(item, content: content, sender: sender, id: id, date: date, attempts: 4)
    }

    // An immediate first send may be acknowledged before the chat key arrives.
    // Only keep a short-lived digest during the wait, never the user's text.
    private static func publish(_ item: Pending, content: Data, sender: Int64, id: Int32, date: Int32, attempts: Int) {
        let sync = VisualGramCloudSync.shared
        guard sync.enabled else { return }
        let a = item.account.toInt64()
        let p = item.peer.toInt64()
        guard let key = sync.emojiKey(accountId: a, peerId: p), key.count == 32 else {
            if attempts > 0 {
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                    self.publish(item, content: content, sender: sender, id: id, date: date, attempts: attempts - 1)
                }
            }
            return
        }
        guard sync.canUsePremiumEmoji(accountId: a, peerId: p) else { return }
        let digest = VisualGramEmojiRecord.fingerprint(key: key, content: content)
        sync.publishEmoji(accountId: a, peerId: p, record: .init(sender: sender, messageId: id, date: date, digest: digest, items: item.items))
    }
}

/// A resolver is scoped to one chat history. Never write decorated messages to
/// Postbox: forwarding and all other Telegram clients must keep the plain text.
public final class VisualGramEmojiHistory {
    private let updates = ValuePromise<Bool>(false, ignoreRepeated: false)
    public var changes: Signal<Bool, NoError> { self.updates.get() }
    private let lock = NSLock()
    private var files: [Int64: TelegramMediaFile] = [:]
    private var fetching = Set<Int64>()
    private var retry: [Int64: TimeInterval] = [:]

    public init() {}

    private func resolve(_ ids: Set<Int64>, engine: TelegramEngine) -> [Int64: TelegramMediaFile] {
        let now = ProcessInfo.processInfo.systemUptime
        self.lock.lock()
        if self.files.count > 1024 { self.files = self.files.filter { ids.contains($0.key) } }
        self.retry = self.retry.filter { $0.value > now }
        let missing = ids.filter { self.files[$0] == nil && self.retry[$0] == nil }.subtracting(self.fetching)
        self.fetching.formUnion(missing)
        let available = self.files
        self.lock.unlock()
        if !missing.isEmpty {
            let _ = (engine.stickers.resolveInlineStickers(fileIds: Array(missing))
            |> deliverOnMainQueue).startStandalone(next: { [weak self] result in
                guard let self else { return }
                var changed = false
                self.lock.lock()
                for id in missing {
                    if let file = result[id], file.fileId.id == id, file.isCustomEmoji {
                        self.files[id] = file
                        changed = true
                    } else {
                        self.retry[id] = ProcessInfo.processInfo.systemUptime + 120
                    }
                }
                self.fetching.subtract(missing)
                self.lock.unlock()
                if changed { self.updates.set(true) }
            })
        }
        return available
    }

    public func decorate(account: PeerId, peer: PeerId, messages: [Message], engine: TelegramEngine) -> [MessageId: Message] {
        guard peer.namespace == Namespaces.Peer.CloudUser, account != peer else { return [:] }
        let sync = VisualGramCloudSync.shared
        let a = account.toInt64(), p = peer.toInt64()
        guard let key = sync.emojiKey(accountId: a, peerId: p), key.count == 32,
              let own = VisualGramCloudIdentity.accountId(localPeerId: a),
              let other = VisualGramCloudIdentity.accountId(localPeerId: p) else { return [:] }
        let records = sync.emojiRecords(accountId: a, peerId: p)
        guard !records.isEmpty else { return [:] }
        let byDate = Dictionary(grouping: records, by: { $0.date })
        var matches: [MessageId: VisualGramEmojiRecord] = [:]
        var duplicates = Set<MessageId>()
        let candidates = Dictionary(grouping: messages.filter {
            $0.id.peerId == peer && $0.id.namespace == Namespaces.Message.Cloud && byDate[$0.timestamp] != nil
            && $0.forwardInfo == nil && !$0.text.isEmpty && $0.media.isEmpty
            && !$0.attributes.contains(where: { $0 is EditedMessageAttribute || $0 is PaidStarsMessageAttribute })
        }, by: { $0.timestamp })
        for (date, group) in candidates {
            for record in byDate[date] ?? [] {
                let sent = record.sender == own
                guard (sent || record.sender == other), record.messageId > 0, record.digest.utf8.count == 64 else { continue }
                let found = group.filter { message in
                    guard message.author?.id == (sent ? account : peer),
                          message.flags.contains(.Incoming) != sent,
                          (!sent || message.id.id == record.messageId),
                          VisualGramEmojiRecord.valid(record.items, in: message.text) else { return false }
                    let content = VisualGramEmojiRecord.content(sender: record.sender, recipient: sent ? other : own, id: record.messageId, date: date, items: record.items, text: message.text)
                    return record.digest == VisualGramEmojiRecord.fingerprint(key: key, content: content)
                }
                // Two identical incoming messages in a single server second
                // cannot safely be told apart on the recipient's device.
                guard found.count == 1, let id = found.first?.id else { continue }
                if matches.updateValue(record, forKey: id) != nil { duplicates.insert(id) }
            }
        }
        for id in duplicates { matches[id] = nil }
        guard !matches.isEmpty else { return [:] }
        let ids = Set(matches.values.flatMap { $0.items.map(\.fileId) })
        guard ids.count <= 1024 else { return [:] }
        let available = self.resolve(ids, engine: engine)
        var result: [MessageId: Message] = [:]
        for message in messages {
            guard let record = matches[message.id] else { continue }
            var entities = message.textEntitiesAttribute?.entities ?? []
            var associated = message.associatedMedia
            var version = message.stableVersion
            let text = message.text as NSString
            for item in record.items {
                let range = item.offset ..< item.offset + item.length
                guard let file = available[item.fileId],
                      file.attributes.contains(where: {
                          if case let .CustomEmoji(_, _, alt, _) = $0 {
                              return alt == text.substring(with: NSRange(location: item.offset, length: item.length))
                          }
                          return false
                      }), !entities.contains(where: {
                          if case .CustomEmoji = $0.type { return $0.range.overlaps(range) }
                          return false
                      }) else { continue }
                associated[file.fileId] = file
                entities.append(MessageTextEntity(range: range, type: .CustomEmoji(stickerPack: nil, fileId: item.fileId)))
                version = (version &* 16777619) ^ UInt32(truncatingIfNeeded: item.fileId) ^ UInt32(item.offset)
            }
            guard entities.count > (message.textEntitiesAttribute?.entities.count ?? 0) else { continue }
            var attributes = message.attributes.filter { !($0 is TextEntitiesMessageAttribute) }
            attributes.append(TextEntitiesMessageAttribute(entities: entities.sorted { $0.range.lowerBound < $1.range.lowerBound }))
            result[message.id] = Message(stableId: message.stableId, stableVersion: version == message.stableVersion ? version &+ 1 : version,
                id: message.id, globallyUniqueId: message.globallyUniqueId, groupingKey: message.groupingKey, groupInfo: message.groupInfo,
                threadId: message.threadId, timestamp: message.timestamp, flags: message.flags, tags: message.tags, globalTags: message.globalTags,
                localTags: message.localTags, customTags: message.customTags, forwardInfo: message.forwardInfo, author: message.author,
                text: message.text, attributes: attributes, media: message.media, peers: message.peers, associatedMessages: message.associatedMessages,
                associatedMessageIds: message.associatedMessageIds, associatedMedia: associated, associatedThreadInfo: message.associatedThreadInfo,
                associatedStories: message.associatedStories)
        }
        return result
    }
}
