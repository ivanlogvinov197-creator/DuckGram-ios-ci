import Foundation
import Postbox

// Telegram stores timestamps in whole seconds. When the user types immediately
// after a gift, the high synthetic namespace must not put it below the reply.
public func visualGramChatPrecedes(_ lhs: EngineMessage.Index, _ rhs: EngineMessage.Index) -> Bool {
    if lhs.timestamp == rhs.timestamp {
        let leftLocal = lhs.id.namespace == Int32.max - 42
        let rightLocal = rhs.id.namespace == Int32.max - 42
        if leftLocal != rightLocal { return leftLocal }
    }
    return lhs < rhs
}

public func visualGramChatPreviewPeerIds(accountId: EnginePeer.Id) -> Set<EnginePeer.Id> {
    let profiles = VisualGramLocalAppearance.shared.snapshotValues()
    var ids = visualGramChatPreviewPeerIds(accountId: accountId, profiles: profiles)
    if let own = profiles[String(accountId.toInt64())], own.enabled, let chats = own.premiumChecklists {
        for key in chats.keys {
            if let id = Int64(key), VisualGramChecklist.supported(EnginePeer.Id(id)) { ids.insert(EnginePeer.Id(id)) }
        }
    }
    return ids
}

func visualGramChatPreviewPeerIds(accountId: EnginePeer.Id, profiles: [String: VisualGramAppearance]) -> Set<EnginePeer.Id> {
    let account = accountId.toInt64()
    var ids = Set<Int64>()
    for (key, profile) in profiles where profile.enabled {
        guard let peer = Int64(key) else { continue }
        if peer == account {
            ids.formUnion(profile.gifts.compactMap(\.counterpartyId))
            ids.formUnion((profile.premiumGifts ?? []).map(\.recipientId))
            ids.formUnion((profile.gramHistory ?? []).filter { $0.kind == .transfer }.compactMap(\.peerId))
            if let chats = profile.paidChatMessages {
                ids.formUnion(chats.keys.compactMap { Int64($0) })
            }
        } else if profile.gifts.contains(where: { $0.counterpartyId == account })
                    || (profile.premiumGifts ?? []).contains(where: { $0.recipientId == account }) {
            ids.insert(peer)
        }
    }
    return Set(ids.compactMap { id -> EnginePeer.Id? in
        guard id > 0, id < (Int64(1) << 59) else { return nil }
        let peer = EnginePeer.Id(id)
        return peer != accountId && peer.namespace == Namespaces.Peer.CloudUser ? peer : nil
    })
}

// These messages are rendered from the local gift store in both chat surfaces.
// One index per preview subscription. Keep only offsets, never a second
// collection or a copy of the messages after a logout or access change.
public final class VisualGramChatPreviewIndex {
    private let owner: EnginePeer.Id
    private let revision: Int32?
    private let offsets: [Int64: [Int]]

    public init(accountId: EnginePeer.Id) {
        self.owner = accountId
        let store = VisualGramLocalAppearance.shared
        let version = store.giftDisplayRevision
        let value = store.appearance(accountId: accountId)
        var grouped: [Int64: [Int]] = [:]
        if value.enabled, version != nil {
            for (index, gift) in value.gifts.enumerated() {
                if let id = gift.counterpartyId { grouped[id, default: []].append(index) }
            }
        }
        self.revision = version == store.giftDisplayRevision ? version : nil
        self.offsets = grouped
    }

    fileprivate func gifts(accountId: EnginePeer.Id, peerId: EnginePeer.Id) -> [VisualGramGift]? {
        guard self.owner == accountId, let revision = self.revision else { return nil }
        let store = VisualGramLocalAppearance.shared
        guard store.giftDisplayRevision == revision else { return nil }
        let value = store.appearance(accountId: accountId)
        guard value.enabled, store.giftDisplayRevision == revision else { return nil }
        let id = peerId.toInt64()
        return (self.offsets[id] ?? []).compactMap { index in
            guard value.gifts.indices.contains(index), value.gifts[index].counterpartyId == id else { return nil }
            return value.gifts[index]
        }
    }
}

