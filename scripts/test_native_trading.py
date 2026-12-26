"""Execute the production ownership and local-market transactions as Swift."""
from pathlib import Path
import subprocess
import tempfile
from test_native_upgrade import STUBS


def source():
    root = Path(__file__).resolve().parents[1]
    appearance = (root / 'native/VisualGramLocalAppearance.swift').read_text(encoding='utf-8')
    model = appearance[appearance.index('public struct VisualGramGift:'):appearance.index('    public func profileGift(')] + '}\n'
    management = (root / 'native/VisualGramGiftManagement.swift').read_text(encoding='utf-8')
    reference = management[management.index('    static func isLocalReference('):management.index('    // Read-only preview samples')]
    imports = management[management.index('    func addGift('):management.index('    func scheduleGift(')].rstrip().removesuffix('@discardableResult') + '\n'
    price = management[management.index('    static let localGiftUpgradeStars:'):management.index('    func upgradeLocalGift(')]
    upgraded = price + management[management.index('    static func makeUpgradedGift('):management.index('    @discardableResult\n    func updateGift(')]
    visibility = management[management.index('    static func publicGiftOrder('):management.index('    func collection(')]
    removals = management[management.index('    func removeLocalGifts('):management.index('    func reorderGifts(')]
    trading = (root / 'native/VisualGramGiftTrading.swift').read_text(encoding='utf-8')
    trading = trading[:trading.index('    func localMarketState(')] + '}\n'
    reordering = management[management.index('    static func orderedOwnedGifts('):management.index('    func chatGifts(')]
    premium_model = appearance[appearance.index('public struct VisualGramPremiumGift:'):appearance.index('public struct VisualGramAppearance:')]
    imported = (root / 'native/VisualGramCollectionImport.swift').read_text(encoding='utf-8')
    item = 'public enum VisualGramCollectionImport {\n' + imported[imported.index("    public struct Item {"):imported.index("    public static func username(")] + '}\n'
    # macOS needs CoreGraphics for the popover's CGRect initializers and .zero.
    stubs = "import CoreGraphics\n" + STUBS.replace("case message(messageId: EngineMessage.Id) }", "case message(messageId: EngineMessage.Id), peer(peerId: EnginePeer.Id, id: Int64), slug(String) }")
    return stubs + item + model + premium_model + STORE + reordering + reference + imports + upgraded + removals + visibility + '}\n' + trading + CHECKS + PURCHASE_CHECKS + REMOVAL_CHECKS + SELLER_CHECKS + PREMIUM_CHECKS + ONCHAIN_CHECKS + PIN_CHECKS + LINK_CHECKS + browser_checks(root)


def browser_checks(root):
    forms = (root / "native/VisualGramMenuForms.swift").read_text(encoding="utf-8")
    browser = (root / "native/VisualGramGiftBrowser.swift").read_text(encoding="utf-8")
    row = forms[forms.index("struct VisualGramListRow {"):forms.index("private final class VisualGramListCell")]
    filters = browser[browser.index("    enum Filter:"):browser.index("    let tabs =")]
    order = browser[browser.index("    static func reordered("):browser.index("    @objc private func startTransfer()")]
    extension = browser[browser.index("extension VisualGramListRow {"):]
    presentation = browser[browser.index("    private func show(_ alert:"):browser.index("    @objc private func pickFilter()")]
    return '\n' + ALERT_TEST.replace('    // PRESENTATION', presentation) + row + 'enum Browser {\n' + filters + order + '}\n' + extension + r'''
do {
    let items = ["a", "b", "c", "d", "e"]
    let picked: Set<String> = ["d", "b"]
    assert(Browser.reordered(items, selected: picked, before: nil, first: true) == ["b","d","a","c","e"])
    assert(Browser.reordered(items, selected: picked, before: nil, first: false) == ["a","c","e","b","d"])
    assert(Browser.reordered(items, selected: picked, before: "c", first: false) == ["a","b","d","c","e"])
    assert(Browser.reordered(items, selected: picked, before: "missing", first: false) == nil)
    var nft = VisualGramGift(gift: .unique(unique(10, "Duck-10")), counterpartyId: nil, date: 4, text: "")
    func row(_ key: String) -> VisualGramListRow { .init(id:key,title:"",subtitle:"",gift:nft) }
    assert(Browser.Filter.nft.includes(row("1")) && !Browser.Filter.ordinary.includes(row("1")))
    assert(Browser.Filter.pending.includes(row("series:1")) && !Browser.Filter.received.includes(row("pending:1")))
    nft.operationEventKind = "collectionImport"
    assert(Browser.Filter.copy.includes(row("2")) && !Browser.Filter.received.includes(row("2")))
    nft.operationEventKind = nil
    nft.operationKind = .transfer
    assert(Browser.Filter.transfer.includes(row("3")) && !Browser.Filter.received.includes(row("3")))
    print("PASS gift and event filters, stable move to start/end/before, stale selection")
}
'''


