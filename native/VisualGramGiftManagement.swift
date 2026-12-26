import Foundation

public struct VisualGramGiftCollection: Codable, Equatable {
    public var id: Int32
    public var title: String
    public init(id: Int32, title: String) { self.id = id; self.title = title }
}

public struct VisualGramScheduledGift: Codable, Equatable {
    public struct Series: Codable, Equatable {
        public let id: String
        public let count: Int
        public let interval: Int
    }
    public var series: Series?
    public var id: String
    public var targetPeerId: Int64
    public var gift: VisualGramGift
    public var deliveryDate: Int32

    public init(targetPeerId: Int64, gift: VisualGramGift, deliveryDate: Int32) {
        self.id = UUID().uuidString
        self.targetPeerId = targetPeerId
        self.gift = gift
        self.deliveryDate = deliveryDate
    }
}

public extension VisualGramLocalAppearance {
    static func orderedOwnedGifts(in value: VisualGramAppearance) -> [VisualGramGift] {
        let owned = value.gifts.filter { $0.direction == .received && $0.isHistoryOnly != true }
        var ranks: [String: Int] = [:]
        for (index, id) in (value.giftOrder ?? []).enumerated() where ranks[id] == nil { ranks[id] = index }
        var pins: [String: Int] = [:]
        for (index, key) in (value.giftPinOrder ?? []).enumerated() where pins[key] == nil { pins[key] = index }
        func precedes(_ lhs: Int, _ rhs: Int) -> Bool {
            let a = owned[lhs], b = owned[rhs]
            if (a.pinnedToTop == true) != (b.pinnedToTop == true) { return a.pinnedToTop == true }
            if a.pinnedToTop == true, !pins.isEmpty, case let .unique(first) = a.gift, case let .unique(second) = b.gift {
                let left = pins["local:" + first.slug] ?? Int.max
                let right = pins["local:" + second.slug] ?? Int.max
                if left != right { return left < right }
            }
            if value.giftOrder != nil {
                let first = ranks[a.identifier] ?? Int.max, second = ranks[b.identifier] ?? Int.max
                if first != second { return first < second }
            } else if a.pinnedToTop != true, a.date != b.date { return a.date > b.date }
            return lhs < rhs
        }
        guard owned.indices.dropFirst().contains(where: { precedes($0, $0 - 1) }) else { return owned }
        return owned.indices.sorted(by: precedes).map { owned[$0] }
    }

    static func operationSnapshot(_ gift: VisualGramGift, kind: VisualGramGift.OperationKind? = nil, legacy: Bool = false) -> VisualGramGift {
        var result = gift
        result.localIdentifier = legacy ? "operation:" + gift.identifier : "operation:" + UUID().uuidString
        result.operationSourceId = gift.identifier
        if kind == .craft, let consumedAt = gift.consumedAt { result.date = consumedAt }
        result.operationKind = kind ?? (gift.direction == .sent ? (gift.isTransferred == true ? .transfer : .sent) : (gift.purchaseStars != nil || gift.purchaseGrams != nil ? .purchase : (gift.isCrafted == true && gift.counterpartyId == nil ? .craft : .received)))
        result.operationEventId = nil; result.operationEventKind = nil; result.operationUndo = nil
        result.operationSenderId = nil; result.operationRecipientId = nil
        result.operationInputs = nil; result.operationResult = nil; result.operationSucceeded = nil
        result.isHistoryOnly = true; result.resaleStars = nil; result.resaleGrams = nil
        return result
    }

    static func giftOperations(in value: VisualGramAppearance) -> [VisualGramGift] {
        return (value.giftOperationHistory ?? value.gifts.map { Self.operationSnapshot($0, legacy: true) }).map { item in
            var item = item
            if let rawKind = item.operationEventKind, let kind = VisualGramGift.OperationKind(rawValue: rawKind) { item.operationKind = kind }
            if item.operationEventId == nil, item.operationKind == .craft, item.counterpartyId != nil || item.direction == .sent {
                item.operationKind = item.direction == .sent ? (item.isTransferred == true ? .transfer : .sent) : .received
            }
            return item
        }.sorted { $0.date > $1.date }
    }

    static func recordGiftOperations(previous: VisualGramAppearance?, value: inout VisualGramAppearance) {
        guard value.enabled || !value.gifts.isEmpty || value.giftOperationHistory != nil else { return }
        if value.giftOperationHistory == nil { value.giftOperationHistory = (previous?.gifts ?? []).map { Self.operationSnapshot($0, legacy: true) } }
        let old = previous?.gifts ?? []
        let ids = Set(old.map { $0.identifier })
        let added = value.gifts.filter { !ids.contains($0.identifier) }
        value.giftOperationHistory?.append(contentsOf: added.map { Self.operationSnapshot($0) })
        // Failed crafting has no newly inserted result. Record it once without
        // turning consumed inputs into active gifts or changing their model.
        let previousActive = Set(old.filter { $0.direction == .received && $0.isHistoryOnly != true }.map { $0.identifier })
        if added.isEmpty, let consumed = value.gifts.first(where: { current in
            current.direction == .received && current.isHistoryOnly == true && current.consumedAt != nil && previousActive.contains(current.identifier)
        }) { value.giftOperationHistory?.append(Self.operationSnapshot(consumed, kind: .craft)) }
    }

