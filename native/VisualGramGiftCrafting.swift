import Foundation

// The stock signal emits the disk cache before the network response. Resolve
// once at completion so an old entry can't cancel discovery of new models.
enum DuckGramGiftCatalog {
    typealias Attribute = StarGift.UniqueGift.Attribute

    static func select(_ previous: [Attribute]?, _ current: [Attribute]?, forCrafting: Bool?) -> [Attribute]? {
        guard let current else { return previous }
        var model = false
        var pattern = false
        var backdrop = false
        for attribute in current {
            switch attribute {
            case let .model(_, _, _, crafted):
                if forCrafting == nil || forCrafting == crafted { model = true }
            case .pattern: pattern = true
            case .backdrop: backdrop = true
            default: break
            }
            if model && pattern && backdrop { return current }
        }
        return previous
    }

    private static let lock = NSLock()
    private static var lastRefresh: [Int64: TimeInterval] = [:]

    static func needsRefresh(account: Int64, now: TimeInterval) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if let previous = lastRefresh[account], now >= previous, now - previous < 60 { return false }
        lastRefresh[account] = now
        return true
    }
}

public enum VisualGramCraftResult { case success(VisualGramGift), failure(CraftStarGiftError) }

public extension VisualGramLocalAppearance {
    func localCraftReference(accountId: EnginePeer.Id, gift: StarGift.UniqueGift) -> StarGiftReference? {
        let value = self.appearance(accountId: accountId)
        guard value.enabled else { return nil }
        return value.gifts.first(where: { local in
            guard local.direction == .received, local.isHistoryOnly != true, case let .unique(unique) = local.gift else { return false }
            return unique.slug == gift.slug
        })?.reference(accountId: accountId)
    }
    // A manually selected NFT has no server slug. Use one collection sample for
    // the whole family while preserving each local serial, media and reference.
    func updateConfiguredCraftFamily(accountId: EnginePeer.Id, template gift: StarGift.UniqueGift) {
        guard !gift.flags.contains(.isBurned), (1...1000).contains(gift.craftChancePermille ?? 0) else { return }
        self.update(accountId: accountId) { value in
            for index in value.gifts.indices {
                let local = value.gifts[index]
                guard local.direction == .received, local.isHistoryOnly != true, local.isCrafted != true,
                      case let .unique(existing) = local.gift, existing.id < 0,
                      existing.slug.hasPrefix("custom-") || existing.slug.hasPrefix("DuckGramGift-"),
                      existing.giftId == gift.giftId, (existing.craftChancePermille ?? 0) == 0, !existing.flags.contains(.isBurned) else { continue }
                value.gifts[index].gift = Self.withCraftChance(existing, template: gift)
            }
        }
    }

    private static func withCraftChance(_ existing: StarGift.UniqueGift, template gift: StarGift.UniqueGift) -> StarGift {
        return .unique(StarGift.UniqueGift(id: existing.id, giftId: existing.giftId, title: existing.title, number: existing.number, slug: existing.slug, owner: existing.owner, attributes: existing.attributes, availability: existing.availability, giftAddress: existing.giftAddress, resellAmounts: existing.resellAmounts, resellForTonOnly: existing.resellForTonOnly, releasedBy: existing.releasedBy, valueAmount: existing.valueAmount, valueCurrency: existing.valueCurrency, valueUsdAmount: existing.valueUsdAmount, flags: existing.flags, themePeerId: existing.themePeerId, peerColor: existing.peerColor, hostPeerId: existing.hostPeerId, minOfferStars: existing.minOfferStars, minOfferNanotons: existing.minOfferNanotons, feeBps: existing.feeBps, craftChancePermille: gift.craftChancePermille))
    }

    func updateLocalCraftMetadata(accountId: EnginePeer.Id, reference: StarGiftReference, gift: StarGift.UniqueGift, collectionFallback: Bool = false) {
        self.updateLocalCraftBatch(accountId: accountId, updates: [(reference, gift)], collectionFallback: collectionFallback)
    }