# The host is deliberately not a UIKit presenter. Display forwards modal
# presentations to its window root. Exercise the real browser's retry path.
ALERT_TEST = r'''
enum AlertTest {
    final class DispatchQueue {
        static let main = DispatchQueue()
        var pending: [() -> Void] = []
        func async(execute: @escaping () -> Void) { pending.append(execute) }
        func asyncAfter(deadline: DispatchTime, execute: @escaping () -> Void) { pending.append(execute) }
        func step() { pending.removeFirst()() }
    }
    final class Window { var rootViewController: Controller? }
    final class UIView {
        var bounds = CGRect(x:0, y:0, width:80, height:40)
        var isHidden = false
        weak var window: Window?
    }
    final class Popover { var sourceView: UIView?; var sourceRect = CGRect.zero; var permittedArrowDirections = [1] }
    final class Coordinator {
        var end: ((Int) -> Void)?
        func animate(alongsideTransition: Int?, completion: @escaping (Int) -> Void) -> Bool { end = completion; return true }
    }
    class Controller {
        var isViewLoaded = true, isMovingFromParent = false, isBeingDismissed = false
        let view = UIView()
        var viewIfLoaded: UIView? { view }
        var presentedViewController: Controller?
        var transitionCoordinator: Coordinator?
        func present(_ alert: UIAlertController, animated: Bool) { assert(presentedViewController == nil); presentedViewController = alert }
    }
    final class UIAlertController: Controller { var popoverPresentationController: Popover? }
    final class Host {
        let isViewLoaded = true, isMovingFromParent = false, isBeingDismissed = false
        let view = UIView()
    }
    final class Browser {
        var host: Host? = Host()
        weak var presentedAlert: UIAlertController?
        var alertGeneration = 0
        func open(_ alert: UIAlertController, anchor: UIView? = nil) { show(alert, anchor: anchor) }
    // PRESENTATION
    }
    static func run() {
        let browser = Browser(), root = Controller(), window = Window(), anchor = UIView()
        window.rootViewController = root; root.view.window = window; browser.host?.view.window = window
        let first = UIAlertController(), second = UIAlertController(), third = UIAlertController()
        first.popoverPresentationController = Popover()
        browser.open(first, anchor: anchor)
        assert(first.popoverPresentationController?.sourceView === browser.host?.view)
        browser.open(second)
        assert(root.presentedViewController === first)
        first.isBeingDismissed = true; first.transitionCoordinator = Coordinator()
        DispatchQueue.main.step()
        root.presentedViewController = nil; first.isBeingDismissed = false
        first.transitionCoordinator!.end!(0)
        DispatchQueue.main.step()
        assert(root.presentedViewController === second)
        browser.open(third)
        browser.alertGeneration += 1
        root.presentedViewController = nil; DispatchQueue.main.step()
        assert(root.presentedViewController == nil)
        let unrelated = Controller()
        root.presentedViewController = unrelated; browser.open(third)
        assert(root.presentedViewController === unrelated && DispatchQueue.main.pending.isEmpty)
        root.presentedViewController = nil; browser.host?.view.window = nil; browser.open(third)
        assert(root.presentedViewController == nil)
        print("PASS: root presenter, dismissal completion, popover fallback, cancellation and detached gift browser")
    }
}
AlertTest.run()
'''


LINK_CHECKS = r'''
do {
    let expected = "https://t.me/nft/LibertyFigure-191773"
    for slug in ["custom-" + UUID().uuidString, "DuckGramGift-" + UUID().uuidString, "Gift-" + UUID().uuidString, "DuckGram_" + String(repeating: "a", count: 64), "LibertyFigure-8"] {
        let gift = unique(-1, slug, title: "Liberty Figure", number: 191773)
        precondition(VisualGramLocalAppearance.localGiftLink(gift) == expected)
        precondition(gift.slug == slug)
    }
    let imported = unique(2, "LibertyFigure-191773", title: "Статуя", number: 191773)
    precondition(VisualGramLocalAppearance.localGiftLink(imported) == expected)
    precondition(VisualGramLocalAppearance.nftSlugs(from: expected) == ["LibertyFigure-191773"])
    precondition(VisualGramLocalAppearance.localGiftLink(unique(-2, "custom-uuid", title: "Durov's Cap", number: 7)) == "https://t.me/nft/DurovsCap-7")
    precondition(VisualGramLocalAppearance.localGiftLink(unique(-3, "custom-uuid", title: "🎁")) == nil)
    precondition(VisualGramLocalAppearance.localGiftLink(unique(-4, "Test-0", number: 0)) == nil)
    print("PASS: public NFT copy links, legacy identifiers, imported slugs and validation")
}
'''