    @discardableResult
    func editGiftDetails(accountId: EnginePeer.Id, targetPeerId: EnginePeer.Id, identifier: String, history: Bool, counterpartyId: Int64?, date: Int32, text: String, tonOwnerAddress: String? = nil) -> Bool {
        if let address = tonOwnerAddress, !address.isEmpty, !VisualGramGift.validTonOwnerAddress(address) { return false }
        var edited = false
        let saved = self.updateValues(recordOperations: false) { values in
            let key = String(targetPeerId.toInt64())
            guard var value = values[key] else { return }
            var operations = Self.giftOperations(in: value)
            let record: VisualGramGift?
            if history { record = operations.first(where: { $0.identifier == identifier }) }
            else { record = value.gifts.first(where: { $0.identifier == identifier && $0.direction == .received && $0.isHistoryOnly != true }) }
            guard let original = record else { return }
            if original.direction == .sent && counterpartyId == nil { return }
            let sourceId = history ? original.operationSourceId : original.identifier
            let sourceIndex = value.gifts.firstIndex(where: { $0.identifier == sourceId && $0.date == original.date && $0.assetIdentifier == original.assetIdentifier })
            var mirror: (String, Int, VisualGramGift)?
            if sourceIndex != nil, let previousPeer = original.counterpartyId, previousPeer != targetPeerId.toInt64(), let other = values[String(previousPeer)], let index = other.gifts.firstIndex(where: { $0.assetIdentifier == original.assetIdentifier && $0.date == original.date && $0.counterpartyId == targetPeerId.toInt64() && $0.direction != original.direction }) {
                mirror = (String(previousPeer), index, other.gifts[index])
            }
            if let mirror, let newPeer = counterpartyId, newPeer != original.counterpartyId, mirror.2.direction == .received && mirror.2.isHistoryOnly != true,
               values[String(newPeer)]?.gifts.contains(where: { $0.assetIdentifier == original.assetIdentifier && $0.direction == .received && $0.isHistoryOnly != true && $0.identifier != mirror.2.identifier }) == true { return }
            if let index = sourceIndex {
                if let address = tonOwnerAddress {
                    guard !history, case .unique = original.gift else { return }
                    let owner = address.contains(".") ? address.lowercased() : address
                    value.gifts[index].tonOwnerAddress = owner.isEmpty ? nil : owner
                }
                value.gifts[index].counterpartyId = counterpartyId; value.gifts[index].date = date; value.gifts[index].text = text; value.gifts[index].textEntities = nil
                if mirror != nil, original.direction == .sent, counterpartyId == targetPeerId.toInt64() {
                    value.gifts[index].direction = .received; value.gifts[index].isHistoryOnly = false
                }
            }
            let operationIndex = history ? operations.firstIndex(where: { $0.identifier == identifier }) : operations.lastIndex(where: { $0.operationSourceId == identifier })
            if let index = operationIndex { operations[index].counterpartyId = counterpartyId; operations[index].date = date; operations[index].text = text; operations[index].textEntities = nil }
            value.giftOperationHistory = operations
            values[key] = value
            if let (oldKey, index, previous) = mirror {
                var other = values[oldKey] ?? VisualGramAppearance()
                var mirrored = previous; mirrored.counterpartyId = targetPeerId.toInt64(); mirrored.date = date; mirrored.text = text; mirrored.textEntities = nil
                if let newPeer = counterpartyId, String(newPeer) == oldKey {
                    other.gifts[index] = mirrored; values[oldKey] = other
                } else {
                    Self.removeGiftData(from: &other, identifiers: [previous.identifier]); values[oldKey] = other
                    if let newPeer = counterpartyId, newPeer != targetPeerId.toInt64() {
                        var target = values[String(newPeer)] ?? VisualGramAppearance(); target.enabled = true
                        Self.insertGift(mirrored, into: &target); values[String(newPeer)] = target
                    }
                }
                if counterpartyId == original.counterpartyId, var other = values[oldKey] {
                    var ledger = Self.giftOperations(in: other)
                    if let index = ledger.lastIndex(where: { $0.operationSourceId == previous.identifier && $0.date == previous.date }) { ledger[index].date = date; ledger[index].text = text; ledger[index].textEntities = nil }
                    other.giftOperationHistory = ledger; values[oldKey] = other
                }
            }
            Self.editGiftOperationNarrative(original, profile: targetPeerId.toInt64(), counterparty: counterpartyId, date: date, text: text, values: &values)
            edited = true
        }
        return saved && edited
    }

    @discardableResult
    func saveGiftOrder(accountId: EnginePeer.Id, targetPeerId: EnginePeer.Id, identifiers: [String]) -> Bool {
        var saved = false
        let committed = self.updateValues { values in
            let key = String(targetPeerId.toInt64())
            guard var value = values[key] else { return }
            let owned = value.gifts.filter { $0.direction == .received && $0.isHistoryOnly != true }
            guard identifiers.count == owned.count, Set(identifiers).count == identifiers.count,
                  Set(identifiers) == Set(owned.map { $0.identifier }) else { return }
            let byId = Dictionary(owned.map { ($0.identifier, $0) }, uniquingKeysWith: { first, _ in first })
            // Telegram always renders pinned gifts first. Preserve that invariant
            // in storage as well, so the editor agrees with the profile.
            let ordered = identifiers.compactMap { byId[$0] }
            let normalized = ordered.filter { $0.pinnedToTop == true } + ordered.filter { $0.pinnedToTop != true }
            value.giftOrder = normalized.map { $0.identifier }
            if let pins = value.giftPinOrder {
                // The local-only editor can reorder local slots, never the Telegram slots.
                let localKeys = Set(pins.filter { $0.hasPrefix("local:") })
                var reordered = normalized.compactMap { item -> String? in
                    guard item.pinnedToTop == true, case let .unique(nft) = item.gift else { return nil }
                    let key = "local:" + nft.slug
                    return localKeys.contains(key) ? key : nil
                }.makeIterator()
                value.giftPinOrder = pins.compactMap { $0.hasPrefix("local:") ? reordered.next() : $0 }
            }
            var index = 0
            value.gifts = value.gifts.map { gift in
                guard gift.direction == .received && gift.isHistoryOnly != true else { return gift }
                defer { index += 1 }
                return normalized[index]
            }
            values[key] = value
            saved = true
        }
        return saved && committed
    }
    func chatGifts(accountId: EnginePeer.Id, peerId: EnginePeer.Id, indexedGifts: [VisualGramGift]? = nil) -> [VisualGramGift] {
        let own = indexedGifts ?? {
            let value = self.appearance(accountId: accountId)
            return value.enabled ? value.gifts.filter { $0.counterpartyId == peerId.toInt64() } : []
        }()
        guard peerId != accountId else { return own }
        let other = self.appearance(accountId: accountId, targetPeerId: peerId)
        guard other.enabled, let first = other.gifts.firstIndex(where: { $0.counterpartyId == accountId.toInt64() }) else { return own }

        // Sender and recipient can refer to the same transfer by either ID.
        // A shared mirror alone does not make two ordinary gifts identical.
        struct Key: Hashable {
            let sent: Bool
            let asset: String
            let id: String
        }
        var ids = Set<String>(), records = Set<Key>(), mirrors = Set<Key>(), transfers = Set<Key>()
        func key(_ gift: VisualGramGift, _ id: String) -> Key {
            return Key(sent: gift.direction == .sent, asset: gift.assetIdentifier, id: id)
        }
        func remember(_ gift: VisualGramGift) {
            let id = gift.identifier
            ids.insert(id)
            records.insert(key(gift, id))
            if let mirror = gift.cloudMirrorId { mirrors.insert(key(gift, mirror)) }
            if case .unique = gift.gift { transfers.insert(key(gift, String(gift.date))) }
        }
        for gift in own { remember(gift) }
        var result = own
        for gift in other.gifts[first...] where gift.counterpartyId == accountId.toInt64() {
            var reverse = gift
            reverse.direction = gift.direction == .received ? .sent : .received
            reverse.counterpartyId = peerId.toInt64()
            let id = reverse.identifier
            if ids.contains(id) || mirrors.contains(key(reverse, id)) { continue }
            if let mirror = reverse.cloudMirrorId, records.contains(key(reverse, mirror)) { continue }
            if case .unique = reverse.gift, transfers.contains(key(reverse, String(reverse.date))) { continue }
            remember(reverse)
            result.append(reverse)
        }
        return result
    }

