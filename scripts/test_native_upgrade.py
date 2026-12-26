"""Exercise the actual Swift upgrade transaction with lightweight engine types."""
from pathlib import Path
import subprocess
import tempfile


def source():
    root = Path(__file__).resolve().parents[1]
    appearance = (root / "native/VisualGramLocalAppearance.swift").read_text(encoding="utf-8")
    management = (root / "native/VisualGramGiftManagement.swift").read_text(encoding="utf-8")
    model = appearance[appearance.index("public struct VisualGramGift:"):appearance.index("    public func displayGift(")] + "}\n"
    reference = management[management.index("    static func isLocalReference("):management.index("    @discardableResult\n    func updateGift(")]
    trading = (root / "native/VisualGramGiftTrading.swift").read_text(encoding="utf-8")
    ledger = trading[trading.index("    static func recordStarsTransaction("):trading.index("    func localReference(messageId:")]
    remove = management[management.index("    static func removeGiftData("):management.index("    func reorderGifts(")]
    actions = management[management.index("    func localCatalogReference("):].split("\n}", 1)[0]
    return STUBS + model + STORE + reference + ledger + remove + actions + "\n}\n" + CHECKS


STUBS = r'''
import Foundation
final class VisualGramCloudSync {
    static let shared = VisualGramCloudSync()
    var enabled = false
    func observeProfile(accountId: Int64, peerId: Int64) {}
    func isLocalAccount(_ id: Int64) -> Bool { false }
    func flushOutgoingGifts() {}
}
public final class VisualGramActivation {
    public static let shared = VisualGramActivation()
    public var hasAccess = true
    public var appearanceAuthorization: Bool?
    func authorizesAppearance() -> Bool { appearanceAuthorization ?? hasAccess }
    func appearanceStorageKey() -> Data? { authorizesAppearance() ? Data(repeating: 7, count: 32) : nil }
}
public typealias MessageTextEntity = Int
public struct StarsAmount: Codable, Equatable { let value: Int64; let nanos: Int32 }
public struct CurrencyAmount: Codable, Equatable { public enum Currency: Codable { case stars, ton }; let amount: StarsAmount; let currency: Currency }
public enum EnginePeer {
    public struct Id: Codable, Hashable {
        let value: Int64
        public init(_ value: Int64) { self.value = value }
        public func toInt64() -> Int64 { self.value }
    }
}
public enum EngineMessage {
    public struct Id: Hashable { let peerId: EnginePeer.Id; let namespace: Int32; let id: Int32 }
}
public enum StarGiftReference: Equatable, Hashable { case message(messageId: EngineMessage.Id) }
public enum StarGift: Codable, Equatable {
    public struct Gift: Codable, Equatable {
        public struct Availability: Codable, Equatable { var remains: Int32 = 100000; let total: Int32 }
        public struct PerUserLimit: Codable, Equatable { let total: Int32; let remains: Int32 }
        public struct Flags: OptionSet, Codable { public var rawValue: Int32; public init(rawValue: Int32) { self.rawValue = rawValue }; static let isAuction = Flags(rawValue: 8); static let requiresPremium = Flags(rawValue: 2) }
        let id: Int64; let title: String?; let availability: Availability?; let releasedBy: EnginePeer.Id?
        var price: Int64 = 15; var upgradeStars: Int64? = 5; var soldOut: Bool?; var flags: Flags = []; var perUserLimit: PerUserLimit?; var lockedUntilDate: Int32?
    }
    public struct UniqueGift: Codable, Equatable {
        public enum Owner: Codable, Equatable { case peerId(EnginePeer.Id) }
        public struct Availability: Codable, Equatable { let issued: Int32; let total: Int32 }
        public enum Attribute: Codable, Equatable {
            public enum AttributeType { case model, pattern, backdrop, originalInfo }
            case model(String, Int, Int32, Bool), pattern(Int), backdrop(Int), originalInfo(senderPeerId: EnginePeer.Id?, recipientPeerId: EnginePeer.Id?, date: Int32, text: String, entities: [MessageTextEntity]?)
            static func model(_ id: Int) -> Self { .model("Model", id, 1, false) }
            var attributeType: AttributeType {
                switch self { case .model: return .model; case .pattern: return .pattern; case .backdrop: return .backdrop; case .originalInfo: return .originalInfo }
            }
        }
        let id: Int64; let giftId: Int64; let title: String; let number: Int32; let slug: String
        let owner: Owner?; let attributes: [Attribute]; let availability: Availability
        let giftAddress: String?; let resellAmounts: [CurrencyAmount]?; let resellForTonOnly: Bool
        let releasedBy: EnginePeer.Id?; let valueAmount: Int64?; let valueCurrency: String?; let valueUsdAmount: Int64?
        public struct Flags: OptionSet, Codable { public let rawValue: Int32; public init(rawValue: Int32) { self.rawValue = rawValue }; public static let isThemeAvailable = Flags(rawValue: 1); public static let isBurned = Flags(rawValue: 2); public static let isOnchainSale = Flags(rawValue: 4); public static let isFixedSale = Flags(rawValue: 8); public static let isMySale = Flags(rawValue: 16) }
        let flags: Flags; let themePeerId: EnginePeer.Id?; let peerColor: Int?; let hostPeerId: EnginePeer.Id?
        let minOfferStars: Int64?; var minOfferNanotons: Int64? = nil; var feeBps: Int32? = nil; let craftChancePermille: Int32?
    }
    case generic(Gift), unique(UniqueGift)
}
public struct StarGiftUpgradePreview { let attributes: [StarGift.UniqueGift.Attribute] }
public enum ProfileGiftsContext {
    public struct Filters: OptionSet { public let rawValue: Int; public init(rawValue: Int) { self.rawValue = rawValue }; static let displayed = Filters(rawValue: 1); static let hidden = Filters(rawValue: 2); static let unlimited = Filters(rawValue: 4); static let limitedUpgradable = Filters(rawValue: 8); static let limitedNonUpgradable = Filters(rawValue: 16); static let unique = Filters(rawValue: 32) }
    public enum Sorting { case date, value }
    public struct State {
        public struct StarGift {
            let gift: SwiftGift; let reference: StarGiftReference?; let owner: EnginePeer.Id; var date: Int32 = 0; var savedToProfile = true; var pinnedToTop = false
            func withPinnedToTop(_ value: Bool) -> Self { var result = self; result.pinnedToTop = value; return result }
        }
        var gifts: [StarGift] = []; var filteredGifts: [StarGift] = []; var count: Int32? = 0; var filter: Filters = [.displayed, .hidden]; var sorting: Sorting = .date
    }
}
public typealias SwiftGift = StarGift
public extension VisualGramGift {
    func profileGift(accountId: EnginePeer.Id, sender: EnginePeer?) -> ProfileGiftsContext.State.StarGift {
        return .init(gift: self.gift, reference: self.reference(accountId: accountId), owner: accountId, date: self.date, savedToProfile: self.savedToProfile ?? true, pinnedToTop: self.pinnedToTop ?? false)
    }
}
'''