PIN_CHECKS = r'''
do {
    typealias Item = ProfileGiftsContext.State.StarGift
    let store = VisualGramLocalAppearance()
    func remote(_ number: Int32) -> Item {
        let reference = StarGiftReference.message(messageId: .init(peerId: a, namespace: 0, id: number))
        return Item(gift: .unique(unique(Int64(number), "Real-\(number)")), reference: reference, owner: a, pinnedToTop: true)
    }
    let first = remote(1), second = remote(2)
    let r1 = first.reference!, r2 = second.reference!
    let server = ProfileGiftsContext.State(gifts: [first, second], filteredGifts: [second], count: 1)
    let visual = VisualGramGift(gift: .unique(unique(100, "Local-100")), counterpartyId: nil, date: 100, text: "")
    let local = visual.reference(accountId: a)
    store.values["10"] = .init(enabled: true, gifts: [visual], giftOrder: [visual.identifier])
    func merged() -> ProfileGiftsContext.State {
        store.profileState(server, accountId: a, peerId: a, collectionId: nil, pinLimit: 2)
    }
    func pins(_ items: [Item]) -> [StarGiftReference] {
        items.filter { $0.pinnedToTop }.compactMap { $0.reference }
    }
    func save(_ refs: [StarGiftReference]) -> Bool {
        store.saveProfilePins(peerId: a, state: merged(), references: refs, limit: 2)
    }
    precondition(!VisualGramLocalAppearance.usesLocalPins(store.values["10"]!, references: [r1]))
    precondition(VisualGramLocalAppearance.usesLocalPins(store.values["10"]!, references: [local]))
    precondition(pins(merged().gifts) == [r1, r2])
    precondition(!save([r1, r2, local]) && !save([local, local]) && !save([remote(9).reference!]))
    precondition(save([r1, local]))
    precondition(pins(merged().gifts) == [r1, local] && merged().gifts.count == 3)
    precondition(pins(merged().filteredGifts) == [local])
    precondition(pins(server.gifts) == [r1, r2])
    precondition(save([local, r1]) && pins(merged().gifts) == [local, r1])
    let saved = store.values["10"]!
    let snapshot = try! JSONEncoder().encode(saved)
    store.values["10"] = try! JSONDecoder().decode(VisualGramAppearance.self, from: snapshot)
    precondition(pins(merged().gifts) == [local, r1])
    var published = saved
    published.giftOrder = VisualGramLocalAppearance.publicGiftOrder(order: saved.giftOrder, pins: saved.giftPinOrder!)
    published.giftPinOrder = nil
    VisualGramLocalAppearance.readPublicGiftOrder(&published)
    precondition(published.giftPinOrder == ["local:Local-100", "nft:Real-1"] && published.giftOrder == saved.giftOrder)
    store.values["10"] = published
    precondition(pins(store.profileState(server, accountId: b, peerId: a, collectionId: nil, pinLimit: 2).gifts) == [local, r1])
    precondition(pins(store.profileState(server, accountId: b, peerId: b, collectionId: nil).gifts) == [r1, r2])
    precondition(save([r2, r1]) && pins(merged().gifts) == [r2, r1])
    precondition(store.values["10"]!.gifts[0].pinnedToTop == false)
    precondition(VisualGramLocalAppearance.usesLocalPins(store.values["10"]!, references: []))
    precondition(save([]) && pins(merged().gifts).isEmpty)
    store.values["10"]!.giftPinOrder = nil
    precondition(pins(merged().gifts) == [r1, r2])
    store.values["10"]!.gifts[0].pinnedToTop = true
    precondition(pins(merged().gifts) == [local, r1] && pins(merged().filteredGifts) == [local])
    store.values["10"] = saved
    store.values["10"]!.gifts[0].savedToProfile = false
    precondition(pins(merged().gifts) == [r1, r2])
    store.values["10"]!.gifts = []
    precondition(pins(merged().gifts) == [r1, r2])
    let extra = VisualGramGift(gift: .unique(unique(101, "Local-101")), counterpartyId: nil, date: 101, text: "")
    let l2 = extra.reference(accountId: a)
    store.values["10"] = saved
    store.values["10"]!.gifts.append(extra)
    precondition(store.saveProfilePins(peerId: a, state: merged(), references: [local, r1, l2], limit: 3))
    precondition(store.saveGiftOrder(accountId: a, targetPeerId: a, identifiers: [extra.identifier, visual.identifier]))
    let sorted = store.profileState(server, accountId: a, peerId: a, collectionId: nil, pinLimit: 3)
    precondition(pins(sorted.gifts) == [l2, r1, local])
    precondition(pins(merged().gifts) == [l2, r1])
    let stale = merged()
    store.values["10"]!.gifts.removeAll { $0.identifier == extra.identifier }
    precondition(!store.saveProfilePins(peerId: a, state: stale, references: [l2], limit: 2))
    precondition(pins(merged().gifts) == [r1, local])
    precondition(pins(store.profileState(server, accountId: a, peerId: a, collectionId: nil, pinLimit: 0).gifts).isEmpty)
    print("Mixed pins passed")
}
'''