    func rescheduleGift(id: String, deliveryDate: Int32) {
        self.updateValues { values in
            for key in Array(values.keys) {
                if let index = values[key]?.scheduledGifts?.firstIndex(where: { $0.id == id }) { values[key]?.scheduledGifts?[index].deliveryDate = deliveryDate }
            }
        }
    }

    func editScheduledGift(id: String, gift: VisualGramGift, deliveryDate: Int32) {
        self.updateValues { values in
            for key in Array(values.keys) {
                if let index = values[key]?.scheduledGifts?.firstIndex(where: { $0.id == id && $0.gift.identifier == gift.identifier }) {
                    values[key]?.scheduledGifts?[index].gift = gift
                    values[key]?.scheduledGifts?[index].deliveryDate = deliveryDate
                }
            }
        }
    }

    func cancelScheduledGift(id: String) {
        self.updateValues { values in
            for key in Array(values.keys) { values[key]?.scheduledGifts?.removeAll { $0.id == id } }
        }
    }

    @discardableResult
    func addGift(accountId: EnginePeer.Id, targetPeerId: EnginePeer.Id, gift: VisualGramGift) -> Bool {
        self.addGifts(accountId: accountId, targetPeerId: targetPeerId, gifts: [gift])
    }

    @discardableResult
    func addGifts(accountId: EnginePeer.Id, targetPeerId: EnginePeer.Id, gifts: [VisualGramGift]) -> Bool {
        self.updateValues { values in
            for gift in gifts { Self.insertDeliveredGift(gift, targetPeerId: targetPeerId, values: &values) }
        }
    }

    static func insertDeliveredGift(_ gift: VisualGramGift, targetPeerId: EnginePeer.Id, values: inout [String: VisualGramAppearance]) {
        let key = String(targetPeerId.toInt64())
        var target = values[key] ?? VisualGramAppearance(); target.enabled = true
        if gift.direction == .sent, let recipient = gift.counterpartyId {
            var incoming = gift; incoming.direction = .received; incoming.counterpartyId = targetPeerId.toInt64(); incoming.isHistoryOnly = false
            if recipient == targetPeerId.toInt64() { Self.insertGift(incoming, into: &target) }
            else {
                var outgoing = gift; outgoing.isHistoryOnly = true; Self.insertGift(outgoing, into: &target)
                let recipientKey = String(recipient)
                var owner = values[recipientKey] ?? VisualGramAppearance(); owner.enabled = true
                Self.insertGift(incoming, into: &owner); values[recipientKey] = owner
            }
        } else { Self.insertGift(gift, into: &target) }
        values[key] = target
    }

    @discardableResult
    func moveGift(accountId: EnginePeer.Id, targetPeerId: EnginePeer.Id, identifier: String, offset: Int) -> Bool {
        var moved = false
        self.update(accountId: accountId, targetPeerId: targetPeerId) { value in
            guard let index = value.gifts.firstIndex(where: { $0.identifier == identifier }) else { return }
            let destination = index + offset
            guard value.gifts.indices.contains(destination), destination != index else { return }
            let gift = value.gifts.remove(at: index)
            value.gifts.insert(gift, at: destination)
            value.giftOrder = value.gifts.map { $0.identifier }
            moved = true
        }
        return moved
    }

