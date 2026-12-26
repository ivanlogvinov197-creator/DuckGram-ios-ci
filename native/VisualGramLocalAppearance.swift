import Foundation
import Postbox
import SwiftSignalKit

public enum VisualGramNameColor: Codable, Equatable {
    case preset(Int32), collectible(PeerCollectibleColor)
    public var peerColor: PeerColor {
        switch self { case let .preset(value): return .preset(PeerNameColor(rawValue: value)); case let .collectible(value): return .collectible(value) }
    }
    public init(_ value: PeerColor) {
        switch value { case let .preset(color): self = .preset(color.rawValue); case let .collectible(color): self = .collectible(color) }
    }
}

public struct VisualGramUsername: Codable, Equatable {
    public var name: String
    public var purchaseDate: Int32
    public var tonAmount: Int64
    public var usdAmount: Int64

    public init(name: String, purchaseDate: Int32, tonAmount: Int64, usdAmount: Int64) {
        self.name = name
        self.purchaseDate = purchaseDate
        self.tonAmount = tonAmount
        self.usdAmount = usdAmount
    }

    public var collectibleInfo: TelegramCollectibleItemInfo {
        return TelegramCollectibleItemInfo(subject: .username(self.name), purchaseDate: self.purchaseDate, currency: "USD", currencyAmount: self.usdAmount, cryptoCurrency: "TON", cryptoCurrencyAmount: self.tonAmount, url: "https://fragment.com/username/\(self.name)")
    }
    public var collectiblePhoneInfo: TelegramCollectibleItemInfo {
        return TelegramCollectibleItemInfo(subject: .phoneNumber(self.name), purchaseDate: self.purchaseDate, currency: "USD", currencyAmount: self.usdAmount, cryptoCurrency: "TON", cryptoCurrencyAmount: self.tonAmount, url: "https://fragment.com/number/\(self.name)")
    }
}

public struct VisualGramGift: Codable, Equatable {
    public struct CardPlacement: Codable, Equatable {
        public var x: Double
        public var y: Double
        public var scale: Double
        public var angle: Double
        public init(x: Double, y: Double, scale: Double = 1, angle: Double = 0) {
            self.x = x.isFinite ? min(100, max(0, x)) : 50
            self.y = y.isFinite ? min(100, max(0, y)) : 50
            self.scale = scale.isFinite ? min(1.1, max(32.0 / 83.4, scale)) : 1
            self.angle = angle.isFinite ? angle.truncatingRemainder(dividingBy: 360) : 0
        }
        public var normalized: CardPlacement { CardPlacement(x: self.x, y: self.y, scale: self.scale, angle: self.angle) }
    }
    public struct StarsTransaction: Codable, Equatable {
        public static let upgradeTitle = "Улучшение подарка"
        public enum Kind: String, Codable { case topUp, purchase, sale, transfer, adjustment }
        public struct HistoryEdit: Codable, Equatable {
            public let amount: Int64
            public let date: Int32
            public let comment: String?

            public init(amount: Int64, date: Int32, comment: String?) {
                self.amount = amount
                self.date = date
                self.comment = comment
            }
        }
        public var id: String
        public var date: Int32
        public var amount: Int64
        public var kind: Kind
        public var title: String?
        public var peerId: Int64?
        public var gift: StarGift?
        public var comment: String?
        public var walletAddress: String?
        var historyEdit: HistoryEdit?
        var hiddenFromBalanceHistory: Bool?

        public init(id: String, date: Int32, amount: Int64, kind: Kind, title: String?, peerId: Int64?, gift: StarGift?, comment: String? = nil, walletAddress: String? = nil) {
            self.id = id
            self.date = date
            self.amount = amount
            self.kind = kind
            self.title = title
            self.peerId = peerId
            self.gift = gift
            self.comment = comment
            self.walletAddress = walletAddress
        }
    }
    public enum OperationKind: String, Codable {
        case received, sent, purchase, transfer, craft, upgrade
        public func encode(to encoder: Encoder) throws {
            var container = encoder.singleValueContainer()
            // Older IPAs can still decode the profile; the precise new event kind has its own optional field.
            try container.encode(self == .upgrade ? "received" : self.rawValue)
        }
    }
    public var lifecycleEventId: String?
    public var operationEventId: String?
    public var operationEventKind: String?
    public var operationImportCount: Int?
    public var operationSenderId: Int64?
    public var operationRecipientId: Int64?
    public var operationInputs: [StarGift]?
    public var operationResult: StarGift?
    public var operationSucceeded: Bool?
    public var operationUndo: Data?
    public var operationSourceId: String?
    public var consumedAt: Int32?
    public var operationKind: OperationKind?
    public var nameHidden: Bool?
    public var textEntities: [MessageTextEntity]?
    public enum Direction: String, Codable { case received, sent }
    public var gift: StarGift
    public var counterpartyId: Int64?
    public var direction: Direction
    public var date: Int32
    public var text: String
    // Optional fields preserve saved v2 gifts from the first IPA.
    public var savedToProfile: Bool?
    public var pinnedToTop: Bool?
    public var collectionIds: [Int32]?
    public var localIdentifier: String?
    // A local recipient may already have the transferred asset under its original ID.
    var cloudMirrorId: String?
    public var collectionSourceKey: String?
    // Display only. Never use a demo address for transfers or other blockchain operations.
    public var tonOwnerAddress: String?

    public static func validTonOwnerAddress(_ address: String) -> Bool {
        // TON DNS names are display labels only. Never resolve them for payment.
        guard address.utf8.count <= 126 else { return false }
        if address.contains(".") {
            let parts = address.split(separator: ".", omittingEmptySubsequences: false)
            guard parts.count >= 2, parts.last?.lowercased() == "ton",
                  parts[parts.count - 2].utf8.count >= 4 else { return false }
            return parts.dropLast().allSatisfy { part in
                !part.isEmpty && part.first != "-" && part.last != "-" &&
                    part.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }
            }
        }
        if address.range(of: #"\A(0|-1):[0-9a-fA-F]{64}\z"#, options: .regularExpression) != nil { return true }
        let normalized = address.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        guard normalized.utf8.count == 48, let data = Data(base64Encoded: normalized), data.count == 36,
              (data[0] & 0x7f == 0x11 || data[0] & 0x7f == 0x51), data[1] == 0 || data[1] == 255 else { return false }
        var checksum: UInt16 = 0
        for byte in data.prefix(34) {
            checksum ^= UInt16(byte) << 8
            for _ in 0..<8 {
                checksum = (checksum & 0x8000) == 0 ? checksum << 1 : (checksum << 1) ^ 0x1021
            }
        }
        return checksum == (UInt16(data[34]) << 8 | UInt16(data[35]))
    }
    public var hidesOriginalInfo: Bool?
    public var isHistoryOnly: Bool?
    public var isTransferred: Bool?
    public var resaleStars: Int64?
    public var resaleGrams: Int64?
    public var purchaseStars: Int64?
    public var purchaseBuyerId: Int64?
    public var purchaseGrams: Int64?
    public var isCrafted: Bool?
    public var canCraftAt: Int32?

    public init(gift: StarGift, counterpartyId: Int64?, direction: Direction = .received, date: Int32, text: String) {
        self.gift = gift
        self.counterpartyId = counterpartyId
        self.direction = direction
        self.date = date
        self.text = text
        self.localIdentifier = UUID().uuidString
    }

    public var identifier: String {
        if let localIdentifier { return localIdentifier }
        return "\(self.direction.rawValue):\(self.counterpartyId ?? 0):\(self.assetIdentifier)"
    }