STORE = r'''
enum Namespaces {
    enum Peer {
        static let CloudUser: Int32 = 0
        static let CloudChannel: Int32 = 2
    }
}
extension EnginePeer.Id { var namespace: Int32 { self.toInt64() < 0 ? 2 : 0 } }
public struct PeerEmojiStatus: Codable {
    public enum Content: Codable { case starGift(Int64, Int64, String, String, Int64, Int32, Int32, Int32, Int32) }
    var content: Content
}
public struct VisualGramAppearance: Codable {
    var enabled = false
    var premium = false
    var gifts: [VisualGramGift] = []
    var giftOperationHistory: [VisualGramGift]?
    var premiumGifts: [VisualGramPremiumGift]?
    var giftOrder: [String]?
    var giftPinOrder: [String]?
    var hiddenTelegramGifts: [String: String]?
    var gramDisplayAddress: String?
    var gramCardGiftIds: [String]?
    var gramCardBackgroundId: String?
    var gramCardPlacements: [String: VisualGramGift.CardPlacement]?
    var stars: Int64?
    var giftPurchaseCounts: [String: Int32]?
    var starsHistory: [VisualGramGift.StarsTransaction]?
    var overridesEmojiStatus = false
    var emojiStatus: PeerEmojiStatus?
}
public final class VisualGramLocalAppearance {
    static func editGiftOperationNarrative(_ original: VisualGramGift, profile: Int64, counterparty: Int64?, date: Int32, text: String, values: inout [String: VisualGramAppearance]) {}
    var values: [String: VisualGramAppearance] = [:]
    var beforeUpdate: (() -> Void)?
    func snapshotValues() -> [String: VisualGramAppearance] { values }
    @discardableResult
    func updateValues(recordOperations: Bool = true, _ change: (inout [String: VisualGramAppearance]) -> Void) -> Bool { let hook = beforeUpdate; beforeUpdate = nil; hook?(); change(&values); return true }
    func appearance(accountId: EnginePeer.Id, targetPeerId: EnginePeer.Id? = nil) -> VisualGramAppearance { values[String((targetPeerId ?? accountId).toInt64())] ?? VisualGramAppearance() }
    func update(accountId: EnginePeer.Id, targetPeerId: EnginePeer.Id? = nil, _ change: (inout VisualGramAppearance) -> Void) { let key = String((targetPeerId ?? accountId).toInt64()); var value = values[key] ?? VisualGramAppearance(); change(&value); values[key] = value }
'''

PREMIUM_CHECKS = r'''
let premiumStore = VisualGramLocalAppearance()
premiumStore.values["10"] = .init(enabled: true, stars: 2500)
premiumStore.values["20"] = .init(stars: 100)
assert(premiumStore.buyLocalPremiumGift(accountId: a, recipientPeerId: b, months: 12, price: 2500, text: "Thanks", entities: [3], now: 500) == .success)
let premiumBuyer = premiumStore.appearance(accountId: a)
let premiumRecipient = premiumStore.appearance(accountId: a, targetPeerId: b)
assert(premiumRecipient.enabled && premiumRecipient.premium && premiumRecipient.stars == 100)
assert(premiumStore.appearance(accountId: b).premium && !premiumBuyer.premium)
assert(premiumBuyer.stars == 0 && premiumBuyer.starsHistory?.last?.amount == -2500)
assert(premiumBuyer.premiumGifts?.last?.recipientId == 20 && premiumBuyer.premiumGifts?.last?.months == 12)
assert(premiumBuyer.premiumGifts?.last?.text == "Thanks" && premiumBuyer.premiumGifts?.last?.entities == [3])
assert(premiumStore.buyLocalPremiumGift(accountId: a, recipientPeerId: c, months: 12, price: 2500, text: "", entities: [], now: 501) == .insufficientBalance)
assert(premiumStore.appearance(accountId: a).premiumGifts?.count == 1)
assert(premiumStore.appearance(accountId: a).starsHistory?.count == 1)
assert(!premiumStore.appearance(accountId: c).premium)
let premiumReload = try JSONDecoder().decode([String: VisualGramAppearance].self, from: JSONEncoder().encode(premiumStore.values))
assert(premiumReload["10"]?.premiumGifts == premiumBuyer.premiumGifts && premiumReload["20"]?.premium == true)
print("PASS: local Premium activation for recipient, debit, insufficient funds, caption, history and persistence")
'''