public func visualGramChatGiftMessages(accountPeerId ownId: EnginePeer.Id, peer: EnginePeer, accountPeer: EnginePeer?, fromTimestamp: Int32?, throughTimestamp: Int32?, previewIndex: VisualGramChatPreviewIndex? = nil) -> [EngineMessage] {
    let peerId = peer.id
    guard VisualGramChecklist.supported(peerId) else { return [] }
    let appearance = VisualGramLocalAppearance.shared.appearance(accountId: ownId)
    let checklistData = appearance.enabled ? appearance.premiumChecklists?[String(peerId.toInt64())] : nil
    if peerId.namespace != Namespaces.Peer.CloudUser && checklistData == nil { return [] }
    let indexed = previewIndex?.gifts(accountId: ownId, peerId: peerId)
    let localGifts = VisualGramLocalAppearance.shared.chatGifts(accountId: ownId, peerId: peerId, indexedGifts: indexed)
    var result: [EngineMessage] = []
    var peers = SimpleDictionary<PeerId, Peer>()
    let chatPeer = peer._asPeer()
    peers[peerId] = chatPeer
    let hidden = VisualGramLocalAppearance.shared.hiddenChatGiftKeys(accountId: ownId, peerId: peerId)
    let ownPeer = accountPeer?._asPeer()
    if let ownPeer { peers[ownId] = ownPeer }

    func includesDate(_ date: Int32) -> Bool {
        return (fromTimestamp.map { date >= $0 } ?? true) && (throughTimestamp.map { date <= $0 } ?? true)
    }

    func appendMessage(identifier: String, date: Int32, version: UInt32, incoming: Bool, author: Peer?, action: TelegramMediaActionType? = nil, attributes: [MessageAttribute] = [], text: String = "", messageId: Int32? = nil, checklist: TelegramMediaTodo? = nil) {
        let hash = VisualGramLocalAppearance.chatGiftHash(identifier)
        var media: [Media] = action.map { [TelegramMediaAction(action: $0)] } ?? []
        if let checklist { media.append(checklist) }
        let message = Message(stableId: UInt32.max - 10000 - (hash % 100_000_000), stableVersion: version, id: MessageId(peerId: peerId, namespace: Int32.max - 42, id: messageId ?? (-Int32(hash & 0x3fffffff) - 1)), globallyUniqueId: nil, groupingKey: nil, groupInfo: nil, threadId: nil, timestamp: date, flags: incoming ? [.Incoming] : [], tags: [], globalTags: [], localTags: [], customTags: [], forwardInfo: nil, author: author, text: text, attributes: attributes, media: media, peers: peers, associatedMessages: SimpleDictionary<MessageId, Message>(), associatedMessageIds: [], associatedMedia: [:], associatedThreadInfo: nil, associatedStories: [:])
        result.append(EngineMessage(message))
    }

    if let checklistData, let lists = VisualGramChecklist.decode(checklistData) {
        for list in lists where includesDate(list.date) {
            appendMessage(identifier: "checklist:\(list.id)", date: list.date, version: list.version,
                          incoming: false, author: ownPeer, messageId: list.id, checklist: list.media(author: ownId))
        }
    }
    guard peerId.namespace == Namespaces.Peer.CloudUser else { return result }

    // Only build message media for the latest visible second in a preview.
    // Keep every tie for the existing MessageIndex comparator.
    var latest: Int32?
    if previewIndex != nil {
        for local in localGifts where includesDate(local.date) && (latest.map { local.date > $0 } ?? true) {
            let sender = local.direction == .received ? peerId : ownId
            if !hidden.contains(VisualGramLocalAppearance.chatGiftVisibilityKey(local, sender: sender.toInt64())) {
                latest = local.date
            }
        }
    }
    for local in localGifts where includesDate(local.date) && (previewIndex == nil || latest == local.date) {
        let sender = local.direction == .received ? peerId : ownId
        guard !hidden.contains(VisualGramLocalAppearance.chatGiftVisibilityKey(local, sender: sender.toInt64())) else { continue }
        var version = UInt32(bitPattern: local.date)
        for byte in local.text.utf8 { version = (version ^ UInt32(byte)) &* 16777619 }
        for byte in "\(local.assetIdentifier):\(local.purchaseStars ?? local.purchaseGrams ?? 0):\(local.savedToProfile ?? true):\(local.nameHidden ?? false):\(local.counterpartyId ?? 0):\(local.direction.rawValue)".utf8 { version = (version ^ UInt32(byte)) &* 16777619 }
        if let entities = local.textEntities {
            let encoder = JSONEncoder(); encoder.outputFormatting = .sortedKeys
            if let data = try? encoder.encode(entities) { for byte in data { version = (version ^ UInt32(byte)) &* 16777619 } }
        }
        let gift = local.displayGift(accountId: ownId)
        let incoming = local.direction == .received
        let senderId = incoming ? peerId : ownId
        let recipientId = incoming ? ownId : peerId
        let action: TelegramMediaActionType
        switch gift {
        case .generic:
            action = .starGift(gift: gift, convertStars: nil, text: local.text.isEmpty ? nil : local.text, entities: local.textEntities, nameHidden: local.nameHidden ?? false, savedToProfile: incoming, converted: false, upgraded: false, canUpgrade: false, upgradeStars: nil, isRefunded: false, isPrepaidUpgrade: false, upgradeMessageId: nil, peerId: nil, senderId: senderId, savedId: nil, prepaidUpgradeHash: nil, giftMessageId: nil, upgradeSeparate: false, isAuctionAcquired: false, toPeerId: recipientId, number: nil)
        case .unique:
            action = .starGiftUnique(gift: gift, isUpgrade: false, isTransferred: local.isTransferred ?? false, savedToProfile: incoming, canExportDate: nil, transferStars: nil, isRefunded: false, isPrepaidUpgrade: false, peerId: nil, senderId: (local.purchaseStars == nil && local.purchaseGrams == nil) ? senderId : nil, savedId: nil, resaleAmount: local.purchaseGrams.map { CurrencyAmount(amount: StarsAmount(value: $0, nanos: 0), currency: .ton) } ?? local.purchaseStars.map { CurrencyAmount(amount: StarsAmount(value: $0, nanos: 0), currency: .stars) }, canTransferDate: nil, canResaleDate: nil, dropOriginalDetailsStars: nil, assigned: false, fromOffer: false, canCraftAt: incoming && local.isCrafted != true && !local.isBurnedCollectible && (local.craftChance ?? 0) > 0 ? (local.canCraftAt ?? 0) : nil, isCrafted: local.isCrafted ?? false, text: local.text.isEmpty ? nil : local.text, entities: local.textEntities, nameHidden: local.nameHidden ?? false)
        }
        let purchaseAuthor = local.purchaseBuyerId.flatMap { peers[EnginePeer.Id($0)] }
        let attributes: [MessageAttribute] = (local.purchaseStars ?? local.purchaseGrams).map { _ in [VisualGramGiftPurchaseAttribute(stars: local.purchaseStars ?? 0, grams: local.purchaseGrams)] } ?? []
        appendMessage(identifier: local.identifier, date: local.date, version: version, incoming: incoming, author: purchaseAuthor ?? (incoming ? chatPeer : ownPeer), action: action, attributes: attributes)
    }
    if appearance.enabled {
        for transfer in appearance.gramHistory ?? [] where transfer.kind == .transfer && transfer.peerId == peerId.toInt64() && includesDate(transfer.date) {
            guard transfer.amount != 0, transfer.amount != Int64.min, !hidden.contains(transfer.id) else { continue }
            let incoming = transfer.amount > 0
            appendMessage(identifier: transfer.id, date: transfer.date, version: 0, incoming: incoming, author: incoming ? chatPeer : ownPeer, action: .gramTransfer(amount: abs(transfer.amount), peerAddress: VisualGramLocalAppearance.visualWalletAddress(peerId: chatPeer.id), transactionId: transfer.id, comment: transfer.comment, commentEncrypted: false, onrampProviderName: nil))
        }
        for message in appearance.paidChatMessages?[String(peerId.toInt64())] ?? [] where includesDate(message.date) && !hidden.contains(message.id) {
            appendMessage(identifier: message.id, date: message.date, version: 0, incoming: false, author: ownPeer, attributes: message.chatAttributes, text: message.text, messageId: message.messageId)
        }
    }
    if peerId != ownId {
        for (sender, recipient, incoming) in [(ownId, peerId, false), (peerId, ownId, true)] {
            let appearance = VisualGramLocalAppearance.shared.appearance(accountId: ownId, targetPeerId: sender)
            guard appearance.enabled else { continue }
            for gift in appearance.premiumGifts ?? [] where gift.recipientId == recipient.toInt64() && includesDate(gift.date) {
                guard !hidden.contains(gift.id) else { continue }
                guard gift.months > 0, gift.months <= Int32.max / 30 else { continue }
                let action = TelegramMediaActionType.giftPremium(currency: "XTR", amount: gift.stars, days: gift.months * 30, cryptoCurrency: nil, cryptoAmount: nil, text: gift.text.isEmpty ? nil : gift.text, entities: gift.entities)
                appendMessage(identifier: gift.id, date: gift.date, version: 0, incoming: incoming, author: incoming ? chatPeer : ownPeer, action: action)
            }
        }
    }
    return result
}