    static func nftSlugs(from input: String) -> [String]? {
        let tokens = input.components(separatedBy: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ",;"))).filter { !$0.isEmpty }
        guard !tokens.isEmpty, tokens.count <= 100 else { return nil }
        var result: [String] = []
        var seen = Set<String>()
        for token in tokens {
            let slug: String
            if token.contains("/") {
                let urlText = token.hasPrefix("http") ? token : "https://" + token
                guard let url = URL(string: urlText), ["t.me", "telegram.me"].contains(url.host?.lowercased() ?? ""), url.path.hasPrefix("/nft/") else { return nil }
                slug = url.lastPathComponent
            } else { slug = token }
            guard slug.range(of: "^[A-Za-z0-9]+-[0-9]+$", options: .regularExpression) != nil else { return nil }
            if seen.insert(slug.lowercased()).inserted { result.append(slug) }
        }
        return result
    }

    private static func insertGift(_ gift: VisualGramGift, into value: inout VisualGramAppearance) {
        value.gifts.removeAll { existing in
            if existing.identifier == gift.identifier { return true }
            if case .unique = gift.gift {
                return gift.direction == .received && existing.direction == .received && existing.isHistoryOnly != true && existing.assetIdentifier == gift.assetIdentifier
            }
            return false
        }
        value.gifts.append(gift)
    }

    @discardableResult
    func scheduleGift(accountId: EnginePeer.Id, targetPeerId: EnginePeer.Id, gift: VisualGramGift, deliveryDate: Int32) -> Bool {
        self.scheduleGifts(accountId: accountId, targetPeerId: targetPeerId, gifts: [gift], deliveryDate: deliveryDate)
    }

    @discardableResult
    func scheduleGifts(accountId: EnginePeer.Id, targetPeerId: EnginePeer.Id, gifts: [VisualGramGift], deliveryDate: Int32) -> Bool {
        self.updateValues { values in
            let targetKey = String(targetPeerId.toInt64())
            var target = values[targetKey] ?? VisualGramAppearance()
            target.enabled = true
            values[targetKey] = target
            let identifiers = Set(gifts.map { $0.identifier })
            for key in Array(values.keys) {
                values[key]?.scheduledGifts?.removeAll { $0.targetPeerId == targetPeerId.toInt64() && identifiers.contains($0.gift.identifier) }
            }
            let accountKey = String(accountId.toInt64())
            var value = values[accountKey] ?? VisualGramAppearance()
            var queue = value.scheduledGifts ?? []
            queue.append(contentsOf: gifts.map { VisualGramScheduledGift(targetPeerId: targetPeerId.toInt64(), gift: $0, deliveryDate: deliveryDate) })
            value.scheduledGifts = queue
            values[accountKey] = value
        }
    }

    // The first card and the remaining queue must survive or fail as one write.
    // Delivery runs on device time. The immediate card keeps its Telegram timestamp.
    func startOrdinarySeries(accountId: EnginePeer.Id, targetPeerId: EnginePeer.Id, gifts: [VisualGramGift], firstDelivery: Int32?, interval: Int, now: Int32) -> String? {
        guard (2 ... 500).contains(gifts.count), (1 ... 86399).contains(interval),
              gifts.allSatisfy({ if case .generic = $0.gift { return true }; return false }),
              Set(gifts.map { $0.identifier }).count == gifts.count else { return nil }
        let start = Int64(firstDelivery ?? now)
        guard start > 0, start + Int64((gifts.count - 1) * interval) < Int64(Int32.max) else { return nil }
        let series = VisualGramScheduledGift.Series(id: UUID().uuidString, count: gifts.count, interval: interval)
        let key = String(accountId.toInt64())
        let saved = self.updateValues { values in
            if firstDelivery == nil { Self.insertDeliveredGift(gifts[0], targetPeerId: targetPeerId, values: &values) }
            var account = values[key] ?? VisualGramAppearance()
            var queue = account.scheduledGifts ?? []
            for i in gifts.indices where i > 0 || firstDelivery != nil {
                let time = Int32(start + Int64(i * interval))
                var gift = gifts[i]
                gift.date = time
                var item = VisualGramScheduledGift(targetPeerId: targetPeerId.toInt64(), gift: gift, deliveryDate: time)
                item.series = series
                queue.append(item)
            }
            account.scheduledGifts = queue
            values[key] = account
        }
        return saved ? series.id : nil
    }

    func stopOrdinarySeries(accountId: EnginePeer.Id, targetPeerId: EnginePeer.Id, seriesId: String) -> Bool {
        let key = String(accountId.toInt64())
        var removed = false
        let saved = self.updateValues { values in
            values[key]?.scheduledGifts?.removeAll { item in
                guard item.series?.id == seriesId, item.targetPeerId == targetPeerId.toInt64() else { return false }
                removed = true
                return true
            }
        }
        return saved && removed
    }

    // Removal and insertion share one persisted transaction, so reopening cannot deliver twice.
    @discardableResult
    func deliverScheduledGifts(accountId: EnginePeer.Id, now: Int32) -> [VisualGramScheduledGift] {
        guard (self.appearance(accountId: accountId).scheduledGifts ?? []).contains(where: { $0.deliveryDate <= now }) else { return [] }
        var delivered: [VisualGramScheduledGift] = []
        let saved = self.updateValues { values in
            let accountKey = String(accountId.toInt64())
            var value = values[accountKey] ?? VisualGramAppearance()
            delivered = (value.scheduledGifts ?? []).filter { $0.deliveryDate <= now }.sorted { $0.deliveryDate < $1.deliveryDate }
            value.scheduledGifts?.removeAll { $0.deliveryDate <= now }
            values[accountKey] = value
            for pending in delivered {
                var gift = pending.gift
                gift.date = pending.deliveryDate
                Self.insertDeliveredGift(gift, targetPeerId: EnginePeer.Id(pending.targetPeerId), values: &values)
            }
        }
        return saved ? delivered : []
    }

    static func isLocalReference(_ reference: StarGiftReference?) -> Bool {
        if case let .message(messageId) = reference { return messageId.namespace == Int32.max - 42 }
        return false
    }

    // Synthetic message ids are compact. A collision must never make an action
    // operate on whichever gift happens to appear first in the profile.
    internal static func uniqueLocalGiftIndex(in gifts: [VisualGramGift], owner: EnginePeer.Id, reference: StarGiftReference?) -> Int? {
        guard Self.isLocalReference(reference), case let .message(id) = reference, id.peerId == owner else { return nil }
        var result: Int?
        for index in gifts.indices where gifts[index].localReferenceId == id.id {
            if result != nil { return nil }
            result = index
        }
        return result
    }

    func localGift(accountId: EnginePeer.Id, reference: StarGiftReference?) -> VisualGramGift? {
        guard Self.isLocalReference(reference), case let .message(id) = reference else { return nil }
        let gifts = self.appearance(accountId: accountId, targetPeerId: id.peerId).gifts
        guard let index = Self.uniqueLocalGiftIndex(in: gifts, owner: id.peerId, reference: reference) else { return nil }
        return gifts[index]
    }

    // Read-only preview samples provide the original media and valid attribute combinations.
    // This creates a private visual collectible, without calling an upgrade/payment RPC.
    static let localGiftUpgradeStars: Int64 = 25

    func upgradeLocalGift(accountId: EnginePeer.Id, reference: StarGiftReference?, preview: StarGiftUpgradePreview, keepOriginalInfo: Bool, template: StarGift.UniqueGift? = nil, catalogGift: StarGift.Gift? = nil) -> ProfileGiftsContext.State.StarGift? {
        guard case let .message(messageId) = reference, messageId.peerId == accountId,
              let local = self.localGift(accountId: accountId, reference: reference), local.direction == .received,
              local.isHistoryOnly != true, case let .generic(stored) = local.gift else { return nil }
        let generic = catalogGift ?? stored
        guard generic.id == stored.id, generic.upgradeStars != nil else { return nil }
        guard let unique = Self.makeUpgradedGift(generic, preview: preview, ownerId: messageId.peerId, template: template) else { return nil }
        var result: VisualGramGift?
        let saved = self.updateValues { values in
            let key = String(messageId.peerId.toInt64())
            guard var value = values[key], let index = Self.uniqueLocalGiftIndex(in: value.gifts, owner: messageId.peerId, reference: reference),
                  value.gifts[index].identifier == local.identifier,
                  value.gifts[index].direction == .received, value.gifts[index].isHistoryOnly != true,
                  case let .generic(current) = value.gifts[index].gift, current.id == generic.id,
                  (catalogGift ?? current).upgradeStars != nil,
                  let balance = value.stars, balance >= Self.localGiftUpgradeStars else { return }
            value.stars = balance - Self.localGiftUpgradeStars
            Self.recordStarsTransaction(value: &value, amount: -Self.localGiftUpgradeStars, kind: .adjustment,
                peerId: nil, gift: .unique(unique), title: VisualGramGift.StarsTransaction.upgradeTitle,
                now: Int32(clamping: Int64(Date().timeIntervalSince1970)))
            value.gifts[index].localIdentifier = local.identifier
            value.gifts[index].gift = .unique(unique)
            value.gifts[index].hidesOriginalInfo = !keepOriginalInfo
            result = value.gifts[index]
            values[key] = value
        }
        guard saved else { return nil }
        return result?.profileGift(accountId: messageId.peerId, sender: nil)
    }

    static func makeUpgradedGift(_ generic: StarGift.Gift, preview: StarGiftUpgradePreview, ownerId: EnginePeer.Id, template: StarGift.UniqueGift? = nil) -> StarGift.UniqueGift? {
        guard generic.upgradeStars != nil, template == nil || template?.giftId == generic.id else { return nil }
        guard let model = preview.attributes.filter({ if case let .model(_, _, _, crafted) = $0 { return !crafted }; return false }).randomElement(),
              let pattern = preview.attributes.filter({ $0.attributeType == .pattern }).randomElement(),
              let backdrop = preview.attributes.filter({ $0.attributeType == .backdrop }).randomElement() else { return nil }
        let number = template?.number ?? Int32.random(in: 1 ... max(1, generic.availability?.total ?? Int32.max))
        let title = template?.title ?? generic.title ?? "Gift"
        return StarGift.UniqueGift(id: -Int64.random(in: 1 ... Int64.max), giftId: generic.id,
            title: title, number: number,
            slug: template?.slug ?? "DuckGramGift-\(UUID().uuidString)", owner: .peerId(ownerId), attributes: [model, pattern, backdrop],
            availability: template?.availability ?? .init(issued: 0, total: 0), giftAddress: nil, resellAmounts: nil,
            resellForTonOnly: false, releasedBy: generic.releasedBy, valueAmount: nil, valueCurrency: nil,
            valueUsdAmount: nil, flags: [], themePeerId: nil, peerColor: nil, hostPeerId: nil,
            minOfferStars: nil, minOfferNanotons: nil, feeBps: nil, craftChancePermille: template?.craftChancePermille)
    }

    @discardableResult
    func updateGift(accountId: EnginePeer.Id, reference: StarGiftReference?, change: (inout VisualGramGift) -> Void) -> Bool {
        guard self.canManageLocalGift(accountId: accountId, reference: reference), let gift = self.localGift(accountId: accountId, reference: reference), case let .message(id) = reference else { return false }
        var changed = false
        let saved = self.updateValues { values in
            let key = String(id.peerId.toInt64())
            guard var value = values[key], value.enabled,
                  let index = Self.uniqueLocalGiftIndex(in: value.gifts, owner: id.peerId, reference: reference),
                  value.gifts[index].identifier == gift.identifier, value.gifts[index].direction == .received,
                  value.gifts[index].isHistoryOnly != true else { return }
            change(&value.gifts[index])
            values[key] = value
            changed = true
        }
        return saved && changed
    }

    func removeLocalGifts(accountId: EnginePeer.Id, targetPeerId: EnginePeer.Id? = nil, identifiers: Set<String>) {
        self.update(accountId: accountId, targetPeerId: targetPeerId) { value in Self.removeGiftData(from: &value, identifiers: identifiers) }
    }

    func deleteSelectedGifts(targetPeerId: EnginePeer.Id, identifiers: Set<String>) -> Bool {
        guard !identifiers.isEmpty else { return false }
        var deleted = false
        let saved = self.updateValues { values in
            let key = String(targetPeerId.toInt64())
            guard var value = values[key] else { return }
            let selected = value.gifts.filter { identifiers.contains($0.identifier) }
            guard selected.count == identifiers.count, Set(selected.map { $0.identifier }) == identifiers,
                  selected.allSatisfy({ $0.direction == .received && $0.isHistoryOnly != true }) else { return }
            Self.removeGiftData(from: &value, identifiers: identifiers)
            values[key] = value
            deleted = true
        }
        return saved && deleted
    }

    static func removeGiftData(from value: inout VisualGramAppearance, identifiers: Set<String>) {
            guard !identifiers.isEmpty else { return }
            if value.giftPinOrder != nil {
                let removedPins = Set(value.gifts.compactMap { gift -> String? in
                    guard identifiers.contains(gift.identifier), gift.direction == .received,
                          gift.isHistoryOnly != true, case let .unique(nft) = gift.gift else { return nil }
                    return "local:" + nft.slug
                })
                value.giftPinOrder?.removeAll { removedPins.contains($0) }
            }
            if case let .starGift(id, _, _, _, _, _, _, _, _) = value.emojiStatus?.content,
               value.gifts.contains(where: { local in
                   guard identifiers.contains(local.identifier), local.direction == .received, local.isHistoryOnly != true,
                         case let .unique(gift) = local.gift else { return false }
                   return gift.id == id
               }) {
                value.overridesEmojiStatus = true
                value.emojiStatus = nil
            }
            value.gifts.removeAll { identifiers.contains($0.identifier) }
            value.giftOrder?.removeAll { identifiers.contains($0) }
            value.gramCardGiftIds?.removeAll { identifiers.contains($0) }
            value.gramCardPlacements = value.gramCardPlacements?.filter { !identifiers.contains($0.key) }
            if let id = value.gramCardBackgroundId, identifiers.contains(id) { value.gramCardBackgroundId = nil }
    }

    func reorderGifts(accountId: EnginePeer.Id, targetPeerId: EnginePeer.Id? = nil, references: [StarGiftReference]) {
        let target = targetPeerId ?? accountId
        self.update(accountId: accountId, targetPeerId: target) { value in
            let byReference = Dictionary(value.gifts.enumerated().map { ($0.element.reference(accountId: target), $0.offset) }, uniquingKeysWith: { first, _ in first })
            var seen = Set<Int>()
            let ranked = references.compactMap { byReference[$0] }.filter { seen.insert($0).inserted }
            value.gifts = (ranked + value.gifts.indices.filter { !seen.contains($0) }).map { value.gifts[$0] }
        }
    }

    static func publicGiftOrder(order: [String]?, pins: [String]) -> [String] {
        let prefix = "pin:v1:"
        return [prefix] + pins.map { prefix + $0 } + (order ?? [])
    }

    // No Telegram reference is retained by the menu. In particular, two hearts with
    // the same catalogue id are different instances. Never fall back to row indices.
    static func telegramGiftKey(_ item: ProfileGiftsContext.State.StarGift, owner: EnginePeer.Id) -> String? {
        guard item.savedToProfile, !Self.isLocalReference(item.reference) else { return nil }
        let scope = "tg/\(owner.toInt64())/"
        switch item.gift {
        case let .unique(nft):
            guard !nft.slug.isEmpty else { return nil }
            return scope + "u/" + nft.slug.lowercased()
        case let .generic(gift):
            switch item.reference {
            case let .message(id):
                return scope + "m/\(id.peerId.toInt64())/\(id.namespace)/\(id.id)/\(gift.id)"
            case let .peer(peer, id) where peer == owner:
                return scope + "p/\(id)/\(gift.id)"
            default:
                return nil
            }
        }
    }

    enum TelegramGiftAction {
        case hide, restore
        case transferCopy(EnginePeer.Id)
    }

    // Deliberately has no Account, Network, Payments or ProfileGiftsContext argument.
    // Only the private overlay, its normal demo outbox and journal can change.
    @discardableResult
    func applyTelegramGifts(accountId: EnginePeer.Id, items: [VisualGramCollectionImport.Item], action: TelegramGiftAction, now: Int32) -> Bool {
        let keys = items.compactMap { $0.ownedKey }
        let scope = "tg/\(accountId.toInt64())/"
        guard !keys.isEmpty, keys.count == items.count, Set(keys).count == keys.count,
              keys.allSatisfy({ $0.hasPrefix(scope) }) else { return false }
        let recipient: EnginePeer.Id?
        switch action {
        case let .transferCopy(peer):
            guard peer != accountId, peer.namespace == Namespaces.Peer.CloudUser, peer.toInt64() > 0 else { return false }
            recipient = peer
        default:
            recipient = nil
        }
        var applied = false
        let saved = self.updateValues(recordOperations: recipient != nil) { values in
            let ownerKey = String(accountId.toInt64())
            var owner = values[ownerKey] ?? VisualGramAppearance()
            var hidden = owner.hiddenTelegramGifts ?? [:]
            if case .restore = action {
                guard keys.allSatisfy({ hidden[$0] != nil }) else { return }
                for key in keys { hidden.removeValue(forKey: key) }
            } else {
                guard keys.allSatisfy({ hidden[$0] == nil }) else { return }
                owner.enabled = true
                if let recipient {
                    let targetKey = String(recipient.toInt64())
                    var target = values[targetKey] ?? VisualGramAppearance()
                    var existing = Set(target.gifts.compactMap { item -> String? in
                        guard item.direction == .received, item.isHistoryOnly != true,
                              case let .unique(nft) = item.gift else { return nil }
                        return nft.slug.lowercased()
                    })
                    // Stage locally. Reject a duplicate NFT without replacing anyone's copy.
                    for (key, item) in zip(keys, items) {
                        if case let .unique(nft) = item.gift, !existing.insert(nft.slug.lowercased()).inserted { return }
                        var sent = VisualGramGift(gift: item.gift, counterpartyId: recipient.toInt64(), direction: .sent, date: now, text: "")
                        sent.gift = sent.displayGift(accountId: accountId)
                        sent.isTransferred = true
                        sent.isHistoryOnly = true
                        owner.gifts.append(sent)
                        hidden[key] = sent.identifier
                        var received = sent
                        received.direction = .received
                        received.counterpartyId = accountId.toInt64()
                        received.isHistoryOnly = false
                        received.savedToProfile = true
                        target.gifts.append(received)
                    }
                    target.enabled = true
                    values[targetKey] = target
                } else {
                    for key in keys { hidden[key] = "hidden" }
                }
            }
            owner.hiddenTelegramGifts = hidden.isEmpty ? nil : hidden
            values[ownerKey] = owner
            applied = true
        }
        return saved && applied
    }

    static func readPublicGiftOrder(_ value: inout VisualGramAppearance) {
        let prefix = "pin:v1:"
        guard let order = value.giftOrder, order.first == prefix else { return }
        let pins = order.dropFirst().prefix { $0.hasPrefix(prefix) }
        value.giftPinOrder = pins.map { String($0.dropFirst(prefix.count)) }
        let rest = order.dropFirst(1 + pins.count)
        value.giftOrder = rest.isEmpty ? nil : Array(rest)
    }

    private static func pinKey(_ item: ProfileGiftsContext.State.StarGift) -> String? {
        guard case let .unique(nft) = item.gift else { return nil }
        return (Self.isLocalReference(item.reference) ? "local:" : "nft:") + nft.slug
    }

    // Only a mixed edit is intercepted. A rejection must never fall through to
    // Telegram, even when the new list is empty or contains only real gifts.
    static func usesLocalPins(_ value: VisualGramAppearance, references: [StarGiftReference]) -> Bool {
        if references.contains(where: { Self.isLocalReference($0) }) { return true }
        guard value.enabled else { return false }
        return value.gifts.contains {
            $0.direction == .received && $0.isHistoryOnly != true && $0.savedToProfile != false &&
                (value.giftPinOrder != nil || $0.pinnedToTop == true)
        }
    }

    @discardableResult
    func saveProfilePins(peerId: EnginePeer.Id, state: ProfileGiftsContext.State, references: [StarGiftReference], limit: Int) -> Bool {
        let requested = Set(references)
        guard requested.count == references.count, requested.count <= limit else { return false }
        var keys: [StarGiftReference: String] = [:]
        for list in [state.gifts, state.filteredGifts] {
            for item in list {
                guard let ref = item.reference, requested.contains(ref), let key = Self.pinKey(item) else { continue }
                guard item.savedToProfile || Self.isLocalReference(ref) else { return false }
                guard keys[ref] == nil || keys[ref] == key else { return false }
                keys[ref] = key
            }
        }
        let order = references.compactMap { keys[$0] }
        guard order.count == references.count, Set(order).count == order.count else { return false }
        var applied = false
        let written = self.updateValues(recordOperations: false) { values in
            let profileKey = String(peerId.toInt64())
            guard var value = values[profileKey], value.enabled else { return }
            var remaining = Set(references.filter { Self.isLocalReference($0) })
            var localOrder: [StarGiftReference: String] = [:]
            for i in value.gifts.indices where value.gifts[i].direction == .received && value.gifts[i].isHistoryOnly != true {
                let ref = value.gifts[i].reference(accountId: peerId)
                if requested.contains(ref) {
                    guard remaining.remove(ref) != nil, case let .unique(nft) = value.gifts[i].gift,
                          keys[ref] == "local:" + nft.slug else { return }
                    value.gifts[i].pinnedToTop = true
                    value.gifts[i].savedToProfile = true
                    localOrder[ref] = value.gifts[i].identifier
                } else if value.gifts[i].pinnedToTop == true {
                    value.gifts[i].pinnedToTop = false
                }
            }
            guard remaining.isEmpty else { return }
            value.giftPinOrder = order
            if let previous = value.giftOrder {
                let ids = references.compactMap { localOrder[$0] }
                let moved = Set(ids)
                value.giftOrder = ids + previous.filter { !moved.contains($0) }
            }
            values[profileKey] = value
            applied = true
        }
        return written && applied
    }

    func profileState(_ server: ProfileGiftsContext.State, accountId: EnginePeer.Id, peerId: EnginePeer.Id, collectionId: Int32?, senders: [Int64: EnginePeer] = [:], pinLimit: Int = 6) -> ProfileGiftsContext.State {
        let value = self.appearance(accountId: accountId, targetPeerId: peerId)
        guard value.enabled else { return server }
        var result = server
        var localSlugs = Set<String>()
        var gifts: [ProfileGiftsContext.State.StarGift] = []
        var orderRanks: [StarGiftReference: Int]?
        var positions: [String: Int] = [:]
        if let order = value.giftOrder, server.sorting == .date, collectionId == nil {
            orderRanks = [:]
            for (index, id) in order.enumerated() { positions[id] = index }
        }
        for item in value.gifts where item.direction == .received && item.isHistoryOnly != true {
            if let collectionId, !(item.collectionIds ?? []).contains(collectionId) { continue }
            if case let .unique(gift) = item.gift { localSlugs.insert(gift.slug) }
            guard accountId == peerId || item.savedToProfile != false else { continue }
            var displayed = item.profileGift(accountId: peerId, sender: item.counterpartyId.flatMap { senders[$0] })
            if !displayed.savedToProfile && displayed.pinnedToTop { displayed = displayed.withPinnedToTop(false) }
            if let reference = displayed.reference, let rank = positions[item.identifier] { orderRanks?[reference] = rank }
            gifts.append(displayed)
        }
        let hidden = accountId == peerId ? value.hiddenTelegramGifts : nil
        if gifts.isEmpty && localSlugs.isEmpty && orderRanks == nil && hidden == nil { return server }
        let keepRemote: (ProfileGiftsContext.State.StarGift) -> Bool = { item in
            if let hidden, let key = Self.telegramGiftKey(item, owner: peerId), hidden[key] != nil { return false }
            if case let .unique(gift) = item.gift { return !localSlugs.contains(gift.slug) }; return true
        }
        result.gifts = server.gifts.isEmpty ? gifts : gifts + server.gifts.filter(keepRemote)
        let types: ProfileGiftsContext.Filters = [.unlimited, .limitedUpgradable, .limitedNonUpgradable, .unique]
        let allTypes = server.filter.intersection(types).isEmpty || server.filter.isSuperset(of: types)
        let allVisible = server.filter.contains(.displayed) && server.filter.contains(.hidden)
        let matching = allTypes && allVisible ? gifts : gifts.filter { item in
            if item.savedToProfile && !server.filter.contains(.displayed) { return false }
            if !item.savedToProfile && !server.filter.contains(.hidden) { return false }
            if allTypes { return true }
            switch item.gift {
            case .unique: return server.filter.contains(.unique)
            case let .generic(gift):
                return server.filter.contains(gift.availability == nil ? .unlimited : (gift.upgradeStars == nil ? .limitedNonUpgradable : .limitedUpgradable))
            }
        }
        let remote = server.filteredGifts.filter(keepRemote)
        result.filteredGifts = remote.isEmpty ? matching : matching + remote
        result.count = max(0, (server.count ?? Int32(server.filteredGifts.count)) - Int32(server.filteredGifts.count - remote.count)) + Int32(matching.count)
        // Resolve once against the full list so filtering cannot free a pin slot.
        // Old profiles have independent flags: keep the visible local pins first.
        var pinRanks: [String: Int] = [:]
        let usesPins = gifts.contains { $0.savedToProfile && (value.giftPinOrder != nil || $0.pinnedToTop) }
        if usesPins {
            let visibleLocal = Set(gifts.compactMap { item in
                item.pinnedToTop && item.savedToProfile ? Self.pinKey(item) : nil
            })
            let order = value.giftPinOrder ?? result.gifts.compactMap { item in
                item.pinnedToTop && item.savedToProfile ? Self.pinKey(item) : nil
            }
            for key in order where pinRanks.count < pinLimit && pinRanks[key] == nil {
                if key.hasPrefix("local:") && !visibleLocal.contains(key) { continue }
                if key.hasPrefix("nft:"), let hidden, hidden["tg/\(peerId.toInt64())/u/" + key.dropFirst(4).lowercased()] != nil { continue }
                pinRanks[key] = pinRanks.count
            }
        }
        func arrange(_ source: [ProfileGiftsContext.State.StarGift]) -> [ProfileGiftsContext.State.StarGift] {
            var items = source
            if usesPins {
                var occupied = Set<Int>()
                var ordered: [(Int, ProfileGiftsContext.State.StarGift)] = []
                var rest: [ProfileGiftsContext.State.StarGift] = []
                rest.reserveCapacity(source.count)
                for item in source {
                    let local = Self.isLocalReference(item.reference)
                    if item.savedToProfile, (!local || item.pinnedToTop),
                       let key = Self.pinKey(item), let rank = pinRanks[key], occupied.insert(rank).inserted {
                        ordered.append((rank, item.pinnedToTop ? item : item.withPinnedToTop(true)))
                    } else {
                        rest.append(item.pinnedToTop ? item.withPinnedToTop(false) : item)
                    }
                }
                let pinned = ordered.sorted { $0.0 < $1.0 }.map { $0.1 }
                if orderRanks == nil {
                    if server.sorting == .date && collectionId == nil { rest.sort { $0.date > $1.date } }
                    return pinned + rest
                }
                items = pinned + rest
            }
            if let ranks = orderRanks {
                let scores = items.map { item in
                    item.pinnedToTop ? -1 : (item.reference.flatMap { ranks[$0] } ?? Int.max)
                }
                guard scores.indices.dropFirst().contains(where: { scores[$0 - 1] > scores[$0] }) else { return items }
                return scores.indices.sorted { lhs, rhs in
                    scores[lhs] == scores[rhs] ? lhs < rhs : scores[lhs] < scores[rhs]
                }.map { items[$0] }
            }
            let pinned = items.filter { $0.pinnedToTop }
            let other = items.filter { !$0.pinnedToTop }
            return pinned + (server.sorting == .date && collectionId == nil ? other.sorted { $0.date > $1.date } : other)
        }
        result.gifts = arrange(result.gifts)
        if server.gifts.isEmpty && remote.isEmpty && matching.count == gifts.count {
            result.filteredGifts = result.gifts
        } else {
            result.filteredGifts = arrange(result.filteredGifts)
        }
        return result
    }

    func collection(accountId: EnginePeer.Id, targetPeerId: EnginePeer.Id? = nil, id: Int32) -> StarGiftCollection? {
        let value = self.appearance(accountId: accountId, targetPeerId: targetPeerId)
        guard let collection = value.collections?.first(where: { $0.id == id }) else { return nil }
        let gifts = value.gifts.filter { $0.direction == .received && $0.isHistoryOnly != true && (accountId == (targetPeerId ?? accountId) || $0.savedToProfile != false) && ($0.collectionIds ?? []).contains(id) }
        var icon: TelegramMediaFile?
        if let first = gifts.first {
            switch first.gift {
            case let .generic(gift): icon = gift.file
            case let .unique(gift):
                for attribute in gift.attributes { if case let .model(_, file, _, _) = attribute { icon = file; break } }
            }
        }
        return StarGiftCollection(id: id, title: collection.title, icon: icon, count: Int32(gifts.count), hash: 0)
    }

    func createCollection(accountId: EnginePeer.Id, targetPeerId: EnginePeer.Id? = nil, title: String, references: [StarGiftReference]) -> StarGiftCollection? {
        var id: Int32 = -1
        let target = targetPeerId ?? accountId
        self.update(accountId: accountId, targetPeerId: target) { value in
            let used = Set((value.collections ?? []).map { $0.id })
            while used.contains(id) && id > Int32.min { id -= 1 }
            value.collections = (value.collections ?? []) + [VisualGramGiftCollection(id: id, title: String(title.prefix(40)))]
            for index in value.gifts.indices where references.contains(value.gifts[index].reference(accountId: target)) {
                value.gifts[index].collectionIds = (value.gifts[index].collectionIds ?? []) + [id]
            }
        }
        return self.collection(accountId: accountId, targetPeerId: target, id: id)
    }

    func updateCollection(accountId: EnginePeer.Id, targetPeerId: EnginePeer.Id? = nil, id: Int32, actions: [ProfileGiftsCollectionsContext.UpdateAction]) {
        for action in actions {
            switch action {
            case let .updateTitle(title):
                self.update(accountId: accountId, targetPeerId: targetPeerId) { value in
                    if let index = value.collections?.firstIndex(where: { $0.id == id }) { value.collections?[index].title = String(title.prefix(40)) }
                }
            case let .addGifts(gifts):
                for gift in gifts {
                    _ = self.updateGift(accountId: accountId, reference: gift.reference) { local in
                        if !(local.collectionIds ?? []).contains(id) { local.collectionIds = (local.collectionIds ?? []) + [id] }
                    }
                }
            case let .removeGifts(references):
                for reference in references { _ = self.updateGift(accountId: accountId, reference: reference) { $0.collectionIds?.removeAll { $0 == id } } }
            case let .reorderGifts(references): self.reorderGifts(accountId: accountId, targetPeerId: targetPeerId, references: references)
            }
        }
    }

    func collectionsState(_ server: ProfileGiftsCollectionsContext.State, accountId: EnginePeer.Id, peerId: EnginePeer.Id) -> ProfileGiftsCollectionsContext.State {
        let value = self.appearance(accountId: accountId, targetPeerId: peerId)
        guard value.enabled else { return server }
        var result = server
        result.collections = (value.collections ?? []).compactMap { self.collection(accountId: accountId, targetPeerId: peerId, id: $0.id) } + server.collections.map { collection in
            let added = value.gifts.filter { $0.direction == .received && $0.isHistoryOnly != true && (accountId == peerId || $0.savedToProfile != false) && ($0.collectionIds ?? []).contains(collection.id) }.count
            return StarGiftCollection(id: collection.id, title: collection.title, icon: collection.icon, count: collection.count + Int32(added), hash: collection.hash)
        }
        return result
    }
}