    public var isBurnedCollectible: Bool {
        if case let .unique(gift) = self.gift { return gift.flags.contains(.isBurned) }
        return false
    }
    public var craftChance: Int32? { if case let .unique(gift) = self.gift { return gift.craftChancePermille }; return nil }

    public var assetIdentifier: String {
        switch self.gift {
        case let .generic(gift): return "generic:\(gift.id)"
        case let .unique(gift): return "unique:\(gift.slug)"
        }
    }

    var localReferenceId: Int32 {
        var hash: UInt32 = 2166136261
        for byte in self.identifier.utf8 { hash = (hash ^ UInt32(byte)) &* 16777619 }
        return -Int32(hash & 0x3fffffff) - 1
    }

    public func reference(accountId: EnginePeer.Id) -> StarGiftReference {
        return .message(messageId: EngineMessage.Id(peerId: accountId, namespace: Int32.max - 42, id: self.localReferenceId))
    }

    public func displayGift(accountId: EnginePeer.Id) -> StarGift {
        guard case let .unique(gift) = self.gift else { return self.gift }
        let recipientId = self.direction == .sent ? (self.counterpartyId.map { EnginePeer.Id($0) } ?? accountId) : accountId
        var attributes = gift.attributes.filter { $0.attributeType != .originalInfo }
        // Captions stay in the message. Imported original-info rows must never
        // invent a receipt or expose the server gift's previous participants.
        if !self.text.isEmpty {
            attributes.append(.originalInfo(senderPeerId: self.counterpartyId.map { EnginePeer.Id($0) }, recipientPeerId: recipientId, date: self.date, text: self.text, entities: self.textEntities))
        }
        // Local ownership/prices must not select Telegram 13.5 on-chain RPCs.
        // Keep collectible/theme/burn state, but detach copied server sale state.
        var displayFlags = gift.flags
        displayFlags.remove(.isOnchainSale)
        displayFlags.remove(.isFixedSale)
        displayFlags.remove(.isMySale)
        var prices: [CurrencyAmount] = []
        if let price = self.resaleStars, price > 0 { prices.append(CurrencyAmount(amount: StarsAmount(value: price, nanos: 0), currency: .stars)) }
        if let price = self.resaleGrams, price > 0 { prices.append(CurrencyAmount(amount: StarsAmount(value: price, nanos: 0), currency: .ton)) }
        return .unique(StarGift.UniqueGift(id: gift.id, giftId: gift.giftId, title: gift.title, number: gift.number, slug: gift.slug, owner: .peerId(recipientId), attributes: attributes, availability: gift.availability, giftAddress: nil, resellAmounts: prices.isEmpty ? nil : prices, resellForTonOnly: self.resaleGrams != nil && self.resaleStars == nil, releasedBy: gift.releasedBy, valueAmount: gift.valueAmount, valueCurrency: gift.valueCurrency, valueUsdAmount: gift.valueUsdAmount, flags: displayFlags, themePeerId: gift.themePeerId, peerColor: gift.peerColor, hostPeerId: nil, minOfferStars: nil, minOfferNanotons: nil, feeBps: nil, craftChancePermille: gift.craftChancePermille))
    }

    public func profileGift(accountId: EnginePeer.Id, sender: EnginePeer?) -> ProfileGiftsContext.State.StarGift {
        let canUpgrade: Bool
        if case let .generic(gift) = self.gift {
            canUpgrade = self.direction == .received && self.isHistoryOnly != true && gift.upgradeStars != nil
        } else {
            canUpgrade = false
        }
        let transferStars: Int64?
        if case .unique = self.gift, self.direction == .received, self.isHistoryOnly != true { transferStars = VisualGramLocalAppearance.localGiftTransferStars } else { transferStars = nil }
        return ProfileGiftsContext.State.StarGift(gift: self.displayGift(accountId: accountId), reference: self.reference(accountId: accountId), fromPeer: sender, date: self.date, text: self.text.isEmpty ? nil : self.text, entities: self.textEntities, nameHidden: self.nameHidden ?? false, savedToProfile: self.savedToProfile ?? true, pinnedToTop: self.pinnedToTop ?? false, convertStars: nil, canUpgrade: canUpgrade, canExportDate: nil, upgradeStars: nil, transferStars: transferStars, canTransferDate: nil, canResaleDate: nil, collectionIds: self.collectionIds, prepaidUpgradeHash: nil, upgradeSeparate: false, dropOriginalDetailsStars: nil, number: nil, isRefunded: false, canCraftAt: ((self.direction == .received && self.isHistoryOnly != true && self.isCrafted != true && (self.craftChance ?? 0) > 0 && !self.isBurnedCollectible) ? (self.canCraftAt ?? 0) : nil))
    }
}

public struct VisualGramPremiumGift: Codable, Equatable {
    public let id: String
    public let recipientId: Int64
    public let date: Int32
    public let months: Int32
    public let stars: Int64
    public let text: String
    public let entities: [MessageTextEntity]
}

public struct VisualGramAppearance: Codable, Equatable {
    public var profileV2Enabled: Bool?
    public var ghostMode: Bool?
    var cloudGiftOutbox: [VisualGramGift]?
    var cloudDeliveryIds: [String]?
    public var enabled = false
    public var premium = false
    var premiumBusinessData: Data?
    var premiumFolderTags: Bool?
    var premiumFolderOrder: [Int32]?
    var premiumFolderColors: [String: Int32]?
    var premiumReactionChoices: [String: [String]]?
    var premiumTagTitles: [String: String]?
    var premiumTagThreads: [String: Int64]?
    var premiumChecklists: [String: Data]?
    public var verified = false
    public var verification: PeerVerification?
    public var verificationSource: String?
    public var usernames: [VisualGramUsername] = []
    public var overridesEmojiStatus = false
    public var emojiStatus: PeerEmojiStatus?
    public var gifts: [VisualGramGift] = []
    public var giftOperationHistory: [VisualGramGift]?
    public var premiumGifts: [VisualGramPremiumGift]?
    public var giftOrder: [String]?
    // nil follows Telegram. An explicit list is the complete DuckGram pin order.
    public var giftPinOrder: [String]?
    // Private projection only. Values identify the specific action that hid each original.
    public var hiddenTelegramGifts: [String: String]?
    public var stars: Int64?
    public var grams: Int64?
    public var hideProfileGramCard: Bool?
    public var gramDisplayAddress: String?
    public var demoMessageStars: Int64?
    public var gramStarsPerUnit: Int64?
    public var gramHistory: [VisualGramGift.StarsTransaction]?
    var gramHistoryOrder: [String]?
    public var gramCardGiftIds: [String]?
    public var gramCardBackgroundId: String?
    public var gramCardPlacements: [String: VisualGramGift.CardPlacement]?
    public var overridesProfileStyle: Bool?
    public var profileColor: Int32?
    public var profileBackgroundEmojiId: Int64?
    public var nameColor: VisualGramNameColor?
    public var nameBackgroundEmojiId: Int64?
    public var overridesBusinessHours: Bool?
    public var businessHours: TelegramBusinessHours?
    public var overridesBusinessLocation: Bool?
    public var businessLocation: TelegramBusinessLocation?
    public var giftPurchaseCounts: [String: Int32]?
    public var starsHistory: [VisualGramGift.StarsTransaction]?
    var starsHistoryOrder: [String]?
    public var collections: [VisualGramGiftCollection]?
    public var scheduledGifts: [VisualGramScheduledGift]?
    public var peerOverrides: [String: VisualGramAppearance]?
    public var majorTemplate: PeerVerification?
    public var phoneNumber: VisualGramUsername?
    public var starRating: TelegramStarRating?
    public var pendingStarRating: TelegramStarPendingRating?
    public var hiddenChatGifts: [String: Set<String>]?
    var paidChatMessages: [String: [VisualGramPaidChatMessage]]?
    var paidPostReactions: [String: Int32]?
    var paidReactionPrivacy: [String: Int64]?
    var visualChannels: [String: VisualGramChannelRecord]?
    var profileChannelId: Int64?