CHECKS = r'''
func unique(_ id: Int64, _ slug: String, title: String = "Test", number: Int32 = 1, ownerId: EnginePeer.Id = .init(10)) -> StarGift.UniqueGift {
    .init(id: id, giftId: 42, title: title, number: number, slug: slug, owner: .peerId(ownerId), attributes: [.model(1), .pattern(2), .backdrop(3)], availability: .init(issued: 1, total: 500), giftAddress: nil, resellAmounts: nil, resellForTonOnly: false, releasedBy: nil, valueAmount: nil, valueCurrency: nil, valueUsdAmount: nil, flags: [], themePeerId: nil, peerColor: nil, hostPeerId: nil, minOfferStars: nil, craftChancePermille: nil)
}
let a = EnginePeer.Id(10), b = EnginePeer.Id(20), c = EnginePeer.Id(30)
let store = VisualGramLocalAppearance()
let nft = unique(42, "Test-1")
var local = VisualGramGift(gift: .unique(nft), counterpartyId: 30, date: 100, text: "history")
local.pinnedToTop = true; local.collectionIds = [8]
store.values["10"] = .init(enabled: true, gifts: [local], stars: 100, overridesEmojiStatus: true, emojiStatus: .init(content: .starGift(42, 1, "Test", "Test-1", 2, 0, 0, 0, 0)))
let channelStore = VisualGramLocalAppearance()
let channelPeer = EnginePeer.Id(-99)
let channelRef = local.reference(accountId: channelPeer)
channelStore.values["-99"] = .init(enabled: true, gifts: [local])
channelStore.values["10"] = .init(enabled: true, stars: 25)
assert(channelStore.canTransferChannelGift(accountId: a, reference: channelRef))
assert(!channelStore.canManageLocalGift(accountId: a, reference: channelRef))
assert(!channelStore.transferLocalGift(accountId: a, reference: channelRef, recipientPeerId: channelPeer, now: 200))
assert(channelStore.transferLocalGift(accountId: a, reference: channelRef, recipientPeerId: b, now: 200))
assert(channelStore.values["10"]?.stars == 0 && channelStore.values["20"]?.gifts.count == 1)
assert(!channelStore.canTransferChannelGift(accountId: a, reference: channelRef))
assert(!channelStore.transferLocalGift(accountId: a, reference: channelRef, recipientPeerId: c, now: 201))
let ref = local.reference(accountId: a)
assert(store.canManageLocalGift(accountId: a, reference: ref))
assert(!store.canManageLocalGift(accountId: b, reference: ref))
assert(!store.transferLocalGift(accountId: b, reference: ref, recipientPeerId: c, now: 200))
assert(!store.transferLocalGift(accountId: a, reference: ref, recipientPeerId: a, now: 200))
assert(store.transferLocalGift(accountId: a, reference: ref, recipientPeerId: b, now: 200))
assert(!store.canManageLocalGift(accountId: a, reference: ref), "old owner retained control")
assert(!store.transferLocalGift(accountId: a, reference: ref, recipientPeerId: c, now: 201), "stale transfer duplicated NFT")
let ownedB = store.appearance(accountId: b).gifts.filter { $0.direction == .received && $0.isHistoryOnly != true }
assert(ownedB.count == 1 && ownedB[0].pinnedToTop == false && ownedB[0].collectionIds == nil && ownedB[0].resaleStars == nil)
assert(ownedB[0].counterpartyId == 10 && ownedB[0].date == 200 && ownedB[0].isTransferred == true)
let aGifts = store.appearance(accountId: a).gifts
assert(aGifts.allSatisfy { $0.isHistoryOnly == true })
assert(aGifts.contains { $0.direction == .sent && $0.counterpartyId == 20 && $0.date == 200 })
assert(store.appearance(accountId: a).emojiStatus == nil && store.appearance(accountId: a).stars == 75)
assert(store.appearance(accountId: a).starsHistory?.last?.amount == -25)
let afterFee = store.appearance(accountId: a).starsHistory?.count
assert(!store.transferLocalGift(accountId: a, reference: ref, recipientPeerId: c, now: 201))
assert(store.appearance(accountId: a).stars == 75 && store.appearance(accountId: a).starsHistory?.count == afterFee)
let bRef = ownedB[0].reference(accountId: b)
assert(store.localReference(slug: "Test-1") == bRef && store.canManageLocalGift(accountId: b, reference: bRef))
let sentNFT = store.appearance(accountId: a).gifts.first { $0.direction == .sent }!
guard case let .unique(sentAsset) = sentNFT.gift, case let .unique(receivedAsset) = ownedB[0].gift else { fatalError() }
assert(VisualGramLocalAppearance.localGiftLink(sentAsset) == "https://t.me/nft/Test-1")
assert(VisualGramLocalAppearance.localGiftLink(receivedAsset) == VisualGramLocalAppearance.localGiftLink(sentAsset))
let legacyIdentity = Data("\(b.toInt64()):\(ownedB[0].identifier)".utf8)
let legacySlug = "DuckGram_" + SHA256.hash(data: legacyIdentity).map { String(format: "%02x", $0) }.joined()
assert(store.giftForLocalLink(slug: legacySlug)?.0 == b)
assert(store.giftForLocalLink(slug: legacySlug)?.1.identifier == ownedB[0].identifier)
assert(store.giftForLocalLink(slug: "Test-1") == nil)

assert(!store.listLocalGift(accountId: a, reference: bRef, price: 50))
assert(!store.listLocalGift(accountId: b, reference: bRef, price: -1))
assert(store.listLocalGift(accountId: b, reference: bRef, price: 50))
store.values["30"] = .init(enabled: true, gifts: [], stars: 20)
assert(store.buyLocalGift(accountId: c, recipientPeerId: c, gift: nft, price: 50, requireListing: true, now: 300) == .insufficientBalance)
assert(store.appearance(accountId: c).stars == 20 && store.canManageLocalGift(accountId: b, reference: bRef))
store.values["30"]?.stars = 100
assert(store.buyLocalGift(accountId: c, recipientPeerId: c, gift: nft, price: 60, requireListing: true, now: 300) == .priceChanged)
assert(store.appearance(accountId: c).stars == 100)
assert(store.buyLocalGift(accountId: c, recipientPeerId: c, gift: nft, price: 50, requireListing: true, now: 300) == .success)
assert(store.appearance(accountId: c).stars == 50 && store.appearance(accountId: b).stars == 50)
assert(store.appearance(accountId: c).starsHistory?.last?.amount == -50 && store.appearance(accountId: b).starsHistory?.last?.amount == 50)
assert(!store.canManageLocalGift(accountId: b, reference: bRef))
assert(store.appearance(accountId: c).gifts.filter { $0.direction == .received && $0.isHistoryOnly != true }.count == 1)
assert(store.buyLocalGift(accountId: a, recipientPeerId: a, gift: nft, price: 50, requireListing: true, now: 301) == .priceChanged)
let catalog = unique(100, "Catalog-1")
assert(store.buyLocalGift(accountId: a, recipientPeerId: a, gift: catalog, price: 25, requireListing: false, now: 400) == .success)
assert(store.appearance(accountId: a).stars == 50)
assert(store.appearance(accountId: a).gifts.last?.counterpartyId == 10 && store.appearance(accountId: a).gifts.last?.purchaseStars == 25)
assert(store.buyLocalGift(accountId: a, recipientPeerId: a, gift: catalog, price: 25, requireListing: false, now: 401) == .unavailable)
assert(store.appearance(accountId: a).stars == 50)
let data = try JSONEncoder().encode(store.values)
store.values = try JSONDecoder().decode([String: VisualGramAppearance].self, from: data)
assert(store.appearance(accountId: c).stars == 50 && store.localReference(slug: "Test-1") == ownedB[0].reference(accountId: c))
print("PASS: owner-only controls, transfer history and author, stale references, pins, status clearing, listings, atomic local balances, insufficient funds, price changes, duplicate purchases and restart")
'''