    func updateLocalCraftBatch(accountId: EnginePeer.Id, updates: [(StarGiftReference, StarGift.UniqueGift)], collectionFallback: Bool = false) {
        guard !updates.isEmpty else { return }
        self.update(accountId: accountId) { value in
            let requested = Set(updates.map { $0.0 })
            let slugs = Set(updates.map { $0.1.slug })
            var positions: [StarGiftReference: Int] = [:]
            var ownedBySlug: [String: Set<Int>] = [:]
            for i in value.gifts.indices {
                let local = value.gifts[i]
                guard local.direction == .received, local.isHistoryOnly != true else { continue }
                if case let .unique(gift) = local.gift, slugs.contains(gift.slug) {
                    ownedBySlug[gift.slug, default: []].insert(i)
                }
                guard positions.count < requested.count, local.isCrafted != true else { continue }
                let ref = local.reference(accountId: accountId)
                if requested.contains(ref), positions[ref] == nil { positions[ref] = i }
            }
            for (reference, gift) in updates {
                guard let index = positions[reference],
                      case let .unique(existing) = value.gifts[index].gift,
                      existing.giftId == gift.giftId, !existing.flags.contains(.isBurned), !gift.flags.contains(.isBurned) else { continue }
                let isLegacy = existing.id < 0 && existing.slug.hasPrefix("Gift-") && UUID(uuidString: String(existing.slug.dropFirst(5))) != nil
                if collectionFallback && !isLegacy {
                    guard (existing.craftChancePermille ?? 0) == 0, (1...1000).contains(gift.craftChancePermille ?? 0) else { continue }
                    value.gifts[index].gift = Self.withCraftChance(existing, template: gift)
                    continue
                }
                guard existing.slug == gift.slug || isLegacy else { continue }
                // Refresh catalog metadata only. Keep local receipt, ownership, order,
                // sale price and any separate locally configured unlock date.
                let identifier = value.gifts[index].identifier
                guard ownedBySlug[gift.slug]?.contains(where: { value.gifts[$0].identifier != identifier }) != true else { continue }
                if gift.slug != existing.slug {
                    ownedBySlug[existing.slug]?.remove(index)
                    ownedBySlug[gift.slug, default: []].insert(index)
                }
                if existing.id < 0 {
                    value.gifts[index].gift = .unique(StarGift.UniqueGift(id: existing.id, giftId: gift.giftId, title: gift.title, number: gift.number, slug: gift.slug, owner: existing.owner, attributes: gift.attributes.filter { $0.attributeType != .originalInfo }, availability: gift.availability, giftAddress: nil, resellAmounts: nil, resellForTonOnly: false, releasedBy: gift.releasedBy, valueAmount: gift.valueAmount, valueCurrency: gift.valueCurrency, valueUsdAmount: gift.valueUsdAmount, flags: gift.flags, themePeerId: gift.themePeerId, peerColor: gift.peerColor, hostPeerId: nil, minOfferStars: nil, minOfferNanotons: nil, feeBps: nil, craftChancePermille: gift.craftChancePermille))
                } else { value.gifts[index].gift = .unique(gift) }
            }
        }
    }
    func craftableLocalGifts(accountId: EnginePeer.Id, giftId: Int64, now: Int32) -> [VisualGramGift] {
        let value = self.appearance(accountId: accountId)
        guard value.enabled else { return [] }
        return value.gifts.filter { local in
            guard local.direction == .received, local.isHistoryOnly != true, local.isCrafted != true,
                  (local.canCraftAt ?? 0) <= now, case let .unique(gift) = local.gift else { return false }
            return gift.giftId == giftId && (gift.craftChancePermille ?? 0) > 0 && !gift.flags.contains(.isBurned)
        }
    }

    // Resolve each reference to its first match in one pass, retaining the user's slot order.
    static func craftInputPositions(accountId: EnginePeer.Id, gifts: [VisualGramGift], references: [StarGiftReference]) -> [StarGiftReference: Int] {
        var missing = Set(references)
        var positions: [StarGiftReference: Int] = [:]
        for index in gifts.indices {
            let ref = gifts[index].reference(accountId: accountId)
            if missing.remove(ref) != nil {
                positions[ref] = index
                if missing.isEmpty { break }
            }
        }
        return positions
    }