public extension VisualGramLocalAppearance {
    // The resale catalog uses .uniqueGift without a saved reference. Its
    // displayed owner, unlike a slug alone, distinguishes local copies.
    func localCatalogReference(_ gift: StarGift.UniqueGift) -> StarGiftReference? {
        guard case let .peerId(owner) = gift.owner, let value = self.snapshotValues()[String(owner.toInt64())],
              value.enabled else { return nil }
        let local = value.gifts.first { candidate in
            guard candidate.direction == .received, candidate.isHistoryOnly != true,
                  case let .unique(stored) = candidate.gift else { return false }
            return stored.id == gift.id && stored.slug == gift.slug
        }
        return local?.reference(accountId: owner)
    }

    // The same generic gift can be received repeatedly. Its catalog id, date
    // or sender cannot identify a stored copy. Recheck the exact local id
    // under the write lock, including the case of a synthetic hash collision.
    @discardableResult
    func deleteLocalOrdinaryGift(accountId: EnginePeer.Id, reference: StarGiftReference, expectedIdentifier: String? = nil, expectedGiftId: Int64? = nil) -> Bool {
        guard Self.isLocalReference(reference), case let .message(id) = reference, id.peerId == accountId else { return false }
        var deleted = false
        let saved = self.updateValues { values in
            let key = String(accountId.toInt64())
            guard var value = values[key], value.enabled else { return }
            let matches = value.gifts.filter { $0.reference(accountId: accountId) == reference }
            guard matches.count == 1, let local = matches.first, local.direction == .received,
                  local.isHistoryOnly != true, case let .generic(gift) = local.gift,
                  expectedIdentifier == nil || expectedIdentifier == local.identifier,
                  expectedGiftId == nil || expectedGiftId == gift.id else { return }
            Self.removeGiftData(from: &value, identifiers: [local.identifier])
            values[key] = value
            deleted = true
        }
        return saved && deleted
    }
}
