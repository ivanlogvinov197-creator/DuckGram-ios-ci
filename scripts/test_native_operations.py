"""Actual central transactions + event journal + rollback with minimal engine fixtures."""
from pathlib import Path
import subprocess
import tempfile
import test_native_november as november
from test_native_account_sync import identity_source

def source():
    root=Path(__file__).resolve().parents[1]
    base=november.source().split(november.CHECKS)[0]
    base=base.replace('    var gifts: [VisualGramGift] = []', '    var gifts: [VisualGramGift] = []\n    var cloudGiftOutbox: [VisualGramGift]?')
    base=base.replace('public struct VisualGramAppearance: Codable {', 'public struct VisualGramAppearance: Codable {\n    var ghostMode: Bool?\n    var peerOverrides: [String: VisualGramAppearance]?')
    base=base.replace('public struct PeerEmojiStatus: Codable {','public struct PeerEmojiStatus: Codable, Equatable {').replace('public enum Content: Codable { case starGift','public enum Content: Codable, Equatable { case starGift')
    base=base.replace('public struct VisualGramAppearance: Codable {','public struct VisualGramAppearance: Codable, Equatable {')
    base=base.replace('    static func editGiftOperationNarrative(_ original: VisualGramGift, profile: Int64, counterparty: Int64?, date: Int32, text: String, values: inout [String: VisualGramAppearance]) {}\n','')
    actual=(root/'native/VisualGramLocalAppearance.swift').read_text(encoding='utf-8')
    cipher=(root/'native/VisualGramActivation.swift').read_text(encoding='utf-8')
    cipher=cipher[cipher.index('enum VisualGramAppearanceCipher'):cipher.index('private final class VisualGramActivationSessionDelegate')]
    base=base.replace('func isLocalAccount(_ id: Int64) -> Bool { false }', 'func isLocalAccount(_ id: Int64) -> Bool { id == 10 }')
    base='import CryptoKit\n'+identity_source()+cipher+base
    persistence=actual[actual.index('    private let readLock ='):actual.index('    public func canEditProfile(')]
    persistence+=actual[actual.index('    private func writeProtectedValues('):actual.index('    private func restoreProtectedValues(')]
    update=actual[actual.index('    @discardableResult\n    func updateValues('):actual.index('    public func reset(')]
    ownership=actual[actual.index('    private func canWriteProfiles('):actual.index('    public func update(accountId:')]
    old='    @discardableResult\n    func updateValues(recordOperations: Bool = true, _ change: (inout [String: VisualGramAppearance]) -> Void) -> Bool { let hook = beforeUpdate; beforeUpdate = nil; hook?(); change(&values); return true }'
    assert old in base
    base=base.replace(old,'''    private let lock = NSLock()
    private let defaults = UserDefaults(suiteName: UUID().uuidString)!
    private let vaultKey: Data? = Data(repeating: 7, count: 32)
    private var revisionValue: Int32 = 0
    private let revision = OperationTestPromise()
    private var cloudProfiles: [String: VisualGramAppearance] = [:]
    var cloudProfilePolicies: [String: Bool] = [:]
    private var cloudProfilePurges = Set<String>()
'''+persistence+ownership+update)
    old='    func update(accountId: EnginePeer.Id, targetPeerId: EnginePeer.Id? = nil, _ change: (inout VisualGramAppearance) -> Void) { let key = String((targetPeerId ?? accountId).toInt64()); var value = values[key] ?? VisualGramAppearance(); change(&value); values[key] = value }'
    actual_update=actual[actual.index('    public func update(accountId:'):actual.index('    @discardableResult\n    func updateValues(')]
    assert old in base;base=base.replace(old,actual_update)
    management=(root/'native/VisualGramGiftManagement.swift').read_text(encoding='utf-8')
    upgrade=management[management.index('    func upgradeLocalGift('):management.index('    static func makeUpgradedGift(')]
    journal=(root/'native/VisualGramGiftOperations.swift').read_text(encoding='utf-8')
    return base+'\npublic extension VisualGramLocalAppearance {\n'+upgrade+'\n}\n'+journal+CHECKS