    public init() {
    }
}

/// Local presentation data. This store never writes peers to Postbox or sends RPCs.
public final class VisualGramLocalAppearance {
    public static let shared = VisualGramLocalAppearance()
    private let lock = NSLock()
    private let defaults: UserDefaults
    private let revision = ValuePromise<Int32>(0, ignoreRepeated: false)
    private var revisionValue: Int32 = 0
    private var values: [String: VisualGramAppearance]
    private var activationObserver: NSObjectProtocol?
    private var vaultKey: Data?

    private func writeProtectedValues(_ values: [String: VisualGramAppearance]) -> Bool {
        guard let key = self.vaultKey else { return false }
        // The writer still owns lock. Publish only the last committed values, never
        // the candidate. Arrays and dictionaries share storage until mutated.
        self.readLock.lock()
        self.savingSnapshot = (self.values, self.cloudProfiles, self.cloudProfilePolicies, self.cloudProfilePurges, self.revisionValue)
        self.readLock.unlock()
        defer {
            self.readLock.lock()
            self.savingSnapshot = nil
            self.readLock.unlock()
        }
        let id = VisualGramAppearanceCipher.identity(defaults: self.defaults)
        do {
            let encoded = try JSONEncoder().encode(values)
            let encrypted = try VisualGramAppearanceCipher.seal(encoded, key: key, id: id)
            let migrating = self.defaults.object(forKey: "visualgram.appearance.v3") != nil ||
                self.defaults.object(forKey: "visualgram.appearance.v2") != nil
            if migrating {
                guard try VisualGramAppearanceCipher.open(encrypted, key: key, id: id) == encoded else { return false }
            }
            let accounts = values.compactMap { entry -> String? in
                entry.value.enabled && (entry.value.stars != nil || entry.value.grams != nil) ? entry.key : nil
            }
            let slugs = values.values.flatMap { value in value.gifts.compactMap { gift -> String? in
                if case let .unique(unique) = gift.gift { return VisualGramAppearanceCipher.fingerprint(unique.slug) }
                return nil
            } }
            self.defaults.set(accounts, forKey: "visualgram.appearance.purchaseAccounts.v1")
            self.defaults.set(slugs, forKey: "visualgram.appearance.purchaseSlugs.v1")
            self.defaults.set(encrypted, forKey: VisualGramAppearanceCipher.storageName)
            let hiddenAccounts = values.compactMap { $0.value.ghostMode == true ? $0.key : nil }
            self.defaults.set(hiddenAccounts, forKey: "duckgram.privacy.hiddenAccounts.v1")
            if migrating && self.defaults.synchronize() {
                self.defaults.removeObject(forKey: "visualgram.appearance.v3")
                self.defaults.removeObject(forKey: "visualgram.appearance.v2")
            }
            return true
        } catch {
            return false
        }
    }

    private func restoreProtectedValues() {
        guard let key = VisualGramActivation.shared.appearanceStorageKey() else {
            self.lock.lock()
            if self.defaults.data(forKey: VisualGramAppearanceCipher.storageName) != nil {
                self.vaultKey = nil
                self.values = [:]
            }
            self.lock.unlock()
            return
        }
        self.lock.lock()
        defer { self.lock.unlock() }
        let id = VisualGramAppearanceCipher.identity(defaults: self.defaults)
        let stored = self.defaults.data(forKey: VisualGramAppearanceCipher.storageName)
        if let stored {
            guard let plaintext = try? VisualGramAppearanceCipher.open(stored, key: key, id: id),
                  let decoded = Self.decodeStoredAppearances(plaintext) else {
                self.vaultKey = nil
                self.values = [:]
                return
            }
            self.values = decoded
        }
        self.vaultKey = key
        let pending = self.defaults.array(forKey: "visualgram.appearance.pendingChatHides.v1") as? [[String: Any]] ?? []
        var candidate = self.values
        for request in pending {
            guard let account = (request["account"] as? NSNumber)?.int64Value,
                  let peer = (request["peer"] as? NSNumber)?.int64Value,
                  let everyone = request["everyone"] as? Bool else { continue }
            Self.applyChatGiftHide(values: &candidate, account: account, peer: peer,
                                  messageId: (request["message"] as? NSNumber)?.int32Value, forEveryone: everyone)
        }
        if stored == nil || !pending.isEmpty {
            if self.writeProtectedValues(candidate) {
                self.values = candidate
                self.defaults.removeObject(forKey: "visualgram.appearance.pendingChatHides.v1")
            }
        }
    }

    func snapshotValues() -> [String: VisualGramAppearance] {
        guard VisualGramActivation.shared.authorizesAppearance() else { return [:] }
        let inactive = VisualGramInactiveProfiles.snapshot()
        func visible(_ values: [String: VisualGramAppearance]) -> [String: VisualGramAppearance] {
            return inactive.isEmpty ? values : values.filter { !inactive.contains($0.key) }
        }
        if Thread.isMainThread {
            self.readLock.lock()
            let snapshot = self.savingSnapshot
            self.readLock.unlock()
            if let snapshot { return visible(snapshot.local) }
        }
        self.lock.lock()
        defer { self.lock.unlock() }
        return visible(self.values)
    }

    private func cloudDeliveryObject(_ gift: VisualGramGift, account: Int64) -> [String: Any]? {
        var sanitized = gift
        sanitized.text = ""; sanitized.textEntities = nil
        sanitized.gift = sanitized.displayGift(accountId: EnginePeer.Id(account))
        sanitized.text = gift.text; sanitized.textEntities = gift.textEntities
        guard let data = try? JSONEncoder().encode(sanitized) else { return nil }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }

    private var cloudProfiles: [String: VisualGramAppearance] = [:]
    private var cloudProfileTimes: [String: TimeInterval] = [:]
    private var cloudProfilePolicies: [String: Bool] = [:]
    private var cloudProfilePurges = Set<String>()
    private var cloudProfileVersions: [String: Int64] = [:]