PURCHASE_CHECKS = r'''
let purchases = VisualGramLocalAppearance()
purchases.values["10"] = .init(enabled: true, gifts: [], stars: 100)
var bear = StarGift.Gift(id: 7, title: "Bear", availability: nil, releasedBy: nil)
func buyBear(_ gift: StarGift.Gift, upgrade: Bool = false, preview: StarGiftUpgradePreview? = nil) -> VisualGramGiftPurchaseResult {
    purchases.buyLocalOrdinaryGift(accountId: a, recipientPeerId: b, gift: gift, text: "caption", includeUpgrade: upgrade, preview: preview, now: 1000)
}
assert(buyBear(bear) == .success && buyBear(bear) == .success)
assert(purchases.appearance(accountId: a).stars == 70)
let receivedBears = purchases.appearance(accountId: b).gifts
assert(receivedBears.count == 2 && receivedBears[0].identifier != receivedBears[1].identifier)
assert(receivedBears.allSatisfy { $0.counterpartyId == 10 && $0.purchaseStars == 15 && $0.purchaseBuyerId == 10 && $0.text == "caption" })
let sentBears = purchases.appearance(accountId: a).gifts
assert(sentBears.count == 2 && sentBears.allSatisfy { $0.direction == .sent && $0.counterpartyId == 20 })
assert(Set(sentBears.map { $0.identifier }) == Set(receivedBears.map { $0.identifier }))
if case let .message(messageId) = receivedBears[0].reference(accountId: b) {
    assert(purchases.localReference(messageId: messageId) == receivedBears[0].reference(accountId: b), "chat resolved the sender's history instead of the active owner")
}
var sold = bear; sold.soldOut = true
assert(buyBear(sold) == .unavailable)
let exhausted = StarGift.Gift(id: bear.id, title: bear.title, availability: .init(remains: 0, total: 100), releasedBy: bear.releasedBy)
assert(buyBear(exhausted) == .unavailable)
var locked = bear; locked.lockedUntilDate = 2000
assert(buyBear(locked) == .unavailable)
var auction = bear; auction.flags = .isAuction
assert(buyBear(auction) == .unavailable)
var limited = StarGift.Gift(id: 8, title: "Limited", availability: .init(remains: 2, total: 5), releasedBy: nil)
limited.perUserLimit = .init(total: 1, remains: 1)
assert(buyBear(limited) == .success && buyBear(limited) == .unavailable)
let before = purchases.appearance(accountId: a).stars
var expensive = bear; expensive.price = Int64.max
assert(buyBear(expensive) == .invalid)
expensive.price = 100
assert(buyBear(expensive) == .insufficientBalance && purchases.appearance(accountId: a).stars == before)
assert(buyBear(bear, upgrade: true, preview: .init(attributes: [.model(1)])) == .unavailable)
let previousUpgradeBalance = purchases.appearance(accountId: a).stars!
let preview = StarGiftUpgradePreview(attributes: [.model(1), .pattern(2), .backdrop(3)])
var nonUpgradeable = bear
nonUpgradeable.upgradeStars = nil
let priorCount = purchases.appearance(accountId: b).gifts.count
let priorHistory = purchases.appearance(accountId: a).starsHistory?.count
assert(buyBear(nonUpgradeable, upgrade: true, preview: preview) == .unavailable)
assert(purchases.appearance(accountId: a).stars == previousUpgradeBalance)
assert(purchases.appearance(accountId: a).starsHistory?.count == priorHistory)
assert(purchases.appearance(accountId: b).gifts.count == priorCount)
assert(buyBear(bear, upgrade: true, preview: preview) == .success)
if case let .unique(value) = purchases.appearance(accountId: b).gifts.last!.gift { assert(value.owner == .peerId(b) && value.giftId == bear.id) } else { assertionFailure("prepaid upgrade did not create NFT") }
assert(purchases.appearance(accountId: b).gifts.last?.purchaseStars == 40)
assert(purchases.appearance(accountId: a).stars == previousUpgradeBalance - 40)
assert(purchases.appearance(accountId: a).starsHistory?.last?.amount == -25)
assert(purchases.appearance(accountId: a).starsHistory?.last?.title == "Улучшение подарка")
let transferredPurchase = store.appearance(accountId: c).gifts.first { $0.isHistoryOnly != true }!
assert(transferredPurchase.purchaseStars == 50 && transferredPurchase.purchaseBuyerId == 30)
let hidden = receivedBears[0]
purchases.values["20"]?.gifts[0].savedToProfile = false
let viewerState = purchases.profileState(.init(), accountId: a, peerId: b, collectionId: nil)
let ownerState = purchases.profileState(.init(), accountId: b, peerId: b, collectionId: nil)
assert(!viewerState.gifts.contains { $0.reference == hidden.reference(accountId: b) })
assert(!viewerState.filteredGifts.contains { $0.reference == hidden.reference(accountId: b) })
assert(ownerState.gifts.contains { $0.reference == hidden.reference(accountId: b) }, "owner lost hidden gift")
let order = purchases.appearance(accountId: b).gifts.map { $0.identifier }
assert(purchases.moveGift(accountId: a, targetPeerId: b, identifier: order[1], offset: -1))
assert(purchases.appearance(accountId: b).gifts[0].identifier == order[1])
assert(!purchases.moveGift(accountId: a, targetPeerId: b, identifier: order[1], offset: -1))
assert(VisualGramLocalAppearance.nftSlugs(from: "https://t.me/nft/PlushPepe-1?x=1\nPlushPepe-2, PlushPepe-1") == ["PlushPepe-1", "PlushPepe-2"])
assert(VisualGramLocalAppearance.nftSlugs(from: "https://example.com/nft/PlushPepe-1") == nil)
assert(VisualGramLocalAppearance.nftSlugs(from: "PlushPepe-1 broken") == nil)
let savedPurchases = try JSONEncoder().encode(purchases.values)
purchases.values = try JSONDecoder().decode([String: VisualGramAppearance].self, from: savedPurchases)
assert(buyBear(limited) == .unavailable, "restart reset purchase limit")
let feeTest = VisualGramLocalAppearance()
feeTest.values["10"] = .init(enabled: true, gifts: [local], stars: 24)
let feeGiftReference = local.reference(accountId: a)
assert(!feeTest.transferLocalGift(accountId: a, reference: feeGiftReference, recipientPeerId: b, now: 500))
assert(feeTest.appearance(accountId: a).stars == 24 && feeTest.canManageLocalGift(accountId: a, reference: feeGiftReference))
assert(feeTest.appearance(accountId: a).starsHistory == nil)
feeTest.values["10"]?.stars = 25
assert(feeTest.transferLocalGift(accountId: a, reference: feeGiftReference, recipientPeerId: b, now: 501))
assert(feeTest.appearance(accountId: a).stars == 0 && feeTest.appearance(accountId: a).starsHistory?.last?.amount == -25)
assert(purchases.appearance(accountId: b).gifts[0].identifier == order[1])
print("PASS: ordinary purchases, duplicate copies, sold-out/auction/date/limit gates, prepaid upgrade, purchase chat metadata, atomic debits, hidden profiles, batch links, reorder and restart")
'''