    // All validation precedes consumption. Only owned local references can enter this path.
    func craftLocalGifts(accountId: EnginePeer.Id, references: [StarGiftReference], attributes: [StarGift.UniqueGift.Attribute], attributePermilles: [[Int32]], now: Int32, random: (Range<Int>) -> Int = { Int.random(in: $0) }) -> VisualGramCraftResult {
        guard (1...4).contains(references.count), Set(references).count == references.count,
              references.allSatisfy({ Self.isLocalReference($0) }),
              attributePermilles.indices.contains(references.count - 1),
              attributePermilles[references.count - 1].count >= references.count else { return .failure(.unavailable) }
        let models = attributes.filter { if case let .model(_, _, _, crafted) = $0 { return crafted }; return false }
        let patterns = attributes.filter { $0.attributeType == .pattern }
        let backdrops = attributes.filter { $0.attributeType == .backdrop }
        guard !models.isEmpty, !patterns.isEmpty, !backdrops.isEmpty else { return .failure(.unavailable) }
        var result: VisualGramCraftResult = .failure(.unavailable)
        let saved = self.updateValues { values in
            let key = String(accountId.toInt64())
            guard var owner = values[key], owner.enabled else { return }
            var inputs: [VisualGramGift] = []
            var uniques: [StarGift.UniqueGift] = []
            let positions = Self.craftInputPositions(accountId: accountId, gifts: owner.gifts, references: references)
            for reference in references {
                guard case let .message(id) = reference, id.peerId == accountId, let position = positions[reference] else { return }
                let local = owner.gifts[position]
                guard local.direction == .received, local.isHistoryOnly != true, local.isCrafted != true,
                      case let .unique(gift) = local.gift, !gift.flags.contains(.isBurned),
                      let chance = gift.craftChancePermille, chance > 0, chance <= 1000,
                      uniques.first.map({ $0.giftId == gift.giftId }) ?? true else { return }
                if let time = local.canCraftAt, now < time { result = .failure(.tooEarly(time)); return }
                inputs.append(local); uniques.append(gift)
            }
            let chance = min(1000, uniques.reduce(0) { $0 + Int($1.craftChancePermille ?? 0) })
            let succeeded = random(0..<1000) < chance
            let consumed = Set(inputs.map { $0.identifier })
            for index in owner.gifts.indices where consumed.contains(owner.gifts[index].identifier) {
                owner.gifts[index].isHistoryOnly = true
                owner.gifts[index].consumedAt = now
                owner.gifts[index].resaleStars = nil
                owner.gifts[index].resaleGrams = nil
                owner.gifts[index].savedToProfile = false
                owner.gifts[index].pinnedToTop = false
                owner.gifts[index].collectionIds = nil
            }
            owner.gramCardGiftIds?.removeAll { consumed.contains($0) }
            owner.gramCardPlacements = owner.gramCardPlacements?.filter { !consumed.contains($0.key) }
            if let id = owner.gramCardBackgroundId, consumed.contains(id) { owner.gramCardBackgroundId = nil }
            owner.giftOrder?.removeAll { consumed.contains($0) }
            if case let .starGift(id, _, _, _, _, _, _, _, _) = owner.emojiStatus?.content, uniques.contains(where: { $0.id == id }) {
                owner.overridesEmojiStatus = true; owner.emojiStatus = nil
            }
            if succeeded, !uniques.isEmpty {
                // Keep a real input number and its matching slug. The lower median
                // stays in the input range regardless of the selection order.
                let index = uniques.indices.sorted { uniques[$0].number < uniques[$1].number }[(uniques.count - 1) / 2]
                let first = uniques[index]
                func choose(_ type: StarGift.UniqueGift.Attribute.AttributeType, fallback: [StarGift.UniqueGift.Attribute]) -> StarGift.UniqueGift.Attribute {
                    let original = uniques.compactMap { $0.attributes.first(where: { $0.attributeType == type }) }
                    var groups: [(StarGift.UniqueGift.Attribute, Int)] = []
                    for attr in original {
                        if let index = groups.firstIndex(where: { $0.0 == attr }) { groups[index].1 += 1 }
                        else { groups.append((attr, 1)) }
                    }
                    var roll = random(0..<1000)
                    for (attr, count) in groups {
                        let probability = max(0, Int(attributePermilles[inputs.count - 1][count - 1]))
                        if roll < probability { return attr }; roll -= probability
                    }
                    return fallback[random(0..<fallback.count)]
                }
                let model = models[random(0..<models.count)]
                let pattern = choose(.pattern, fallback: patterns)
                let backdrop = choose(.backdrop, fallback: backdrops)
                let unique = StarGift.UniqueGift(id: first.id, giftId: first.giftId, title: first.title, number: first.number, slug: first.slug, owner: .peerId(accountId), attributes: [model, pattern, backdrop], availability: first.availability, giftAddress: nil, resellAmounts: nil, resellForTonOnly: false, releasedBy: first.releasedBy, valueAmount: first.valueAmount, valueCurrency: first.valueCurrency, valueUsdAmount: first.valueUsdAmount, flags: [], themePeerId: first.themePeerId, peerColor: first.peerColor, hostPeerId: nil, minOfferStars: nil, minOfferNanotons: nil, feeBps: nil, craftChancePermille: nil)
                var crafted = inputs[index]
                crafted.tonOwnerAddress = nil
                crafted.localIdentifier = UUID().uuidString; crafted.gift = .unique(unique)
                crafted.date = now; crafted.counterpartyId = nil; crafted.text = ""
                crafted.isHistoryOnly = false; crafted.isCrafted = true; crafted.canCraftAt = nil
                crafted.savedToProfile = true; crafted.pinnedToTop = false; crafted.collectionIds = nil
                crafted.resaleStars = nil; crafted.resaleGrams = nil; crafted.purchaseStars = nil; crafted.purchaseGrams = nil; crafted.purchaseBuyerId = nil
                owner.gifts.append(crafted)
                result = .success(crafted)
            } else { result = .failure(.craftFailed) }
            values[key] = owner
        }
        return saved ? result : .failure(.unavailable)
    }
}