STORE = r'''
public struct PeerEmojiStatus: Codable {
    public enum Content: Codable { case starGift(Int64, Int64, String, String, Int64, Int32, Int32, Int32, Int32) }
    var content: Content
}
public struct VisualGramAppearance: Codable {
    var enabled = true
    var gifts: [VisualGramGift] = []
    var giftOrder: [String]?
    var giftPinOrder: [String]?
    var gramCardGiftIds: [String]?
    var gramCardPlacements: [String: Int]?
    var gramCardBackgroundId: String?
    var overridesEmojiStatus = false
    var emojiStatus: PeerEmojiStatus?
    var stars: Int64? = 25
    var starsHistory: [VisualGramGift.StarsTransaction]?
}
public final class VisualGramLocalAppearance {
    var values: [Int64: VisualGramAppearance] = [:]
    var rejectWrite = false
    func snapshotValues() -> [String: VisualGramAppearance] { Dictionary(uniqueKeysWithValues: values.map { (String($0.key), $0.value) }) }
    func updateValues(_ change: (inout [String: VisualGramAppearance]) -> Void) -> Bool {
        var copy = Dictionary(uniqueKeysWithValues: values.map { (String($0.key), $0.value) })
        change(&copy)
        if rejectWrite { return false }
        values = Dictionary(uniqueKeysWithValues: copy.map { (Int64($0.key)!, $0.value) })
        return true
    }
    func canManageLocalGift(accountId: EnginePeer.Id, reference: StarGiftReference?) -> Bool {
        guard case let .message(id) = reference, id.peerId == accountId else { return false }
        return localGift(accountId: accountId, reference: reference)?.isHistoryOnly != true
    }
    func appearance(accountId: EnginePeer.Id, targetPeerId: EnginePeer.Id? = nil) -> VisualGramAppearance { values[(targetPeerId ?? accountId).toInt64()] ?? VisualGramAppearance() }
    func update(accountId: EnginePeer.Id, targetPeerId: EnginePeer.Id, change: (inout VisualGramAppearance) -> Void) {
        var value = appearance(accountId: accountId, targetPeerId: targetPeerId)
        change(&value); values[targetPeerId.toInt64()] = value
    }
'''