REMOVAL_CHECKS = r'''
let cleanup = VisualGramLocalAppearance()
let worn = VisualGramGift(gift: .unique(unique(101, "Test-101")), counterpartyId: 20, date: 100, text: "")
let keep = VisualGramGift(gift: .unique(unique(102, "Test-102")), counterpartyId: 20, date: 100, text: "")
var oldHistory = worn
oldHistory.localIdentifier = "history-only-copy"
oldHistory.isHistoryOnly = true
cleanup.values["10"] = .init(enabled: true, gifts: [oldHistory, worn, keep], giftOrder: [worn.identifier, keep.identifier], gramCardGiftIds: [worn.identifier, keep.identifier], gramCardBackgroundId: worn.identifier, overridesEmojiStatus: true, emojiStatus: .init(content: .starGift(101, 1, "Test", "Test-101", 2, 0, 0, 0, 0)))
cleanup.values["20"] = .init(enabled: true, gifts: [keep])
cleanup.removeLocalGifts(accountId: a, identifiers: [oldHistory.identifier])
assert(cleanup.appearance(accountId: a).emojiStatus != nil, "deleting a history row removed the active NFT status")
cleanup.removeLocalGifts(accountId: a, identifiers: [worn.identifier])
let cleaned = cleanup.appearance(accountId: a)
assert(cleaned.emojiStatus == nil && cleaned.overridesEmojiStatus)
assert(cleaned.gifts.map { $0.identifier } == [keep.identifier])
assert(cleaned.giftOrder == [keep.identifier] && cleaned.gramCardGiftIds == [keep.identifier] && cleaned.gramCardBackgroundId == nil)
assert(cleanup.appearance(accountId: b).gifts.count == 1, "deletion leaked into another profile")
print("PASS: gift deletion clears worn status, card decorations and order; deleting history preserves an active status")
'''