CHECKS=r'''
final class OperationTestPromise { func set(_ value: Int32) {} }
enum Queue { struct Main { func async(_ f: () -> Void) { f() } }; static func mainQueue() -> Main { Main() } }
let a=EnginePeer.Id(10), b=EnginePeer.Id(20), c=EnginePeer.Id(30)
func nft(_ id: Int64, chance: Int32? = 500, grams: Int64? = nil) -> StarGift.UniqueGift {
    .init(id:id,giftId:42,title:"Cake",number:Int32(id),slug:"Cake-\(id)",owner:.peerId(a),attributes:[.model(1),.pattern(2),.backdrop(3)],availability:.init(issued:1,total:1000),giftAddress:nil,resellAmounts:grams.map { [CurrencyAmount(amount:.init(value:$0,nanos:0),currency:.ton)] },resellForTonOnly:false,releasedBy:nil,valueAmount:nil,valueCurrency:nil,valueUsdAmount:nil,flags:[],themePeerId:nil,peerColor:nil,hostPeerId:nil,minOfferStars:nil,craftChancePermille:chance)
}
func owned(_ store: VisualGramLocalAppearance,_ who: EnginePeer.Id) -> [VisualGramGift] { store.appearance(accountId:who).gifts.filter { $0.direction == .received && $0.isHistoryOnly != true } }
func operations(_ store: VisualGramLocalAppearance,_ who: EnginePeer.Id) -> [VisualGramGift] { VisualGramLocalAppearance.giftOperations(in:store.appearance(accountId:who)) }
func cancel(_ store: VisualGramLocalAppearance,_ who: EnginePeer.Id,_ op: VisualGramGift) -> VisualGramGiftUndoResult { store.cancelGiftOperation(accountId:a,targetPeerId:who,identifier:op.identifier) }
let attrs: [StarGift.UniqueGift.Attribute]=[.model("Craft",99,1,true),.pattern(2),.backdrop(3)]
let probabilities:[[Int32]]=[[90],[80,200],[70,190,460],[60,180,450,1000]]

// Real Telegram originals are read-only input. No Account, Payments or Network
// implementation exists in the fixture. Only the private store is writable.
do {
    typealias Original = ProfileGiftsContext.State.StarGift
    typealias Item = VisualGramCollectionImport.Item
    let store = VisualGramLocalAppearance()
    let heart = StarGift.generic(StarGift.Gift(id: 9, title:"Heart", availability:nil, releasedBy:nil))
    let first = Original(gift: heart, reference:.message(messageId:.init(peerId:c, namespace:0, id:42)), owner:a)
    let second = Original(gift: heart, reference:.message(messageId:.init(peerId:c, namespace:0, id:43)), owner:a)
    let unique = Original(gift:.unique(nft(101)), reference:.peer(peerId:a, id:8), owner:a, pinnedToTop:true)
    let server = ProfileGiftsContext.State(gifts:[first,second,unique], filteredGifts:[first,second,unique], count:3)
    func snapshot(_ entry: Original) -> Item {
        var item = Item(gift:entry.gift,date:entry.date,sourceKey:"test")
        item.ownedKey = VisualGramLocalAppearance.telegramGiftKey(entry, owner:a)
        return item
    }
    func apply(_ items: [Item], _ action: VisualGramLocalAppearance.TelegramGiftAction) -> Bool {
        store.applyTelegramGifts(accountId:a,items:items,action:action,now:555)
    }
    func visible(_ viewer: EnginePeer.Id = a) -> ProfileGiftsContext.State {
        store.profileState(server,accountId:viewer,peerId:a,collectionId:nil)
    }
    let one = snapshot(first), two = snapshot(second), nftItem = snapshot(unique)
    assert(one.ownedKey != two.ownedKey)
    let local = VisualGramGift(gift:heart,counterpartyId:nil,date:1,text:"")
    assert(snapshot(local.profileGift(accountId:a,sender:nil)).ownedKey == nil)
    assert(snapshot(Original(gift:heart,reference:nil,owner:a)).ownedKey == nil)
    assert(!apply([one,one],.hide))
    assert(!store.applyTelegramGifts(accountId:b,items:[one],action:.hide,now:123))
    assert(!apply([Item(gift:heart,date:0,sourceKey:"fake")],.hide))
    assert(apply([one],.hide) && !apply([one,two],.hide))
    assert(visible().count == 2 && visible().filteredGifts.contains { $0.reference == second.reference })
    assert(visible(b).count == 3 && server.gifts.count == 3 && server.gifts.last?.pinnedToTop == true)
    assert(operations(store,a).isEmpty && owned(store,a).isEmpty)
    assert(apply([one],.restore) && visible().count == 3)
    assert(!apply([two],.transferCopy(a)) && !apply([one],.transferCopy(.init(-5))))
    assert(apply([one,two,nftItem],.transferCopy(b)))
    assert(!apply([one],.transferCopy(c)) && visible().count == 0 && visible().gifts.isEmpty)
    assert(owned(store,b).count == 3 && Set(owned(store,b).map { $0.identifier }).count == 3)
    assert(owned(store,b).allSatisfy { $0.text.isEmpty && $0.counterpartyId == 10 && VisualGramLocalAppearance.isLocalReference($0.reference(accountId:b)) })
    if case let .unique(copy) = owned(store,b).last!.gift {
        assert(copy.owner == .peerId(b) && copy.resellAmounts == nil && copy.giftAddress == nil)
    } else { preconditionFailure() }
    assert(operations(store,a).count == 1 && operations(store,a).first?.operationKind == .transfer)
    assert(store.values["10"]?.stars == nil && store.values["10"]?.starsHistory == nil)
    let saved = try JSONDecoder().decode([String:VisualGramAppearance].self,from:JSONEncoder().encode(store.values))
    assert(saved["10"]?.hiddenTelegramGifts?.count == 3 && saved["20"]?.hiddenTelegramGifts == nil)
    assert(apply([one,nftItem],.restore) && !apply([one,nftItem],.transferCopy(b)) && visible().count == 2)
    assert(apply([one],.hide))
    assert(cancel(store,a,operations(store,a)[0]) == .success)
    assert(owned(store,b).isEmpty && visible().count == 2 && apply([one],.restore) && visible().count == 3)
    print("PASS Telegram originals: private hide/restore, duplicate hearts, NFT copy, atomic rollback, no payment, ownership and persistence")
}

// 5k imported gifts and a single change must create exactly one real event.
do {
    var profile = VisualGramAppearance()
    profile.enabled = true
    profile.giftOperationHistory = []
    profile.gifts = (1...5000).map { i in
        VisualGramGift(gift: .unique(nft(Int64(i))), counterpartyId: nil, date: 1, text: "")
    }
    let before = ["10": profile, "20": profile]
    var next = before
    let added = VisualGramGift(gift: .unique(nft(6000)), counterpartyId: nil, date: 2, text: "")
    next["10"]?.gifts.append(added)
    let started = ProcessInfo.processInfo.systemUptime
    VisualGramLocalAppearance.recordGiftOperations(previous: before, values: &next, now: 2)
    print("METRIC journal 5000+1 ms", (ProcessInfo.processInfo.systemUptime - started) * 1000)
    assert(next["10"]?.giftOperationHistory?.count == 1 && next["20"] == before["20"])
    assert(next["10"]?.gifts.last?.lifecycleEventId != nil)
}

// Craft -> transfer stays a transfer in both histories; undo child then parent restores exact inputs.
let s=VisualGramLocalAppearance()
let one=VisualGramGift(gift:.unique(nft(1)),counterpartyId:nil,date:1,text:"one")
let two=VisualGramGift(gift:.unique(nft(2)),counterpartyId:nil,date:2,text:"two")
do {
    let batch = VisualGramLocalAppearance()
    let ids: Set<String> = [one.identifier, two.identifier]
    batch.values["10"] = .init(enabled: true, gifts: [one, two], stars: 49)
    assert(!batch.transferSelectedNFTs(accountId: a, identifiers: ids, recipient: b, now: 50))
    batch.values["10"]?.stars = 100
    assert(!batch.transferSelectedNFTs(accountId: a, identifiers: ids, recipient: a, now: 50))
    assert(!batch.transferSelectedNFTs(accountId: a, identifiers: ids.union(["gone"]), recipient: b, now: 50))
    assert(!batch.deleteSelectedGifts(targetPeerId: a, identifiers: ids.union(["gone"])))
    assert(owned(batch,a).count == 2 && batch.values["10"]?.stars == 100)
    assert(batch.transferSelectedNFTs(accountId: a, identifiers: ids, recipient: b, now: 51))
    assert(owned(batch,a).isEmpty && owned(batch,b).count == 2 && batch.values["10"]?.stars == 50)
    let event = operations(batch,a).first { $0.operationKind == .transfer }!
    assert(event.operationInputs?.count == 2)
    assert(cancel(batch,a,event) == .success)
    assert(owned(batch,a).count == 2 && owned(batch,b).isEmpty && batch.values["10"]?.stars == 100)
    assert(batch.deleteSelectedGifts(targetPeerId: a, identifiers: ids))
    assert(owned(batch,a).isEmpty)
    print("PASS selection: stale, insufficient funds, transfer, single undo and batch delete")
}
s.values["10"] = .init(enabled:true,gifts:[one,two],stars:100)
s.values["10"]?.giftOrder=[two.identifier,one.identifier]
s.values["10"]?.gramCardGiftIds=[one.identifier];s.values["10"]?.gramCardBackgroundId=one.identifier
s.values["10"]?.gramCardPlacements=[one.identifier:.init(x:20,y:30)]
s.values["10"]?.overridesEmojiStatus=true;s.values["10"]?.emojiStatus = .init(content:.starGift(1,1,"Cake","Cake-1",1,0,0,0,0))
if case .success = s.craftLocalGifts(accountId:a,references:[one.reference(accountId:a),two.reference(accountId:a)],attributes:attrs,attributePermilles:probabilities,now:100,random:{$0.lowerBound}) {} else { assertionFailure("craft failed") }
let craft=operations(s,a).first { $0.operationEventId != nil && $0.operationKind == .craft }!
assert(craft.operationInputs?.count==2 && craft.operationSucceeded==true && craft.operationResult != nil)
let crafted=owned(s,a).first!
assert(s.transferLocalGift(accountId:a,reference:crafted.reference(accountId:a),recipientPeerId:b,now:200))
let send=operations(s,a).first { $0.operationKind == .transfer }!
assert(send.operationSenderId==10 && send.operationRecipientId==20)
assert(operations(s,b).contains { $0.operationEventId==send.operationEventId && $0.direction == .received })
if case .dependentOperation = cancel(s,a,craft) {} else { assertionFailure("dependent craft undo allowed") }
assert(owned(s,b).count==1 && s.appearance(accountId:a).stars==75)
if case .success = cancel(s,b,operations(s,b).first { $0.operationEventId==send.operationEventId }!) {} else { assertionFailure("receiver undo") }
assert(owned(s,b).isEmpty && owned(s,a).count==1 && s.appearance(accountId:a).stars==100)
assert(!operations(s,a).contains { $0.operationEventId==send.operationEventId })
if case .success = cancel(s,a,craft) {} else { assertionFailure("craft undo after transfer undo") }
assert(Set(owned(s,a).map { $0.identifier })==Set([one.identifier,two.identifier]))
assert(s.appearance(accountId:a).giftOrder==[two.identifier,one.identifier])
assert(s.appearance(accountId:a).gramCardGiftIds==[one.identifier] && s.appearance(accountId:a).gramCardBackgroundId==one.identifier)
assert(s.appearance(accountId:a).emojiStatus != nil)
if case .notFound = cancel(s,a,craft) {} else { assertionFailure("double rollback") }

// Failure consumes all inputs and can restore them; no invented result.
let failure=VisualGramLocalAppearance();failure.values["10"] = .init(enabled:true,gifts:[one,two],stars:100)
if case .failure(.craftFailed) = failure.craftLocalGifts(accountId:a,references:[one.reference(accountId:a)],attributes:attrs,attributePermilles:probabilities,now:300,random:{$0.upperBound-1}) {} else { assertionFailure("failure case") }
let failed=operations(failure,a).first { $0.operationKind == .craft && $0.operationEventId != nil }!
assert(failed.operationSucceeded==false && failed.operationResult==nil && failed.operationInputs?.count==1)
if case .success = cancel(failure,a,failed) {} else { assertionFailure("failed craft rollback") }
assert(owned(failure,a).count==2)

// Real upgrade keeps its instance ID, but now has a separate event and a reversible generic input.
let upgrade=VisualGramLocalAppearance()
let ordinary=VisualGramGift(gift:.generic(.init(id:42,title:"Cake",availability:nil,releasedBy:nil)),counterpartyId:20,date:50,text:"caption")
upgrade.values["10"] = .init(enabled:true,gifts:[ordinary],stars:100)
upgrade.values["10"]?.giftOrder=[ordinary.identifier]
assert(upgrade.upgradeLocalGift(accountId:a,reference:ordinary.reference(accountId:a),preview:.init(attributes:[.model(1),.pattern(2),.backdrop(3)]),keepOriginalInfo:true,template:nft(42)) != nil)
assert(upgrade.appearance(accountId:a).stars==75 && upgrade.appearance(accountId:a).starsHistory?.last?.amount == -25)
let upgraded=operations(upgrade,a).first { $0.operationKind == .upgrade }!
assert(upgraded.operationInputs?.count==1 && upgraded.operationResult != nil && upgraded.date != ordinary.date)
let upgradeReload=VisualGramLocalAppearance();upgradeReload.values=try! JSONDecoder().decode([String:VisualGramAppearance].self,from:JSONEncoder().encode(upgrade.values))
assert(operations(upgradeReload,a).contains { $0.operationKind == .upgrade }, "upgrade kind lost after restart")
if case .success = cancel(upgrade,a,upgraded) {} else { assertionFailure("upgrade rollback") }
assert(owned(upgrade,a).first?.gift==ordinary.gift && owned(upgrade,a).first?.text=="caption")
assert(upgrade.appearance(accountId:a).stars==100 && upgrade.appearance(accountId:a).starsHistory?.isEmpty != false)
assert(upgrade.appearance(accountId:a).giftOrder==[ordinary.identifier], "upgrade rollback lost unchanged custom order")

// Sending a crafted asset by import is a delivery, never a new craft. Mirrored operation cancellation removes both chat records.
let imported=VisualGramLocalAppearance();var outgoing=one;outgoing.localIdentifier="sent-copy";outgoing.direction = .sent;outgoing.counterpartyId=20;outgoing.isCrafted=true
imported.addGift(accountId:a,targetPeerId:a,gift:outgoing)
let sent=operations(imported,a).first { $0.operationEventId != nil }!
assert(sent.operationKind == .sent && operations(imported,b).first?.operationKind == .received)
if case .success = cancel(imported,a,sent) {} else { assertionFailure("send rollback") }
assert(imported.appearance(accountId:a).gifts.isEmpty && imported.appearance(accountId:b).gifts.isEmpty)

// Batch gifts undo independently and preserve unrelated later gifts/profile changes.
let batch=VisualGramLocalAppearance()
batch.addGifts(accountId:a,targetPeerId:a,gifts:[one,two])
let firstReceive=operations(batch,a).first { $0.operationSourceId==one.identifier }!
batch.update(accountId:a) { $0.premium=true }
if case .success = cancel(batch,a,firstReceive) {} else { assertionFailure("batch cancellation") }
assert(owned(batch,a).map { $0.identifier }==[two.identifier] && batch.appearance(accountId:a).premium)

// Purchase undo restores both owners, refunds fee/currency, removes only the transaction's ledger entries.
let shop=VisualGramLocalAppearance();var listing=one;listing.resaleStars=40
shop.values["10"] = .init(enabled:true,gifts:[],stars:200)
shop.values["20"] = .init(enabled:true,gifts:[listing],stars:20)
assert(shop.buyLocalGift(accountId:a,recipientPeerId:a,gift:nft(1),price:40,requireListing:true,now:400) == .success)
let purchase=operations(shop,a).first { $0.operationEventId != nil && $0.operationKind == .purchase }!
shop.update(accountId:a) { $0.stars=($0.stars ?? 0)+10 }
if case .success = cancel(shop,a,purchase) {} else { assertionFailure("purchase rollback") }
assert(shop.appearance(accountId:a).stars==210 && shop.appearance(accountId:b).stars==20)
assert(owned(shop,a).isEmpty && owned(shop,b).first?.identifier==one.identifier)
assert(shop.appearance(accountId:a).starsHistory?.isEmpty != false)

// A refund cannot remove money already spent by a seller, and failure changes no other participant.
let conflict=VisualGramLocalAppearance();var sale=one;sale.resaleStars=40
conflict.values["10"] = .init(enabled:true,gifts:[],stars:200)
conflict.values["20"] = .init(enabled:true,gifts:[sale],stars:20)
assert(conflict.buyLocalGift(accountId:a,recipientPeerId:a,gift:nft(1),price:40,requireListing:true,now:401) == .success)
let conflicted=operations(conflict,a).first { $0.operationEventId != nil }!
conflict.update(accountId:b) { $0.stars=0 }
if case .balanceChanged = cancel(conflict,a,conflicted) {} else { assertionFailure("negative seller balance") }
assert(conflict.appearance(accountId:a).stars==160 && owned(conflict,a).count==1)

// GRAM purchases/refunds leave Stars unchanged.
let grams=VisualGramLocalAppearance();let gramAsset=nft(5,grams:1_000_000_000)
var gramListing=VisualGramGift(gift:.unique(gramAsset),counterpartyId:nil,date:1,text:"");gramListing.resaleGrams=1_000_000_000
var gramBuyer=VisualGramAppearance(enabled:true,gifts:[],stars:100);gramBuyer.grams=3_000_000_000
gramBuyer.gramHistory=[];grams.values["10"]=gramBuyer
var gramSeller=VisualGramAppearance(enabled:true,gifts:[gramListing],stars:20);gramSeller.grams=0;grams.values["20"]=gramSeller
assert(grams.buyLocalGiftWithGrams(accountId:a,recipientPeerId:a,gift:gramAsset,price:1_000_000_000,requireListing:true,now:500) == .success)
let gramPurchase=operations(grams,a).first { $0.operationEventId != nil }!
if case .success = cancel(grams,a,gramPurchase) {} else { assertionFailure("GRAM rollback") }
assert(grams.appearance(accountId:a).grams==3_000_000_000 && grams.appearance(accountId:b).grams==0 && grams.appearance(accountId:a).stars==100)

// Ordinary gift purchase rolls back the count, payment and both chat copies.
let ordinaryShop=VisualGramLocalAppearance();ordinaryShop.values["10"] = .init(enabled:true,gifts:[],stars:100)
let bear=StarGift.Gift(id:42,title:"Bear",availability:nil,releasedBy:nil)
assert(ordinaryShop.buyLocalOrdinaryGift(accountId:a,recipientPeerId:b,gift:bear,text:"hello",includeUpgrade:false,preview:nil,now:600) == .success)
let bearPurchase=operations(ordinaryShop,a).first { $0.operationEventId != nil }!
if case .success = cancel(ordinaryShop,a,bearPurchase) {} else { assertionFailure("ordinary purchase rollback") }
assert(ordinaryShop.appearance(accountId:a).stars==100 && (ordinaryShop.appearance(accountId:a).giftPurchaseCounts?["42"] ?? 0)==0)
assert(owned(ordinaryShop,b).isEmpty && ordinaryShop.appearance(accountId:a).gifts.isEmpty)

// Editing receipt parties/date/caption keeps the event reversible and mirrors in sync.
let edited=VisualGramLocalAppearance();var editable=one;editable.localIdentifier="editable";editable.direction = .sent;editable.counterpartyId=20
edited.addGift(accountId:a,targetPeerId:a,gift:editable)
let incomingEvent=operations(edited,b).first { $0.operationEventId != nil }!
assert(edited.editGiftDetails(accountId:a,targetPeerId:b,identifier:incomingEvent.identifier,history:true,counterpartyId:30,date:888,text:"new caption"))
assert(operations(edited,c).first?.operationSenderId==30 && operations(edited,b).first?.operationRecipientId==20)
let editedEvent=operations(edited,b).first { $0.operationEventId==incomingEvent.operationEventId }!
if case .success = cancel(edited,b,editedEvent) {} else { assertionFailure("edited event rollback") }
assert(edited.appearance(accountId:b).gifts.isEmpty && edited.appearance(accountId:c).gifts.isEmpty)

// Legacy classification is repaired, but missing old undo data is never fabricated.
var legacy=VisualGramLocalAppearance.operationSnapshot(outgoing,kind:.craft)
legacy.operationEventId=nil
let old=VisualGramLocalAppearance();old.values["10"] = .init(enabled:true,gifts:[],stars:10)
old.values["10"]?.giftOperationHistory=[legacy]
assert(operations(old,a).first?.operationKind != .craft)
if case .legacyUnavailable = cancel(old,a,legacy) {} else { assertionFailure("legacy undo fabricated") }

// Journal/undo survive JSON persistence, cosmetic edits and activation gating.
let persisted=VisualGramLocalAppearance();persisted.addGift(accountId:a,targetPeerId:a,gift:one)
let record=operations(persisted,a).first { $0.operationEventId != nil }!
let restored=VisualGramLocalAppearance();restored.values=try! JSONDecoder().decode([String:VisualGramAppearance].self,from:JSONEncoder().encode(persisted.values))
restored.update(accountId:a) { $0.gifts[0].pinnedToTop=true; $0.gifts[0].text="edited" }
VisualGramActivation.shared.hasAccess=false
_ = cancel(restored,a,record);assert(restored.values["10"]?.gifts.count==1)
VisualGramActivation.shared.hasAccess=true
if case .success = cancel(restored,a,record) {} else { assertionFailure("persisted cancellation") }
assert(owned(restored,a).isEmpty)
// A staged edit is not a successful write when profile ownership rejects it.
do {
    let protected = VisualGramLocalAppearance()
    assert(protected.topUpLocalGrams(accountId:b, amount:10, now:123))
    let before = protected.values
    let id = before["20"]!.gramHistory![0].id
    protected.cloudProfilePolicies["20"] = true
    assert(!protected.topUpLocalGrams(accountId:b, amount:1, now:124))
    assert(!protected.saveBalanceHistoryOrder(target:b, currency:.grams, ids:[id]))
    assert(!protected.deleteBalanceHistoryEntry(target:b, currency:.grams, id:id))
    let edit = VisualGramGift.StarsTransaction.HistoryEdit(amount:20,date:125,comment:"changed")
    assert(!protected.editBalanceHistoryEntry(target:b, currency:.grams, id:id, edit:edit))
    assert(protected.values == before)
    print("PASS protected wallet: rejected top-up, reorder, edit and deletion do not report success")
}
// Production central writes must send to an owner-controlled profile without changing it.
VisualGramCloudSync.shared.enabled=true
do {
    let sender = VisualGramLocalAppearance()
    sender.cloudProfilePolicies["20"] = true
    sender.values["10"] = .init(enabled:true,gifts:[one,two],stars:100)
    assert(sender.transferSelectedNFTs(accountId:a,identifiers:[one.identifier,two.identifier],recipient:b,now:899))
    assert(sender.values["20"] == nil && sender.values["10"]?.cloudGiftOutbox?.count == 2)
    let event = operations(sender,a).first { $0.operationKind == .transfer }!
    assert(event.operationInputs?.count == 2 && cancel(sender,a,event) == .success)
    assert(sender.values["10"]?.cloudGiftOutbox?.isEmpty == true && owned(sender,a).count == 2)
    assert(sender.values["20"] == nil)
    print("PASS signed-in remote recipient: no profile overwrite, two deliveries and queue rollback")
}
do {
    let sender = VisualGramLocalAppearance()
    sender.cloudProfilePolicies["20"] = true
    let original = ProfileGiftsContext.State.StarGift(gift:.generic(bear),reference:.message(messageId:.init(peerId:b,namespace:0,id:50)),owner:a)
    var copy = VisualGramCollectionImport.Item(gift:original.gift,date:1,sourceKey:"1")
    copy.ownedKey = VisualGramLocalAppearance.telegramGiftKey(original,owner:a)
    VisualGramActivation.shared.hasAccess = false
    assert(!sender.applyTelegramGifts(accountId:a,items:[copy],action:.transferCopy(b),now:850))
    assert(sender.values.isEmpty)
    VisualGramActivation.shared.hasAccess = true
    assert(sender.applyTelegramGifts(accountId:a,items:[copy],action:.transferCopy(b),now:851))
    let cold = VisualGramLocalAppearance()
    cold.cloudProfilePolicies["20"] = true
    cold.values = try JSONDecoder().decode([String:VisualGramAppearance].self,from:JSONEncoder().encode(sender.values))
    assert(!cold.applyTelegramGifts(accountId:a,items:[copy],action:.transferCopy(b),now:852))
    assert(cold.values["20"] == nil && cold.values["10"]?.cloudGiftOutbox?.count == 1)
    let outgoing = cold.values["10"]!.cloudGiftOutbox![0]
    assert(UUID(uuidString: outgoing.identifier) != nil && outgoing.collectionSourceKey == nil && outgoing.text.isEmpty)
    assert(VisualGramLocalAppearance.isLocalReference(outgoing.reference(accountId:a)))
    assert(operations(cold,a).count == 1 && cancel(cold,a,operations(cold,a)[0]) == .success)
    assert(cold.values["20"] == nil && cold.values["10"]?.hiddenTelegramGifts == nil)
    assert(cold.values["10"]?.cloudGiftOutbox?.isEmpty == true)
    print("PASS remote Telegram copy: access failure, private queue, no duplicate on restart, undo before delivery")
}
let remoteOwner=VisualGramLocalAppearance();remoteOwner.cloudProfilePolicies["20"]=true
remoteOwner.values["10"] = .init(enabled:true,gifts:[one],stars:100)
assert(remoteOwner.transferLocalGift(accountId:a,reference:one.reference(accountId:a),recipientPeerId:b,now:900))
assert(remoteOwner.values["20"]==nil,"Transfer journal recreated the protected recipient")
assert(remoteOwner.values["10"]?.cloudGiftOutbox?.count==1)
assert(operations(remoteOwner,a).first {$0.operationEventId != nil}?.operationKind == .transfer)
let remoteOrdinary=VisualGramLocalAppearance();remoteOrdinary.cloudProfilePolicies["20"]=true
remoteOrdinary.values["10"] = .init(enabled:true,gifts:[],stars:100)
assert(remoteOrdinary.buyLocalOrdinaryGift(accountId:a,recipientPeerId:b,gift:bear,text:"hi",includeUpgrade:false,preview:nil,now:901) == .success)
assert(remoteOrdinary.values["20"]==nil && remoteOrdinary.values["10"]?.cloudGiftOutbox?.count==1)
assert(operations(remoteOrdinary,a).first {$0.operationEventId != nil}?.operationKind == .purchase)
let batchOwner=VisualGramLocalAppearance();batchOwner.cloudProfilePolicies["20"]=true
let batchGifts=[one,two].map { item -> VisualGramGift in
    var next=item;next.direction = .sent;next.counterpartyId=20;return next
}
assert(batchOwner.addGifts(accountId:a,targetPeerId:a,gifts:batchGifts))
assert(batchOwner.values["20"]==nil && batchOwner.values["10"]?.cloudGiftOutbox?.count==2)
assert(operations(batchOwner,a).filter{$0.operationKind == .sent && $0.operationEventId != nil}.count==2)
let resale=VisualGramLocalAppearance();resale.cloudProfilePolicies["30"]=true
var fromCloud=listing;fromCloud.localIdentifier=String(repeating:"b",count:64)
resale.values["10"] = .init(enabled:true,gifts:[],stars:200)
resale.values["20"] = .init(enabled:true,gifts:[fromCloud],stars:20)
assert(resale.buyLocalGift(accountId:a,recipientPeerId:c,gift:nft(1),price:40,requireListing:true,now:903) == .success)
assert(resale.values["30"]==nil && resale.values["20"]?.cloudGiftOutbox?.isEmpty != false)
let purchaseQueue=resale.values["10"]!.cloudGiftOutbox!
assert(purchaseQueue.count==1 && UUID(uuidString:purchaseQueue[0].identifier) != nil && purchaseQueue[0].counterpartyId==30)
let gramShop=VisualGramLocalAppearance();gramShop.values["10"]=gramBuyer;gramShop.values["20"]=gramSeller
assert(gramShop.buyLocalGiftWithGrams(accountId:a,recipientPeerId:c,gift:gramAsset,price:1_000_000_000,requireListing:true,now:904) == .success)
assert(gramShop.values["20"]?.cloudGiftOutbox?.isEmpty != false && gramShop.values["10"]?.cloudGiftOutbox?.count==1)
assert(owned(gramShop,c).first?.cloudMirrorId == gramShop.values["10"]?.cloudGiftOutbox?.first?.identifier)
let premiumBefore=remoteOrdinary.values
assert(remoteOrdinary.buyLocalPremiumGift(accountId:a,recipientPeerId:b,months:3,price:1,text:"",entities:[],now:905) == .invalid)
assert(remoteOrdinary.values==premiumBefore,"Rejected Premium edit charged the buyer")
VisualGramActivation.shared.hasAccess=false
let beforeBlocked=remoteOrdinary.values
assert(remoteOrdinary.buyLocalOrdinaryGift(accountId:a,recipientPeerId:b,gift:bear,text:"blocked",includeUpgrade:false,preview:nil,now:902) == .invalid)
assert(remoteOrdinary.values==beforeBlocked,"Failed write modified the sender")
VisualGramActivation.shared.hasAccess=true
VisualGramCloudSync.shared.enabled=false
print("PASS: event kind vs provenance; participants; success/failure craft inputs/results; real upgrade rollback; mirrored sends; dependent and double undo; batch isolation; purchase refunds; legacy safety; persistence and activation guards")
'''

if __name__=='__main__':
    with tempfile.TemporaryDirectory(prefix='visualgram-operations-') as folder:
        path=Path(folder)/'Operations.swift';path.write_text(source(),encoding='utf-8')
        executable=Path(folder)/'operations'
        subprocess.run(['xcrun','swiftc',str(path),'-o',str(executable)],check=True)
        subprocess.run([str(executable)],check=True)