CHECKS = r'''
let owner = EnginePeer.Id(10), viewer = EnginePeer.Id(20)
let store = VisualGramLocalAppearance()
var original = VisualGramGift(gift: .generic(.init(id: 42, title: "Sample Gift", availability: .init(total: 500), releasedBy: nil)), counterpartyId: 30, date: 100, text: "caption")
original.pinnedToTop = true; original.savedToProfile = true; original.collectionIds = [8]
store.values[10] = .init(gifts: [original])
let reference = original.reference(accountId: owner)
let attributes: [StarGift.UniqueGift.Attribute] = [.model(1), .model(2), .pattern(3), .pattern(4), .backdrop(5), .backdrop(6)]
do {
    var heart = StarGift.Gift(id: 99, title: "Heart", availability: nil, releasedBy: nil)
    heart.upgradeStars = nil
    let other = StarGift.Gift(id: 42, title: "Other", availability: nil, releasedBy: nil)
    let item = VisualGramGift(gift: .generic(heart), counterpartyId: 30, date: 100, text: "")
    let testStore = VisualGramLocalAppearance()
    testStore.values[10] = .init(gifts: [item])
    let ref = item.reference(accountId: owner)
    let preview = StarGiftUpgradePreview(attributes: attributes)
    assert(VisualGramLocalAppearance.makeUpgradedGift(heart, preview: preview, ownerId: owner) == nil)
    for entry in [nil, heart, other] as [StarGift.Gift?] {
        assert(testStore.upgradeLocalGift(accountId: owner, reference: ref, preview: preview, keepOriginalInfo: true, catalogGift: entry) == nil)
        assert(testStore.values[10]?.stars == 25 && testStore.values[10]?.starsHistory == nil)
        assert(testStore.localGift(accountId: owner, reference: ref)?.gift == item.gift)
    }
    var disabled = other
    disabled.upgradeStars = nil
    assert(store.upgradeLocalGift(accountId: owner, reference: reference, preview: preview, keepOriginalInfo: true, catalogGift: disabled) == nil)
    assert(store.values[10]?.stars == 25 && store.values[10]?.starsHistory == nil)
    var enabled = heart
    enabled.upgradeStars = 25
    assert(testStore.upgradeLocalGift(accountId: owner, reference: ref, preview: preview, keepOriginalInfo: true, catalogGift: enabled) != nil)
    assert(testStore.values[10]?.stars == 0 && testStore.values[10]?.starsHistory?.count == 1)
}
assert(store.upgradeLocalGift(accountId: viewer, reference: reference, preview: .init(attributes: [.model(1)]), keepOriginalInfo: true) == nil, "incomplete preview upgraded")
assert(store.localGift(accountId: viewer, reference: reference)?.gift == original.gift)
assert(store.upgradeLocalGift(accountId: viewer, reference: reference, preview: .init(attributes: attributes), keepOriginalInfo: true) == nil, "non-owner upgraded")
store.rejectWrite = true
assert(store.upgradeLocalGift(accountId: owner, reference: reference, preview: .init(attributes: attributes), keepOriginalInfo: false) == nil)
assert(store.values[10]?.stars == 25 && store.values[10]?.starsHistory == nil)
store.rejectWrite = false
store.values[10]?.stars = 24
assert(store.upgradeLocalGift(accountId: owner, reference: reference, preview: .init(attributes: attributes), keepOriginalInfo: true) == nil)
assert(store.values[10]?.stars == 24 && store.values[10]?.starsHistory == nil)
store.values[10]?.stars = 25
let result = store.upgradeLocalGift(accountId: owner, reference: reference, preview: .init(attributes: attributes), keepOriginalInfo: false)!
assert(result.owner == owner && result.reference == reference, "owner or stable reference changed")
let upgraded = store.localGift(accountId: viewer, reference: reference)!
assert(upgraded.identifier == original.identifier && upgraded.pinnedToTop == true && upgraded.collectionIds == [8] && upgraded.savedToProfile == true)
assert(upgraded.counterpartyId == 30 && upgraded.date == 100 && upgraded.text == "caption", "history metadata lost")
assert(upgraded.hidesOriginalInfo == true)
if case let .unique(unique) = upgraded.gift {
    assert(unique.owner == .peerId(owner) && unique.giftId == 42 && unique.number >= 1 && unique.number <= 500)
    assert(unique.attributes.count == 3 && unique.attributes.allSatisfy { attributes.contains($0) })
} else { assertionFailure("not upgraded") }
assert(store.appearance(accountId: viewer).gifts.isEmpty, "viewer identity received owner's gift")
assert(store.upgradeLocalGift(accountId: owner, reference: reference, preview: .init(attributes: attributes), keepOriginalInfo: true) == nil, "upgraded twice")
assert(store.values[10]?.stars == 0)
assert(store.values[10]?.starsHistory?.map { $0.amount } == [-25])
assert(store.values[10]?.starsHistory?.first?.title == "Улучшение подарка")
let data = try JSONEncoder().encode(store.values)
store.values = try JSONDecoder().decode([Int64: VisualGramAppearance].self, from: data)
assert(store.localGift(accountId: viewer, reference: reference)?.gift == upgraded.gift, "upgrade lost after restart")
assert(!store.deleteLocalOrdinaryGift(accountId: owner, reference: reference), "stale ordinary card removed an NFT")
if case let .unique(collectible) = upgraded.gift {
    let catalog = VisualGramLocalAppearance()
    catalog.values[20] = .init(gifts: [upgraded])
    assert(catalog.localCatalogReference(collectible) == nil, "same slug belonging to another account")
    catalog.values[10] = .init(gifts: [upgraded])
    assert(catalog.localCatalogReference(collectible) == reference)
}
do {
    let local = VisualGramLocalAppearance()
    let heart = StarGift.Gift(id: 99, title: "Heart", availability: nil, releasedBy: nil)
    var first = VisualGramGift(gift: .generic(heart), counterpartyId: 30, date: 100, text: "")
    first.localIdentifier = "first"
    var second = first
    second.localIdentifier = "second"
    let ref = first.reference(accountId: owner)
    let real = StarGiftReference.message(messageId: .init(peerId: owner, namespace: 0, id: first.localReferenceId))
    local.values[10] = .init(gifts: [first, second], giftOrder: ["first", "second"], gramCardGiftIds: ["first", "second"], gramCardBackgroundId: "first")
    local.values[20] = .init(gifts: [first])
    assert(!local.deleteLocalOrdinaryGift(accountId: owner, reference: real))
    assert(!local.deleteLocalOrdinaryGift(accountId: viewer, reference: ref))
    assert(!local.deleteLocalOrdinaryGift(accountId: owner, reference: ref, expectedIdentifier: "second"))
    assert(!local.deleteLocalOrdinaryGift(accountId: owner, reference: ref, expectedGiftId: 12))
    local.values[10]?.gifts.append(first)
    assert(!local.deleteLocalOrdinaryGift(accountId: owner, reference: ref), "ambiguous reference")
    local.values[10]?.gifts.removeLast()
    local.values[10]?.gifts[0].isHistoryOnly = true
    assert(!local.deleteLocalOrdinaryGift(accountId: owner, reference: ref))
    local.values[10]?.gifts[0].isHistoryOnly = false
    local.values[10]?.gifts[0].direction = .sent
    assert(!local.deleteLocalOrdinaryGift(accountId: owner, reference: ref))
    local.values[10]?.gifts[0].direction = .received
    local.rejectWrite = true
    assert(!local.deleteLocalOrdinaryGift(accountId: owner, reference: ref))
    assert(local.values[10]?.gifts.count == 2)
    local.rejectWrite = false
    assert(local.deleteLocalOrdinaryGift(accountId: owner, reference: ref, expectedIdentifier: "first", expectedGiftId: 99))
    assert(!local.deleteLocalOrdinaryGift(accountId: owner, reference: ref))
    local.values = try JSONDecoder().decode([Int64: VisualGramAppearance].self, from: JSONEncoder().encode(local.values))
    let saved = local.appearance(accountId: owner)
    assert(saved.gifts.map { $0.identifier } == ["second"] && saved.giftOrder == ["second"])
    assert(saved.gramCardGiftIds == ["second"] && saved.gramCardBackgroundId == nil)
    assert(local.appearance(accountId: viewer).gifts.count == 1)
    assert(saved.stars == 25 && saved.starsHistory == nil)
    print("PASS: ordinary gift removal, duplicate copies, account, real reference, stale card, write failure and restart")
}
var combinations = Set<String>()
for _ in 0..<100 {
    store.values[10] = .init(gifts: [original])
    let random = store.upgradeLocalGift(accountId: owner, reference: reference, preview: .init(attributes: attributes), keepOriginalInfo: true)!
    if case let .unique(unique) = random.gift { combinations.insert(String(describing: unique.attributes)) }
}
assert(combinations.count > 1, "all random results identical")
original.direction = .sent; store.values[10] = .init(gifts: [original])
assert(store.upgradeLocalGift(accountId: viewer, reference: original.reference(accountId: owner), preview: .init(attributes: attributes), keepOriginalInfo: true) == nil, "outgoing gift upgraded in sender's profile")
print("PASS: random supported attributes, incomplete preview, owner, stable references, history, pins, collections, restart and single upgrade")
'''


if __name__ == "__main__":
    with tempfile.TemporaryDirectory(prefix="visualgram-upgrade-") as folder:
        swift = Path(folder) / "UpgradeTests.swift"
        executable = Path(folder) / "upgrade-tests"
        swift.write_text(source(), encoding="utf-8")
        subprocess.run(["xcrun", "swiftc", str(swift), "-o", str(executable)], check=True)
        subprocess.run([str(executable)], check=True)