SELLER_CHECKS = r'''
let overlap = VisualGramLocalAppearance()
var copyB = VisualGramGift(gift: .unique(unique(203, "Test-203", ownerId: b)), counterpartyId: nil, date: 100, text: "")
var copyC = VisualGramGift(gift: .unique(unique(203, "Test-203", ownerId: c)), counterpartyId: nil, date: 100, text: "")
copyB.resaleStars = 40; copyC.resaleStars = 60
overlap.values["10"] = .init(enabled: true, gifts: [], stars: 100)
overlap.values["20"] = .init(enabled: true, gifts: [copyB], stars: 5)
overlap.values["30"] = .init(enabled: true, gifts: [copyC], stars: 5)
assert(overlap.buyLocalGift(accountId: a, recipientPeerId: a, gift: unique(203, "Test-203"), price: 60, requireListing: true, now: 300) == .unavailable, "ambiguous seller was picked by dictionary order")
assert(overlap.appearance(accountId: a).stars == 100)
assert(overlap.buyLocalGift(accountId: a, recipientPeerId: a, gift: unique(203, "Test-203", ownerId: c), price: 60, requireListing: true, now: 301) == .success)
assert(overlap.appearance(accountId: a).stars == 40 && overlap.appearance(accountId: b).stars == 5 && overlap.appearance(accountId: c).stars == 65)
assert(overlap.appearance(accountId: b).gifts.contains { $0.isHistoryOnly != true }, "purchase consumed another profile's visual copy")
do {
    let copies = VisualGramLocalAppearance()
    copies.values["10"] = .init(enabled: true, gifts: [local, copyC], stars: 100)
    copies.values["20"] = .init(enabled: true, gifts: [copyB], stars: 5)
    copies.values["30"] = .init(enabled: true, stars: 100)
    let ids: Set<String> = [local.identifier, copyC.identifier]
    assert(!copies.transferSelectedNFTs(accountId:a, identifiers:ids, recipient:b, now:310))
    assert(!copies.transferLocalGift(accountId:a, reference:copyC.reference(accountId:a), recipientPeerId:b, now:311))
    assert(copies.buyLocalGift(accountId:c, recipientPeerId:b, gift:unique(203,"Test-203",ownerId:a), price:60, requireListing:true, now:312) == .unavailable)
    assert(copies.values["10"]?.gifts == [local,copyC] && copies.values["20"]?.gifts == [copyB])
    assert(copies.values["10"]?.stars == 100 && copies.values["30"]?.stars == 100 && copies.values["20"]?.stars == 5)
    assert(copies.values["10"]?.starsHistory == nil && copies.values["30"]?.starsHistory == nil)
    var duplicate = copyC
    duplicate.localIdentifier = local.identifier
    copies.values["10"]!.gifts = [local,duplicate]
    assert(copies.localGift(accountId:a, reference:ref) == nil)
    assert(!copies.transferLocalGift(accountId:a, reference:ref, recipientPeerId:c, now:313))
    assert(!copies.listLocalGift(accountId:a, reference:ref, price:70))
    assert(copies.values["10"]?.stars == 100 && copies.values["30"]?.gifts.isEmpty == true)
    print("PASS: duplicate recipient assets and ambiguous references cannot overwrite an NFT or debit Stars")
}
let offers = VisualGramLocalAppearance.uniqueMarketOffers([copyB.gift, copyC.gift, .unique(unique(204, "Test-204")), .generic(bear), .generic(bear)])
assert(offers.count == 4 && offers[0] == copyB.gift, "duplicate NFT identity leaked into the market grid or ordinary copies were merged")
print("PASS: overlapping visual NFT copies select the displayed seller and never a random profile")
'''



ONCHAIN_CHECKS = r'''

// Telegram 13.5 copied on-chain lots must retain collectible state while
// displaying only local ownership and local sale actions.
var importedSale = unique(900, "Onchain-900", ownerId: .init(999))
importedSale = .init(id: importedSale.id, giftId: importedSale.giftId, title: importedSale.title,
    number: importedSale.number, slug: importedSale.slug, owner: importedSale.owner,
    attributes: importedSale.attributes, availability: importedSale.availability,
    giftAddress: "onchain-address", resellAmounts: nil, resellForTonOnly: true,
    releasedBy: nil, valueAmount: nil, valueCurrency: nil, valueUsdAmount: nil,
    flags: [.isThemeAvailable, .isBurned, .isOnchainSale, .isFixedSale, .isMySale],
    themePeerId: nil, peerColor: nil, hostPeerId: nil, minOfferStars: 25,
    minOfferNanotons: 123000000, feeBps: 500, craftChancePermille: nil)
var copiedSale = VisualGramGift(gift: .unique(importedSale), counterpartyId: nil, date: 100, text: "")
copiedSale.resaleGrams = 420000000
if case let .unique(displayed) = copiedSale.displayGift(accountId: .init(10)) {
    assert(displayed.flags == [.isThemeAvailable, .isBurned], "copied sale leaked server market flags")
    assert(displayed.owner == .peerId(.init(10)) && displayed.giftAddress == nil)
    assert(displayed.minOfferNanotons == nil && displayed.feeBps == nil)
    assert(displayed.resellAmounts?.first?.amount.value == 420000000)
} else { assertionFailure("gift display changed type") }
if case let .unique(stored) = copiedSale.gift {
    assert(stored.minOfferNanotons == 123000000 && stored.feeBps == 500 && stored.flags.contains(.isOnchainSale), "display mutated the imported snapshot")
}

'''

if __name__ == '__main__':
    with tempfile.TemporaryDirectory(prefix='visualgram-trading-') as folder:
        swift, executable = Path(folder) / 'TradingTests.swift', Path(folder) / 'trading-tests'
        swift.write_text(source(), encoding='utf-8')
        subprocess.run(['xcrun', 'swiftc', str(swift), '-o', str(executable)], check=True)
        subprocess.run([str(executable)], check=True)