    private init() {
        self.defaults = UserDefaults.standard
        if self.defaults.data(forKey: VisualGramAppearanceCipher.storageName) != nil {
            self.values = [:]
        } else if let data = self.defaults.data(forKey: "visualgram.appearance.v3"), let decoded = Self.decodeStoredAppearances(data) {
            self.values = decoded
        } else if let data = self.defaults.data(forKey: "visualgram.appearance.v2"), let decoded = Self.decodeStoredAppearances(data) {
            self.values = Self.migrateLegacyAppearances(decoded)
        } else {
            self.values = [:]
        }
        self.activationObserver = NotificationCenter.default.addObserver(forName: VisualGramActivation.changed, object: nil, queue: nil) { [weak self] event in
            guard let self = self else { return }
            // A lease refresh does not change the collection. Avoid decrypting
            // the entire vault and invalidating every open chat on renewal.
            if event.userInfo?["unchangedLease"] as? Bool == true,
               let key = VisualGramActivation.shared.appearanceStorageKey() {
                self.lock.lock()
                let loaded = self.vaultKey == key
                self.lock.unlock()
                if loaded && self.defaults.object(forKey: "visualgram.appearance.pendingChatHides.v1") == nil { return }
            }
            self.restoreProtectedValues()
            self.lock.lock()
            self.revisionValue &+= 1
            let revision = self.revisionValue
            self.lock.unlock()
            Queue.mainQueue().async { self.revision.set(revision) }
        }
        self.restoreProtectedValues()
        VisualGramCloudSync.shared.configure(export: { [weak self] account in
            guard let self, VisualGramActivation.shared.authorizesAppearance(),
                  let localAccount = VisualGramCloudIdentity.localPeerId(accountId: account) else { return nil }
            self.lock.lock()
            guard self.vaultKey != nil else { self.lock.unlock(); return nil }
            let snapshot = self.values[String(localAccount)]
            self.lock.unlock()
            let own = snapshot ?? VisualGramAppearance()
            for gift in own.cloudGiftOutbox ?? [] {
                // Older builds queued seller history as a transfer. Only the buyer can send it.
                if gift.identifier.hasPrefix("sent:"), let event = gift.lifecycleEventId,
                   let record = own.giftOperationHistory?.first(where: { $0.operationEventId == event }),
                   record.operationEventKind == "purchase", record.operationSenderId != localAccount { continue }
                guard let localRecipient = gift.counterpartyId,
                      let recipient = VisualGramCloudIdentity.accountId(localPeerId: localRecipient),
                      var object = self.cloudDeliveryObject(gift, account: localAccount) else { continue }
                let allowed: Set<String> = ["gift", "direction", "date", "text", "textEntities", "nameHidden", "savedToProfile", "localIdentifier", "hidesOriginalInfo"]
                object = object.filter { allowed.contains($0.key) }
                VisualGramCloudSync.shared.queueGift(accountId: account, recipient: recipient, id: gift.identifier, gift: object)
            }
            return try? JSONEncoder().encode(snapshot.map { ["own": $0] } ?? [:])
        }, install: { [weak self] account, remote, expected, ticket in
            guard let self, let localAccount = VisualGramCloudIdentity.localPeerId(accountId: account),
                  let decoded = try? JSONDecoder().decode([String: VisualGramAppearance].self, from: remote),
                  Set(decoded.keys).isSubset(of: ["own"]) else { return false }
            self.lock.lock()
            let revisionAtRead = self.revisionValue
            let snapshot = self.values[String(localAccount)]
            self.lock.unlock()
            guard let current = try? JSONEncoder().encode(snapshot.map { ["own": $0] } ?? [:]),
                  let currentJSON = try? JSONSerialization.jsonObject(with: current),
                  let expectedJSON = try? JSONSerialization.jsonObject(with: expected),
                  VisualGramCloudMerge.equal(currentJSON, expectedJSON) else { return false }
            let updated = decoded["own"] ?? VisualGramAppearance()
            let unchanged = snapshot == updated
            self.lock.lock()
            guard !ticket.isCancelled, self.revisionValue == revisionAtRead, VisualGramActivation.shared.authorizesAppearance(),
                  VisualGramCloudSync.shared.enabled, self.vaultKey != nil else { self.lock.unlock(); return false }
            if unchanged { self.lock.unlock(); return true }
            var candidate = self.values
            candidate[String(localAccount)] = updated
            guard self.writeProtectedValues(candidate) else { self.lock.unlock(); return false }
            self.values = candidate; self.revisionValue &+= 1
            let revision = self.revisionValue; self.lock.unlock()
            Queue.mainQueue().async { self.revision.set(revision) }
            return true
        }, publish: { [weak self] account in
            guard let self, VisualGramActivation.shared.authorizesAppearance(),
                  let localAccount = VisualGramCloudIdentity.localPeerId(accountId: account) else { return nil }
            self.lock.lock()
            var own = self.values[String(localAccount)] ?? VisualGramAppearance()
            self.lock.unlock()
            own.gifts = own.gifts.filter { $0.direction == .received && $0.isHistoryOnly != true && $0.savedToProfile != false && !$0.isBurnedCollectible }.map { gift in
                var gift = gift; gift.text = ""; gift.textEntities = nil
                gift.gift = gift.displayGift(accountId: EnginePeer.Id(localAccount))
                gift.counterpartyId = nil
                return gift
            }
            // Extend the public ordering with ranked collectible slugs. Old clients
            // ignore unknown order keys. Never publish Telegram message references.
            if let pins = own.giftPinOrder, !own.gifts.isEmpty {
                let visible = Set(own.gifts.compactMap { gift -> String? in
                    if gift.pinnedToTop == true, case let .unique(nft) = gift.gift { return "local:" + nft.slug }
                    return nil
                })
                own.giftOrder = Self.publicGiftOrder(order: own.giftOrder, pins: pins.filter {
                    $0.hasPrefix("nft:") || visible.contains($0)
                })
            }
            guard let data = try? JSONEncoder().encode(own), var object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return nil }
            let allowed: Set<String> = ["enabled", "premium", "verified", "verification", "verificationSource", "usernames", "overridesEmojiStatus", "emojiStatus", "gifts", "giftOrder", "collections", "overridesProfileStyle", "profileColor", "profileBackgroundEmojiId", "nameColor", "nameBackgroundEmojiId", "overridesBusinessHours", "businessHours", "overridesBusinessLocation", "businessLocation", "starRating", "pendingStarRating", "profileChannelId", "demoMessageStars"]
            object = object.filter { allowed.contains($0.key) }
            let giftAllowed: Set<String> = ["gift", "direction", "date", "text", "savedToProfile", "pinnedToTop", "collectionIds", "localIdentifier", "isCrafted", "canCraftAt", "tonOwnerAddress"]
            if let gifts = object["gifts"] as? [[String: Any]] { object["gifts"] = gifts.map { $0.filter { giftAllowed.contains($0.key) } } }
            return object
        }, receive: { [weak self] account, deliveries in
            guard let self, let localAccount = VisualGramCloudIdentity.localPeerId(accountId: account) else { return nil }
            var decoded: [(id: String, clientId: String?, sender: Int64, gift: VisualGramGift)] = []
            for delivery in deliveries {
                guard let id = delivery["id"] as? String, id.count == 64, id.allSatisfy({ "0123456789abcdef".contains($0) }),
                      (delivery["recipient"] as? NSNumber)?.int64Value == account,
                      let sender = (delivery["sender"] as? NSNumber)?.int64Value,
                      let localSender = VisualGramCloudIdentity.localPeerId(accountId: sender),
                      let object = delivery["gift"] as? [String: Any],
                      let data = try? JSONSerialization.data(withJSONObject: object),
                      let gift = try? JSONDecoder().decode(VisualGramGift.self, from: data) else { continue }
                var clientId = delivery["client_id"] as? String
                if let wire = clientId, wire.hasPrefix("sent_") { clientId = "sent:" + String(wire.dropFirst(5)) }
                decoded.append((id, clientId, localSender, gift))
            }
            // A newer or malformed entry must not block unrelated deliveries or be acknowledged.
            guard !decoded.isEmpty else { return [] }
            var receivedNewGift = false
            let saved = self.updateValues(recordOperations: false) { values in
                var own = values[String(localAccount)] ?? VisualGramAppearance()
                var seen = Set(own.cloudDeliveryIds ?? [])
                for entry in decoded {
                    let id = entry.id, sender = entry.sender, clientId = entry.clientId
                    guard !seen.contains(id) else { continue }
                    var gift = entry.gift
                    gift.direction = .received; gift.counterpartyId = sender; gift.localIdentifier = id
                    gift.isHistoryOnly = false; gift.savedToProfile = true
                    gift.cloudMirrorId = clientId
                    let mirrored = own.gifts.contains { existing in
                        guard existing.direction == .received, existing.counterpartyId == sender else { return false }
                        if existing.identifier == id { return true }
                        guard let clientId, existing.assetIdentifier == gift.assetIdentifier else { return false }
                        return existing.identifier == clientId || existing.cloudMirrorId == clientId
                    }
                    if !mirrored {
                        gift.tonOwnerAddress = nil
                        own.gifts.append(gift)
                        receivedNewGift = true
                    }
                    own.enabled = true; seen.insert(id)
                }
                own.cloudDeliveryIds = Array(seen).sorted()
                values[String(localAccount)] = own
            }
            if saved && receivedNewGift {
                DispatchQueue.main.async {
                    NotificationCenter.default.post(name: Notification.Name("DuckGramGiftReceived.v1"), object: NSNumber(value: localAccount))
                }
            }
            return saved ? decoded.map { $0.id } : nil
        }, installPublic: { [weak self] account, profiles in
            guard let self else { return }
            self.lock.lock()
            var candidate = self.values
            for (id, object) in profiles where Int64(id) != account {
                guard let rawId = Int64(id), let localId = VisualGramCloudIdentity.localPeerId(accountId: rawId) else { continue }
                let localKey = String(localId)
                var object = object
                if let envelope = object as? [String: Any], let version = envelope["_duckgram_version"] as? NSNumber {
                    guard version.int64Value >= (self.cloudProfileVersions[localKey] ?? -1),
                          let profile = envelope["_duckgram_profile"] else { continue }
                    self.cloudProfileVersions[localKey] = version.int64Value
                    object = profile
                } else if self.cloudProfileVersions[localKey] != nil {
                    // A legacy in-flight public reply cannot revert newer live metadata.
                    continue
                }
                if object is NSNull {
                    self.cloudProfiles.removeValue(forKey: localKey)
                    self.cloudProfilePolicies[localKey] = false
                    self.cloudProfileTimes[localKey] = ProcessInfo.processInfo.systemUptime
                    continue
                }
                self.cloudProfilePolicies[localKey] = true
                if !VisualGramCloudSync.shared.isLocalAccount(rawId) { self.cloudProfilePurges.insert(localKey) }
                // Public placeholders may omit default fields. Ownership is authoritative
                // even if a malformed optional appearance cannot be rendered.
                var profile = VisualGramAppearance()
                if let defaults = try? JSONEncoder().encode(profile),
                   var normalized = (try? JSONSerialization.jsonObject(with: defaults)) as? [String: Any],
                   let fields = object as? [String: Any] {
                    for (key, value) in fields { normalized[key] = value }
                    if let data = try? JSONSerialization.data(withJSONObject: normalized),
                       let decoded = try? JSONDecoder().decode(VisualGramAppearance.self, from: data) {
                        profile = decoded
                        Self.readPublicGiftOrder(&profile)
                    }
                }
                self.cloudProfiles[localKey] = profile; self.cloudProfileTimes[localKey] = ProcessInfo.processInfo.systemUptime
            }
            for key in self.cloudProfilePurges { candidate.removeValue(forKey: key) }
            // Remove obsolete edits to an owner-controlled target, not genuine sends to that owner.
            if !self.cloudProfilePurges.isEmpty {
                for key in Array(candidate.keys) {
                    candidate[key]?.scheduledGifts?.removeAll { self.cloudProfilePurges.contains(String($0.targetPeerId)) }
                }
            }
            // Delete the old overrides durably. Opting out later must not resurrect them.
            if candidate == self.values || self.writeProtectedValues(candidate) {
                self.values = candidate; self.cloudProfilePurges.removeAll()
            }
            self.revisionValue &+= 1; let revision = self.revisionValue; self.lock.unlock()
            Queue.mainQueue().async { self.revision.set(revision) }
        }, giftPending: { [weak self] account, recipient, id in
            guard let self, let owner = VisualGramCloudIdentity.localPeerId(accountId: account),
                  let target = VisualGramCloudIdentity.localPeerId(accountId: recipient) else { return false }
            // A presentation snapshot may predate a concurrent undo. Only accept
            // the latest committed outbox. Retry busy storage without blocking UI.
            guard self.lock.try() else { return nil }
            defer { self.lock.unlock() }
            guard self.vaultKey != nil else { return false }
            let ownerKey: String = String(owner)
            guard let outbox: [VisualGramGift] = self.values[ownerKey]?.cloudGiftOutbox else { return false }
            for gift in outbox {
                guard gift.direction == .sent else { continue }
                guard let recipientId = gift.counterpartyId, recipientId == target else { continue }
                if gift.identifier == id { return true }
            }
            return false
        }, sent: { [weak self] account, id in
            guard let localAccount = VisualGramCloudIdentity.localPeerId(accountId: account) else { return }
            self?.updateValues(recordOperations: false) { values in values[String(localAccount)]?.cloudGiftOutbox?.removeAll { $0.identifier == id } }
        })
    }

    static func migrateLegacyAppearances(_ legacy: [String: VisualGramAppearance]) -> [String: VisualGramAppearance] {
        var result: [String: VisualGramAppearance] = [:]
        for account in legacy.keys.sorted() {
            for (peer, value) in legacy[account]?.peerOverrides ?? [:] where result[peer] == nil {
                var profile = value
                profile.peerOverrides = nil
                profile.scheduledGifts = nil
                profile.majorTemplate = nil
                result[peer] = profile
            }
        }
        for account in legacy.keys.sorted() {
            var own = legacy[account]!
            own.peerOverrides = nil
            var profile = own
            profile.scheduledGifts = nil
            profile.majorTemplate = nil
            if profile != VisualGramAppearance() || result[account] == nil {
                result[account] = own
            } else {
                result[account]?.scheduledGifts = own.scheduledGifts
                result[account]?.majorTemplate = own.majorTemplate
            }
        }
        return result
    }

    static func decodeStoredAppearances(_ data: Data) -> [String: VisualGramAppearance]? {
        if let decoded = try? JSONDecoder().decode([String: VisualGramAppearance].self, from: data) { return decoded }
        // Telegram 13.1 added required description entities to saved verifications.
        // Preserve the rest of an older profile when that field is absent.
        func normalize(_ profile: [String: Any]) -> [String: Any] {
            var profile = profile
            for key in ["verification", "majorTemplate"] {
                if var verification = profile[key] as? [String: Any], verification["descriptionEntities"] == nil {
                    verification["descriptionEntities"] = [Any]()
                    profile[key] = verification
                }
            }
            if let overrides = profile["peerOverrides"] as? [String: [String: Any]] {
                profile["peerOverrides"] = overrides.mapValues(normalize)
            }
            return profile
        }
        guard let object = try? JSONSerialization.jsonObject(with: data),
              let profiles = object as? [String: [String: Any]],
              let normalized = try? JSONSerialization.data(withJSONObject: profiles.mapValues(normalize)) else { return nil }
        return try? JSONDecoder().decode([String: VisualGramAppearance].self, from: normalized)
    }

    // Only cache small UI projections while the same committed revision remains accessible.
    public var giftDisplayRevision: Int32? {
        guard VisualGramActivation.shared.authorizesAppearance() else { return nil }
        if self.lock.try() {
            defer { self.lock.unlock() }
            return self.revisionValue
        }
        self.readLock.lock()
        defer { self.readLock.unlock() }
        return self.savingSnapshot?.revision
    }

    public var changes: Signal<Int32, NoError> {
        return self.revision.get()
    }

    public func hasVisualPremium(accountId: EnginePeer.Id) -> Bool {
        let current = self.appearance(accountId: accountId)
        return current.enabled && current.premium
    }

    func refreshEmojiHistory() {
        // A new rendering of an existing message must not enqueue a backup.
        self.lock.lock()
        let value = self.revisionValue
        self.lock.unlock()
        Queue.mainQueue().async { self.revision.set(value) }
    }

    public var protectedStorageWarning: String? {
        guard VisualGramActivation.shared.authorizesAppearance() else { return nil }
        self.lock.lock()
        defer { self.lock.unlock() }
        guard self.vaultKey == nil,
              self.defaults.data(forKey: VisualGramAppearanceCipher.storageName) != nil else { return nil }
        return "Не удалось открыть сохранённое оформление. Данные сохранены. Повторите проверку доступа или обратитесь в поддержку."
    }

    // Safety routing only: an expired local purchase must never fall through to a real charge.
    public func blocksExpiredPurchase(accountId: EnginePeer.Id, slug: String? = nil) -> Bool {
        self.lock.lock(); defer { self.lock.unlock() }
        guard !(VisualGramActivation.shared.authorizesAppearance() && self.vaultKey != nil) else { return false }
        if self.defaults.data(forKey: VisualGramAppearanceCipher.storageName) != nil {
            let accounts = self.defaults.stringArray(forKey: "visualgram.appearance.purchaseAccounts.v1") ?? []
            if accounts.contains(String(accountId.toInt64())) { return true }
            if let slug {
                let slugs = self.defaults.stringArray(forKey: "visualgram.appearance.purchaseSlugs.v1") ?? []
                if slugs.contains(VisualGramAppearanceCipher.fingerprint(slug)) { return true }
            }
        }
        if let value = self.values[String(accountId.toInt64())], value.enabled, value.stars != nil || value.grams != nil { return true }
        if let slug = slug {
            return self.values.values.contains { value in value.gifts.contains { local in
                if case let .unique(gift) = local.gift { return gift.slug == slug }
                return false
            } }
        }
        return false
    }

    public var pendingScheduledGifts: [VisualGramScheduledGift] {
        guard VisualGramActivation.shared.authorizesAppearance() else { return [] }
        self.lock.lock()
        defer { self.lock.unlock() }
        let inactive = VisualGramInactiveProfiles.snapshot()
        return self.values.flatMap { key, value -> [VisualGramScheduledGift] in
            inactive.contains(key) ? [] : (value.scheduledGifts ?? [])
        }
    }

    public func deliverAllScheduledGifts(now: Int32) -> [VisualGramScheduledGift] {
        guard VisualGramActivation.shared.authorizesAppearance() else { return [] }
        self.lock.lock()
        let inactive = VisualGramInactiveProfiles.snapshot()
        let accounts = self.values.compactMap { key, value -> EnginePeer.Id? in
            guard !inactive.contains(key), !(value.scheduledGifts ?? []).isEmpty, let id = Int64(key) else { return nil }
            return EnginePeer.Id(id)
        }
        self.lock.unlock()
        return accounts.flatMap { self.deliverScheduledGifts(accountId: $0, now: now) }
    }

    public func appearance(accountId: EnginePeer.Id, targetPeerId: EnginePeer.Id? = nil) -> VisualGramAppearance {
        guard VisualGramActivation.shared.authorizesAppearance() else { return VisualGramAppearance() }
        let target = (targetPeerId ?? accountId).toInt64()
        if Thread.isMainThread {
            self.readLock.lock()
            let snapshot = self.savingSnapshot
            self.readLock.unlock()
            if let snapshot {
                let key = String(target)
                if VisualGramInactiveProfiles.snapshot().contains(key) { return snapshot.published[key] ?? VisualGramAppearance() }
                if target != accountId.toInt64(), snapshot.managed[key] == true,
                   let raw = VisualGramCloudIdentity.accountId(localPeerId: target),
                   !VisualGramCloudSync.shared.isLocalAccount(raw) {
                    return snapshot.published[key] ?? VisualGramAppearance()
                }
                return snapshot.purged.contains(key) ? VisualGramAppearance() : (snapshot.local[key] ?? VisualGramAppearance())
            }
        }
        self.lock.lock()
        defer { self.lock.unlock() }
        if target != accountId.toInt64(), VisualGramCloudSync.shared.enabled,
           let cloudAccount = VisualGramCloudIdentity.accountId(localPeerId: accountId.toInt64()),
           let cloudTarget = VisualGramCloudIdentity.accountId(localPeerId: target) {
            let key = String(target)
            if ProcessInfo.processInfo.systemUptime - (self.cloudProfileTimes[key] ?? -1000) > 30 {
                self.cloudProfileTimes[key] = ProcessInfo.processInfo.systemUptime
                VisualGramCloudSync.shared.observeProfile(accountId: cloudAccount, peerId: cloudTarget)
            }
        }
        // The owner's published profile has priority even when this viewer opts out.
        if VisualGramInactiveProfiles.snapshot().contains(String(target)) { return self.cloudProfiles[String(target)] ?? VisualGramAppearance() }
        if target != accountId.toInt64(), self.cloudProfilePolicies[String(target)] == true,
           let raw = VisualGramCloudIdentity.accountId(localPeerId: target),
           !VisualGramCloudSync.shared.isLocalAccount(raw) {
            return self.cloudProfiles[String(target)] ?? VisualGramAppearance()
        }
        return self.cloudProfilePurges.contains(String(target)) ? VisualGramAppearance() : (self.values[String(target)] ?? VisualGramAppearance())
    }

    private let readLock = NSLock()
    private var savingSnapshot: (local: [String: VisualGramAppearance], published: [String: VisualGramAppearance], managed: [String: Bool], purged: Set<String>, revision: Int32)?

    public func canEditProfile(accountId: EnginePeer.Id, targetPeerId: EnginePeer.Id) -> Bool {
        if VisualGramInactiveProfiles.snapshot().contains(String(targetPeerId.toInt64())) { return false }
        if accountId == targetPeerId { return true }
        guard let raw = VisualGramCloudIdentity.accountId(localPeerId: targetPeerId.toInt64()) else { return true }
        if VisualGramCloudSync.shared.isLocalAccount(raw) { return true }
        self.lock.lock(); defer { self.lock.unlock() }
        // An unavailable server is not evidence that another user opted out.
        return self.cloudProfilePolicies[String(targetPeerId.toInt64())] == false
    }

    private func canWriteProfiles(previous: [String: VisualGramAppearance], candidate: inout [String: VisualGramAppearance]) -> Bool {
        let inactive = VisualGramInactiveProfiles.snapshot()
        let protected = inactive.union(self.cloudProfilePolicies.compactMap { $0.value ? $0.key : nil })
        for key in protected where candidate[key] != previous[key] {
            if candidate[key] == nil {
                if inactive.contains(key) { return false }
                continue
            }
            guard let local = Int64(key), let raw = VisualGramCloudIdentity.accountId(localPeerId: local),
                  inactive.contains(key) || !VisualGramCloudSync.shared.isLocalAccount(raw) else { continue }
            let original = previous[key] ?? VisualGramAppearance()
            guard var proposed = candidate[key] else { continue }
            let incoming = proposed.gifts.filter { $0.direction == .received && $0.isHistoryOnly != true && !original.gifts.contains($0) }
            // Sending a gift changes the sender's durable outbox. A local mirror of
            // that gift must never modify an independently synchronized owner.
            guard !incoming.isEmpty, incoming.allSatisfy({ gift in
                guard let sender = gift.counterpartyId, let senderRaw = VisualGramCloudIdentity.accountId(localPeerId: sender),
                      !inactive.contains(String(sender)), VisualGramCloudSync.shared.isLocalAccount(senderRaw) else { return false }
                let oldIds = Set((previous[String(sender)]?.gifts ?? []).map { $0.identifier })
                return (candidate[String(sender)]?.gifts ?? []).contains { sent in
                    sent.direction == .sent && sent.counterpartyId == local && !oldIds.contains(sent.identifier)
                        && sent.assetIdentifier == gift.assetIdentifier && sent.date == gift.date
                }
            }) else { return false }
            proposed.gifts = original.gifts
            proposed.enabled = original.enabled
            guard proposed == original else { return false }
            candidate[key] = previous[key]
        }
        return true
    }

    public func update(accountId: EnginePeer.Id, targetPeerId: EnginePeer.Id? = nil, _ transform: (inout VisualGramAppearance) -> Void) {
        self.updateValues { values in
            let key = String((targetPeerId ?? accountId).toInt64())
            var value = self.cloudProfilePurges.contains(key) ? VisualGramAppearance() : (values[key] ?? VisualGramAppearance())
            transform(&value)
            value.peerOverrides = nil
            values[key] = value
        }
    }

    @discardableResult
    func updateValues(recordOperations: Bool = true, allowWhileLocked: Bool = false, _ transform: (inout [String: VisualGramAppearance]) -> Void) -> Bool {
        self.lock.lock()
        guard allowWhileLocked || VisualGramActivation.shared.authorizesAppearance() else { self.lock.unlock(); return false }
        guard self.vaultKey != nil else { self.lock.unlock(); return false }
        let previous = self.values
        var candidate = previous
        var hasNewOutgoingGift = false
        for key in self.cloudProfilePurges { candidate.removeValue(forKey: key) }
        transform(&candidate)
        // Do not reactivate a stale override after the last visible gift was removed.
        for key in Array(candidate.keys) where candidate[key]?.giftPinOrder != nil {
            if candidate[key]?.gifts.contains(where: { $0.direction == .received && $0.isHistoryOnly != true && $0.savedToProfile != false }) != true {
                candidate[key]?.giftPinOrder = nil
            }
        }
        guard self.canWriteProfiles(previous: previous, candidate: &candidate) else { self.lock.unlock(); return false }
        if recordOperations {
            let beforeJournal = candidate
            Self.recordGiftOperations(previous: previous, values: &candidate)
            // The sender's journal may name a remote participant. Keep its event
            // locally, without recreating that participant's protected profile.
            for key in VisualGramInactiveProfiles.snapshot() { candidate[key] = beforeJournal[key] }
            for (key, managed) in self.cloudProfilePolicies where managed {
                if let local = Int64(key), let raw = VisualGramCloudIdentity.accountId(localPeerId: local),
                   !VisualGramCloudSync.shared.isLocalAccount(raw) { candidate[key] = beforeJournal[key] }
            }
        }
        if recordOperations && VisualGramCloudSync.shared.enabled {
            for key in Array(candidate.keys) {
                guard let account = Int64(key), account > 0 else { continue }
                let known = Set((previous[key]?.gifts ?? []).filter { $0.direction == .sent }.map { $0.identifier })
                for gift in candidate[key]?.gifts ?? [] where gift.direction == .sent && !gift.identifier.hasPrefix("sale:") && !known.contains(gift.identifier) && gift.counterpartyId != account {
                    if candidate[key]?.cloudGiftOutbox?.contains(where: { $0.identifier == gift.identifier }) != true {
                        if candidate[key]?.cloudGiftOutbox == nil { candidate[key]?.cloudGiftOutbox = [] }
                        candidate[key]?.cloudGiftOutbox?.append(gift)
                        hasNewOutgoingGift = true
                    }
                }
            }
        }
        guard self.writeProtectedValues(candidate) else { self.lock.unlock(); return false }
        self.values = candidate
        self.cloudProfilePurges.removeAll()
        self.revisionValue &+= 1
        let revision = self.revisionValue
        self.lock.unlock()
        // Avoid rebuilding a visible native screen from inside its own action.
        Queue.mainQueue().async { self.revision.set(revision) }
        NotificationCenter.default.post(name: Notification.Name("VisualGramAppearanceSaved.v1"), object: nil)
        if hasNewOutgoingGift { VisualGramCloudSync.shared.flushOutgoingGifts() }
        return true
    }

    public func reset(accountId: EnginePeer.Id, targetPeerId: EnginePeer.Id? = nil) {
        let target = (targetPeerId ?? accountId).toInt64()
        let targetKey = String(target)
        self.updateValues(recordOperations: false) { values in
            let inactive = VisualGramInactiveProfiles.snapshot()
            for key in Array(values.keys) where !inactive.contains(key) {
                values[key]?.scheduledGifts?.removeAll { $0.targetPeerId == target }
            }
            let remaining = values[targetKey]?.scheduledGifts ?? []
            let hiddenChatGifts = values[targetKey]?.hiddenChatGifts
            let visualChannels = values[targetKey]?.visualChannels
            if remaining.isEmpty && hiddenChatGifts == nil && visualChannels == nil {
                values.removeValue(forKey: targetKey)
            } else {
                var cleared = VisualGramAppearance()
                cleared.scheduledGifts = remaining.isEmpty ? nil : remaining
                cleared.hiddenChatGifts = hiddenChatGifts
                cleared.visualChannels = visualChannels
                values[targetKey] = cleared
            }
        }
    }

    public static func chatGiftHash(_ identifier: String) -> UInt32 {
        identifier.utf8.reduce(UInt32(2166136261)) { ($0 ^ UInt32($1)) &* 16777619 }
    }

    public static func chatGiftVisibilityKey(_ gift: VisualGramGift, sender: Int64) -> String {
        if case .unique = gift.gift {
            // Some transfers store separate identifiers for the two copies of one message.
            return "\(sender):\(gift.date):\(gift.assetIdentifier)"
        }
        return gift.localIdentifier ?? "\(sender):\(gift.date):\(gift.assetIdentifier)"
    }

    public func hiddenChatGiftKeys(accountId: EnginePeer.Id, peerId: EnginePeer.Id) -> Set<String> {
        self.appearance(accountId: accountId).hiddenChatGifts?[String(peerId.toInt64())] ?? []
    }

    public func hideChatGifts(accountId: EnginePeer.Id, peerId: EnginePeer.Id, messageId: Int32? = nil, forEveryone: Bool) {
        guard peerId.namespace == Namespaces.Peer.CloudUser else { return }
        let account = accountId.toInt64()
        let peer = peerId.toInt64()
        self.lock.lock()
        if self.vaultKey == nil {
            var pending = self.defaults.array(forKey: "visualgram.appearance.pendingChatHides.v1") as? [[String: Any]] ?? []
            var request: [String: Any] = ["account": account, "peer": peer, "everyone": forEveryone]
            if let messageId { request["message"] = messageId }
            pending.append(request)
            self.defaults.set(pending, forKey: "visualgram.appearance.pendingChatHides.v1")
            self.lock.unlock()
            return
        }
        self.lock.unlock()
        self.updateValues(recordOperations: false, allowWhileLocked: true) { values in
            Self.applyChatGiftHide(values: &values, account: account, peer: peer, messageId: messageId, forEveryone: forEveryone)
        }
    }

    private static func applyChatGiftHide(values: inout [String: VisualGramAppearance], account: Int64, peer: Int64, messageId: Int32?, forEveryone: Bool) {
            var keys = Set<String>()
            func include(_ identifier: String, key: String) {
                if messageId == nil || messageId == -Int32(Self.chatGiftHash(identifier) & 0x3fffffff) - 1 {
                    keys.insert(key)
                }
            }
            func collect(from owner: Int64, other: Int64, reversed: Bool) {
                guard let appearance = values[String(owner)] else { return }
                for gift in appearance.gifts where gift.counterpartyId == other {
                    let sender = gift.direction == .sent ? owner : other
                    var displayGift = gift
                    if reversed {
                        displayGift.direction = gift.direction == .sent ? .received : .sent
                        displayGift.counterpartyId = owner
                    }
                    include(displayGift.identifier, key: Self.chatGiftVisibilityKey(gift, sender: sender))
                }
                for gift in appearance.premiumGifts ?? [] where gift.recipientId == other {
                    include(gift.id, key: gift.id)
                }
                for transfer in appearance.gramHistory ?? [] where transfer.kind == .transfer && transfer.peerId == other {
                    include(transfer.id, key: transfer.id)
                }
                if !reversed {
                    for message in appearance.paidChatMessages?[String(other)] ?? [] where messageId == nil || messageId == message.messageId {
                        keys.insert(message.id)
                    }
                }
            }
            collect(from: account, other: peer, reversed: false)
            if peer != account { collect(from: peer, other: account, reversed: true) }
            guard !keys.isEmpty else { return }

            func hide(for viewer: Int64, other: Int64) {
                let key = String(viewer)
                var appearance = values[key] ?? VisualGramAppearance()
                var hidden = appearance.hiddenChatGifts ?? [:]
                hidden[String(other), default: []].formUnion(keys)
                appearance.hiddenChatGifts = hidden
                values[key] = appearance
            }
            hide(for: account, other: peer)
            if forEveryone && peer != account { hide(for: peer, other: account) }
    }

    public func displayPeer(_ peer: EnginePeer?, accountId: EnginePeer.Id) -> EnginePeer? {
        if case let .channel(original) = peer, case .broadcast = original.info {
            var channel = original
            if let level = self.visualChannel(accountId: accountId, sourcePeerId: original.id)?.level {
                channel = channel.withUpdatedApproximateBoostLevel(level)
            }
            let profile = self.appearance(accountId: accountId, targetPeerId: original.id)
            if profile.enabled {
                if profile.verified { channel = channel.withUpdatedFlags(channel.flags.union(.isVerified)) }
                if let verification = profile.verification {
                    channel = channel.withUpdatedVerificationIconFileId(verification.iconFileId)
                }
                let existing = Set(channel.usernames.map { $0.username.lowercased() })
                let added = profile.usernames.filter { !existing.contains($0.name.lowercased()) }.map {
                    TelegramPeerUsername(flags: [.isActive], username: $0.name)
                }
                if let first = added.first {
                    channel = channel.withUpdatedAddressNames(channel.usernames + added)
                    if channel.username == nil { channel = channel.withUpdatedAddressName(first.username) }
                }
            }
            return .channel(channel)
        }
        guard case let .user(original) = peer else { return peer }
        let appearance = self.appearance(accountId: accountId, targetPeerId: original.id)
        guard appearance.enabled else { return peer }
        var flags = original.flags
        if appearance.premium { flags.insert(.isPremium) }
        if appearance.verified { flags.insert(.isVerified) }
        var user = original.withUpdatedFlags(flags)
        if let number = appearance.phoneNumber { user = user.withUpdatedPhone(number.name) }
        if appearance.overridesEmojiStatus {
            var status = appearance.emojiStatus
            if let expiration = status?.expirationDate, expiration <= Int32(Date().timeIntervalSince1970) { status = nil }
            user = user.withUpdatedEmojiStatus(status)
        }
        let existing = Set(user.usernames.map { $0.username.lowercased() })
        let added = appearance.usernames.filter { !existing.contains($0.name.lowercased()) }.map { TelegramPeerUsername(flags: [.isActive], username: $0.name) }
        user = user.withUpdatedUsernames(user.usernames + added)
        if user.addressName == nil, let first = added.first { user = user.withUpdatedUsername(first.username) }
        if appearance.overridesProfileStyle == true {
            if let color = appearance.nameColor { user = user.withUpdatedNameColor(color.peerColor) }
            user = user.withUpdatedBackgroundEmojiId(appearance.nameBackgroundEmojiId)
            user = user.withUpdatedProfileColor(appearance.profileColor.map { PeerNameColor(rawValue: $0) })
            user = user.withUpdatedProfileBackgroundEmojiId(appearance.profileBackgroundEmojiId)
        }
        if let verification = appearance.verification {
            user = TelegramUser(id: user.id, accessHash: user.accessHash, firstName: user.firstName, lastName: user.lastName, username: user.username, phone: user.phone, photo: user.photo, botInfo: user.botInfo, restrictionInfo: user.restrictionInfo, flags: user.flags, emojiStatus: user.emojiStatus, usernames: user.usernames, storiesHidden: user.storiesHidden, nameColor: user.nameColor, backgroundEmojiId: user.backgroundEmojiId, profileColor: user.profileColor, profileBackgroundEmojiId: user.profileBackgroundEmojiId, subscriberCount: user.subscriberCount, verificationIconFileId: verification.iconFileId, linkedCommunityId: user.linkedCommunityId)
        }
        return .user(user)
    }

    public func localUsername(accountId: EnginePeer.Id, peerId: EnginePeer.Id, name: String) -> VisualGramUsername? {
        let appearance = self.appearance(accountId: accountId, targetPeerId: peerId)
        guard appearance.enabled else { return nil }
        return appearance.usernames.first { $0.name.lowercased() == name.lowercased() }
    }

    public func setLocalEmojiStatus(accountId: EnginePeer.Id, targetPeerId: EnginePeer.Id? = nil, status: PeerEmojiStatus?) -> Bool {
        guard self.appearance(accountId: accountId, targetPeerId: targetPeerId).enabled else { return false }
        self.update(accountId: accountId, targetPeerId: targetPeerId) { value in
            value.overridesEmojiStatus = true
            value.emojiStatus = status
        }
        return true
    }

    public func isLocalGift(accountId: EnginePeer.Id, gift: StarGift) -> Bool {
        let appearance = self.appearance(accountId: accountId)
        return appearance.gifts.contains { local in
            switch (local.gift, gift) {
            case let (.generic(lhs), .generic(rhs)): return lhs.id == rhs.id
            case let (.unique(lhs), .unique(rhs)): return lhs.slug == rhs.slug
            default: return false
            }
        }
    }

    public func setLocalGiftStatus(accountId: EnginePeer.Id, targetPeerId: EnginePeer.Id? = nil, gift: StarGift.UniqueGift, expirationDate: Int32?) -> Bool {
        var fileId: Int64?
        var patternId: Int64?
        var colors: (Int32, Int32, Int32, Int32)?
        for attribute in gift.attributes {
            switch attribute {
            case let .model(_, file, _, _): fileId = file.fileId.id
            case let .pattern(_, file, _): patternId = file.fileId.id
            case let .backdrop(_, _, inner, outer, pattern, text, _): colors = (inner, outer, pattern, text)
            default: break
            }
        }
        guard let fileId, let patternId, let colors else { return false }
        return self.setLocalEmojiStatus(accountId: accountId, targetPeerId: targetPeerId, status: PeerEmojiStatus(content: .starGift(id: gift.id, fileId: fileId, title: gift.title, slug: gift.slug, patternFileId: patternId, innerColor: colors.0, outerColor: colors.1, patternColor: colors.2, textColor: colors.3), expirationDate: expirationDate))
    }
}

extension VisualGramLocalAppearance {
    public func hidesActivity(accountId: EnginePeer.Id) -> Bool {
        let key = String(accountId.toInt64())
        self.lock.lock()
        defer { self.lock.unlock() }
        if let configured = self.values[key]?.ghostMode { return configured }
        // The encrypted appearance vault can be unavailable before activation or after expiry.
        return self.defaults.stringArray(forKey: "duckgram.privacy.hiddenAccounts.v1")?.contains(key) == true
    }

    func hidesActivity(in transaction: Transaction) -> Bool {
        guard let account = transaction.getState() as? AuthorizedAccountState else { return false }
        return self.hidesActivity(accountId: account.peerId)
    }

    public func hidesActivitySignal(accountId: EnginePeer.Id) -> Signal<Bool, NoError> {
        self.changes |> map { _ in self.hidesActivity(accountId: accountId) } |> distinctUntilChanged
    }
}
