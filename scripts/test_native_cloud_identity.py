"""Exercise production cloud callbacks with actual upstream Postbox PeerId encoding."""
from pathlib import Path
import subprocess,sys,tempfile
from test_native_account_sync import identity_source
ROOT=Path(__file__).resolve().parents[1]

def source(upstream):
    peer=(Path(upstream)/'submodules/Postbox/Sources/Peer.swift').read_text(encoding='utf-8')
    peer=peer[peer.index('public struct PeerId:'):peer.index('public protocol Peer:')]
    # Omit only the two unrelated buffer I/O methods, retaining the actual ID codec.
    a=peer.index('    public static func encodeArrayToBuffer(');b=peer.index('    public var description:',a);peer=peer[:a]+peer[b:]
    a=peer.index('    public func encodeToBuffer(');b=peer.index('    public static func <',a);peer=peer[:a]+peer[b:]
    native=(ROOT/'native/VisualGramLocalAppearance.swift').read_text(encoding='utf-8')
    cloud=(ROOT/'native/VisualGramCloudSync.swift').read_text(encoding='utf-8')
    merge=cloud[cloud.index('enum VisualGramCloudMerge {'):cloud.index('public final class VisualGramCloudSync {')]
    markers=[('export','        VisualGramCloudSync.shared.configure(export: { [weak self] account in\n','        }, install:', '(Int64) -> Data?'),
             ('install','        }, install: { [weak self] account, remote, expected, ticket in\n','        }, publish:', '(Int64, Data, Data, Progress) -> Bool'),
             ('receive','        }, receive: { [weak self] account, deliveries in\n','        }, installPublic:', '(Int64, [[String: Any]]) -> [String]?'),
             ('installPublic','        }, installPublic: { [weak self] account, profiles in\n','        }, giftPending:', '(Int64, [String: Any]) -> Void'),
             ('giftPending','        }, giftPending: { [weak self] account, recipient, id in\n','        }, sent:', '(Int64, Int64, String) -> Bool?'),
             ('sent','        }, sent: { [weak self] account, id in\n','        })', '(Int64, String) -> Void')]
    management=(ROOT/'native/VisualGramGiftManagement.swift').read_text(encoding='utf-8')
    callbacks=[management[management.index('    static func readPublicGiftOrder('):management.index('    private static func pinKey(')]]
    params={'export':'account','install':'account, remote, expected, ticket','receive':'account, deliveries','installPublic':'account, profiles','giftPending':'account, recipient, id','sent':'account, id'}
    for name,start,end,kind in markers:
        a=native.index(start)+len(start);b=native.index(end,a)
        callbacks.append('    lazy var '+name+': '+kind+' = { [weak self] '+params[name]+' in\n'+native[a:b]+'    }\n')
    read=native[native.index('    public func appearance('):native.index('    public func update(accountId:')]
    return 'import Foundation\n'+peer+identity_source()+merge+HARNESS+'\n'.join(callbacks)+read+'}\n'+CHECKS

HARNESS=r"""
public enum EnginePeer { public typealias Id = PeerId }
public struct VisualGramGift: Codable, Equatable {
    enum Direction: String, Codable { case received, sent }
    var direction: Direction = .received
    var counterpartyId: Int64?
    var localIdentifier: String?
    var cloudMirrorId: String?
    var tonOwnerAddress: String?
    var lifecycleEventId: String?
    var operationEventId: String?
    var operationEventKind: String?
    var operationSenderId: Int64?
    var date: Int32 = 0
    var text = ""
    var isHistoryOnly: Bool?
    var savedToProfile: Bool?
    var identifier: String { localIdentifier ?? "fixture" }
    var assetIdentifier: String { "fixture-asset" }
}
public struct VisualGramAppearance: Codable, Equatable {
    var enabled = false
    var premium = false
    var demoMessageStars: Int64?
    var hideProfileGramCard: Bool?
    var gifts: [VisualGramGift] = []
    var giftOrder: [String]?
    var giftPinOrder: [String]?
    var cloudGiftOutbox: [VisualGramGift]?
    var cloudDeliveryIds: [String]?
    var giftOperationHistory: [VisualGramGift]?
    struct Scheduled: Codable, Equatable { let targetPeerId: Int64 }
    var scheduledGifts: [Scheduled]?
}
final class VisualGramActivation {
    static let shared = VisualGramActivation()
    func authorizesAppearance() -> Bool { true }
}
final class VisualGramCloudSync {
    static let shared = VisualGramCloudSync()
    var enabled = true
    var localAccounts = Set<Int64>()
    func isLocalAccount(_ id: Int64) -> Bool { localAccounts.contains(id) }
    var observed: [(Int64,Int64)] = []
    var queued: [(Int64,Int64,String)] = []
    func observeProfile(accountId: Int64, peerId: Int64) { observed.append((accountId,peerId)) }
    func queueGift(accountId: Int64, recipient: Int64, id: String, gift: [String:Any]) { queued.append((accountId,recipient,id)) }
}
struct TestRevision { func set(_ value: Int32) {} }
enum Queue {
    case main
    static func mainQueue() -> Queue { .main }
    func async(_ action: () -> Void) { action() }
}
final class TestStore {
    let lock = NSLock()
    var values: [String:VisualGramAppearance] = [:]
    var cloudProfiles: [String:VisualGramAppearance] = [:]
    var cloudProfileTimes: [String:TimeInterval] = [:]
    var cloudProfilePolicies: [String: Bool] = [:]
    var cloudProfilePurges = Set<String>()
    var cloudProfileVersions: [String: Int64] = [:]
    var revisionValue: Int32 = 0
    let revision = TestRevision()
    var vaultKey: Data? = Data([1])
    var allowWrite = true
    var deliveryAccount: Int64?
    func writeProtectedValues(_ candidate: [String:VisualGramAppearance]) -> Bool { allowWrite }
    func cloudDeliveryObject(_ gift: VisualGramGift, account: Int64) -> [String:Any]? {
        deliveryAccount=account
        return ["gift":[:],"direction":"sent","date":gift.date,"text":gift.text,"counterpartyId":gift.counterpartyId ?? 0]
    }
    @discardableResult
    func updateValues(recordOperations: Bool, _ change: (inout [String:VisualGramAppearance]) -> Void) -> Bool {
        guard allowWrite else {return false}
        var candidate=values;change(&candidate);guard canWriteProfiles(previous: values, candidate: &candidate) else {return false};values=candidate;return true
    }
"""
CHECKS=r"""
func user(_ id: Int64) -> PeerId { PeerId(namespace: ._internalFromInt32Value(0),id: ._internalFromInt64Value(id)) }
let rawIds: [Int64] = [1,2100000001,4294967295,4294967296,6300000321,7500000123,(1 << 40)+17,(1 << 52)-1]
for raw in rawIds {
    let local=user(raw)
    assert(VisualGramCloudIdentity.accountId(localPeerId:local.toInt64())==raw)
    assert(VisualGramCloudIdentity.localPeerId(accountId:raw)==local.toInt64())
    assert(PeerId(VisualGramCloudIdentity.localPeerId(accountId:raw)!)==local)
    for ns in Int32(1)...Int32(7) {
        // SecretChat namespace uses signed Int32 IDs; a positive UInt32.max
        // is not a valid round-tripping PeerId in that namespace.
        let namespaceId: Int64 = ns == 3 ? 17 : raw
        let other=PeerId(namespace: ._internalFromInt32Value(ns),id: ._internalFromInt64Value(namespaceId))
        assert(VisualGramCloudIdentity.accountId(localPeerId:other.toInt64())==nil)
    }
}
for signedId in [Int64(Int32.min),Int64(-1),Int64(0),Int64(1),Int64(Int32.max)] {
    let secret=PeerId(namespace: ._internalFromInt32Value(3),id: ._internalFromInt64Value(signedId))
    let packed=secret.toInt64()
    assert(PeerId(packed)==secret)
    assert(VisualGramCloudIdentity.accountId(localPeerId:packed)==nil)
}
for invalid in [Int64(-1),Int64(0),Int64(1) << 52] { assert(VisualGramCloudIdentity.localPeerId(accountId:invalid)==nil) }
let rawA: Int64=7500000123,rawB: Int64=6300000321
let localA=user(rawA).toInt64(),localB=user(rawB).toInt64()
assert(localA != rawA && localB != rawB,"Regression must exercise real packed large IDs")
assert(VisualGramCloudIdentity.accountId(localPeerId:rawA)==nil,"Raw user ID must not be decoded as a packed peer")
let store=TestStore()
var own=VisualGramAppearance();own.enabled=true;own.premium=true
var outgoing=VisualGramGift();outgoing.direction = .sent;outgoing.counterpartyId=localB;outgoing.localIdentifier="54941C57-D6A3-4134-9865-18E63E8378DF"
own.cloudGiftOutbox=[outgoing];store.values[String(localA)]=own
assert(store.giftPending(rawA,rawB,outgoing.identifier) == true)
assert(store.giftPending(rawB,rawA,outgoing.identifier) == false)
assert(store.giftPending(rawA,rawA,outgoing.identifier) == false)
assert(store.giftPending(rawA,rawB,"unrelated") == false)
var incomingOnly = outgoing
incomingOnly.direction = .received
store.values[String(localA)]?.cloudGiftOutbox = [incomingOnly]
assert(store.giftPending(rawA,rawB,outgoing.identifier) == false)
store.values[String(localA)]?.cloudGiftOutbox = [incomingOnly, outgoing]
assert(store.giftPending(rawA,rawB,outgoing.identifier) == true)
store.values[String(localA)] = own
store.lock.lock()
assert(store.giftPending(rawA,rawB,outgoing.identifier) == nil)
store.lock.unlock()
var other=VisualGramAppearance();other.enabled=true;store.values[String(localB)]=other
let snapshot=store.export(rawA)!
let snapshotObject=try! JSONSerialization.jsonObject(with:snapshot) as! [String:Any]
assert((snapshotObject["own"] as! [String:Any])["premium"] as? Bool==true)
assert(VisualGramCloudSync.shared.queued.last!.0==rawA && VisualGramCloudSync.shared.queued.last!.1==rawB)
assert(store.deliveryAccount==localA)
assert(own.demoMessageStars == nil && own.hideProfileGramCard == nil)
var updated=own;updated.premium=false
updated.demoMessageStars=80;updated.hideProfileGramCard=true
let remote=try! JSONEncoder().encode(["own":updated])
let cancelled = Progress(totalUnitCount:1); cancelled.cancel()
assert(!store.install(rawA,remote,snapshot,cancelled) && store.values[String(localA)]==own)
store.allowWrite=false;assert(!store.install(rawA,remote,snapshot,Progress(totalUnitCount:1)));assert(store.values[String(localA)]==own)
store.allowWrite=true;assert(store.install(rawA,remote,snapshot,Progress(totalUnitCount:1)));assert(store.values[String(localA)]==updated)
assert(store.values[String(localB)]==other && store.values[String(rawA)]==nil)
_ = store.appearance(accountId:user(rawA),targetPeerId:user(rawB))
assert(VisualGramCloudSync.shared.observed.last!.0==rawA && VisualGramCloudSync.shared.observed.last!.1==rawB)
assert(!store.canEditProfile(accountId:user(rawA),targetPeerId:user(rawB)),"Unknown owner policy must not permit edits")
store.installPublic(rawA,[String(rawB):["enabled":true,"premium":true,"gifts":[],"demoMessageStars":75]])
assert(store.cloudProfiles[String(localB)]?.demoMessageStars==75)
assert(store.cloudProfiles[String(localB)]?.premium==true && store.cloudProfiles[String(rawB)]==nil)
assert(store.appearance(accountId:user(rawA),targetPeerId:user(rawB)).premium)
assert(store.values[String(localB)]==nil,"Managed owner must permanently remove foreign overrides")
assert(!store.canEditProfile(accountId:user(rawA),targetPeerId:user(rawB)))
assert(!store.updateValues(recordOperations:false) { $0[String(localB)]=other },"Open stale editor must not write a managed profile")
store.installPublic(rawA,[String(rawB):NSNull()]);assert(store.cloudProfiles[String(localB)]==nil)
assert(store.canEditProfile(accountId:user(rawA),targetPeerId:user(rawB)))
assert(!store.appearance(accountId:user(rawA),targetPeerId:user(rawB)).enabled,"Old overrides reappeared after opt-out")
let original=store.values[String(localA)]!
store.installPublic(rawA,[String(rawA):["enabled":true,"premium":true,"gifts":[]]])
assert(store.values[String(localA)]==original && store.cloudProfiles[String(localA)]==nil)
var gift=VisualGramGift();gift.localIdentifier="client-gift"
gift.tonOwnerAddress="0:"+String(repeating:"a",count:64)
let giftObject=try! JSONSerialization.jsonObject(with:JSONEncoder().encode(gift))
let event=String(repeating:"a",count:64)
let delivery:[String:Any] = ["id":event,"client_id":"client-gift","sender":rawB,"recipient":rawA,"gift":giftObject]
let invalid:[String:Any] = ["id": String(repeating:"e",count:64),"sender":rawB,"recipient":rawA,"gift":[:]]
store.allowWrite=false
assert(store.receive(rawA,[delivery]) == nil)
store.allowWrite=true
assert(store.receive(rawA,[invalid,delivery]) == [event] && store.receive(rawA,[delivery]) == [event])
let received=store.values[String(localA)]!.gifts
assert(received.first?.tonOwnerAddress == nil, "Previous TON owner leaked after delivery")
assert(received.count==1 && received[0].counterpartyId==localB && received[0].localIdentifier==event)
assert(store.values[String(rawA)]==nil && store.values[String(localB)]==nil)
store.sent(rawA,outgoing.identifier);assert(store.values[String(localA)]?.cloudGiftOutbox?.isEmpty==true)
assert(store.giftPending(rawA,rawB,outgoing.identifier) == false)
// A failed purge must remain suppressed even when the owner subsequently opts out.
store.values[String(localB)]=other;store.allowWrite=false
store.installPublic(rawA,[String(rawB):["enabled":true,"premium":true]])
store.installPublic(rawA,[String(rawB):NSNull()])
assert(store.cloudProfilePurges.contains(String(localB)))
assert(!store.appearance(accountId:user(rawA),targetPeerId:user(rawB)).enabled)
store.allowWrite=true;store.installPublic(rawA,[String(rawB):NSNull()])
assert(store.values[String(localB)]==nil && store.cloudProfilePurges.isEmpty)
// A second authenticated account on the same device must retain its private data.
VisualGramCloudSync.shared.localAccounts.insert(rawB)
store.values[String(localB)]=other
store.installPublic(rawA,[String(rawB):["enabled":true,"premium":true]])
assert(store.values[String(localB)]==other)
assert(store.canEditProfile(accountId:user(rawA),targetPeerId:user(rawB)))
// An older HTTP reply must not undo a newer live ownership change.
// Retained device data is not an authenticated session. Only published
// fields may be read while this account is logged out.
VisualGramInactiveProfiles.update(rawB,active:false)
store.installPublic(rawA,[String(rawB):["enabled":true,"premium":false]])
assert(store.values[String(localB)]==other && other.enabled)
assert(!store.canEditProfile(accountId:user(rawA),targetPeerId:user(rawB)))
assert(store.appearance(accountId:user(rawA),targetPeerId:user(rawB)).enabled)
store.installPublic(rawA,[String(rawB):NSNull()])
assert(!store.appearance(accountId:user(rawA),targetPeerId:user(rawB)).enabled)
assert(!store.canEditProfile(accountId:user(rawA),targetPeerId:user(rawB)))
assert(!store.updateValues(recordOperations:false) { $0[String(localB)]?.enabled=false })
assert(!store.updateValues(recordOperations:false) { $0[String(localB)]=nil })
VisualGramInactiveProfiles.update(rawB,active:true)
assert(store.appearance(accountId:user(rawB)) == other && store.canEditProfile(accountId:user(rawA),targetPeerId:user(rawB)))
print("PASS signed-out account: local edits refused, public view only, private data preserved for relogin")
VisualGramCloudSync.shared.localAccounts.remove(rawB)
store.installPublic(rawA,[String(rawB):["_duckgram_version":20,"_duckgram_profile":["enabled":true,"premium":true]]])
store.installPublic(rawA,[String(rawB):["_duckgram_version":10,"_duckgram_profile":NSNull()]])
assert(store.cloudProfilePolicies[String(localB)]==true && !store.canEditProfile(accountId:user(rawA),targetPeerId:user(rawB)))
store.installPublic(rawA,[String(rawB):["_duckgram_version":30,"_duckgram_profile":NSNull()]])
store.installPublic(rawA,[String(rawB):["_duckgram_version":20,"_duckgram_profile":["premium":true]]])
assert(store.cloudProfilePolicies[String(localB)]==false && store.cloudProfiles[String(localB)]==nil)
store.installPublic(rawA,[String(rawB):["enabled":true,"premium":true]])
assert(store.cloudProfilePolicies[String(localB)]==false,"Legacy reply reverted live owner metadata")
// A real send may keep its own record while a managed recipient remains owner-controlled.
VisualGramCloudSync.shared.localAccounts.insert(rawA)
store.installPublic(rawA,[String(rawB):["_duckgram_version":50,"_duckgram_profile":["enabled":true,"premium":true]]])
let ownBeforeSend=store.values[String(localA)]!
var sentToManaged=VisualGramGift();sentToManaged.direction = .sent;sentToManaged.counterpartyId=localB;sentToManaged.date=987;sentToManaged.localIdentifier=UUID().uuidString
var receivedMirror=sentToManaged;receivedMirror.direction = .received;receivedMirror.counterpartyId=localA
assert(store.updateValues(recordOperations:false) { values in
    values[String(localA)]!.gifts.append(sentToManaged)
    var recipient=VisualGramAppearance();recipient.enabled=true;recipient.gifts=[receivedMirror];values[String(localB)]=recipient
},"Sending to a managed owner was rejected as a profile edit")
assert(store.values[String(localA)]!.gifts.contains(sentToManaged))
assert(store.values[String(localB)]==nil,"Send fabricated a local override on a managed owner")
assert(store.cloudProfiles[String(localB)]!.premium,"Send altered the owner's published appearance")
var unrelated=VisualGramAppearance();unrelated.enabled=true;unrelated.premium=true;unrelated.gifts=[receivedMirror]
let savedSender=store.values[String(localA)]!
assert(!store.updateValues(recordOperations:false) { values in
    var next=sentToManaged;next.localIdentifier=UUID().uuidString;values[String(localA)]!.gifts.append(next)
    values[String(localB)]=unrelated
},"A gift must not authorize unrelated changes to a managed profile")
assert(store.values[String(localA)]==savedSender && store.values[String(localB)]==nil)
store.allowWrite=false
assert(!store.updateValues(recordOperations:false) { $0[String(localA)]!.gifts.append(sentToManaged) })
assert(store.values[String(localA)]==savedSender)
store.allowWrite=true
let mirrors=TestStore()
var mirrored=gift;mirrored.localIdentifier="original-owned-id";mirrored.counterpartyId=localB
let transferSuffix=UUID().uuidString
mirrored.cloudMirrorId="sent:"+transferSuffix
var localProfile=VisualGramAppearance();localProfile.gifts=[mirrored]
localProfile.scheduledGifts=[.init(targetPeerId:localB),.init(targetPeerId:localA)]
mirrors.values[String(localA)]=localProfile
var wire=delivery;wire["client_id"]="sent_"+transferSuffix
assert(mirrors.receive(rawA,[wire,wire]) == [event,event])
assert(mirrors.values[String(localA)]!.gifts == [mirrored],"Replaced or duplicated a local transfer")
mirrors.installPublic(rawA,[String(rawB):["enabled":true]])
assert(mirrors.values[String(localA)]!.scheduledGifts?.map{$0.targetPeerId} == [localA])
print("PASS real Postbox PeerId boundaries, high-ID backup callbacks, public-profile cache, gift recipient/sender conversion and dedupe")
"""

if __name__=='__main__':
    with tempfile.TemporaryDirectory(prefix='duckgram-cloud-identity-') as folder:
        swift=Path(folder)/'CloudIdentityTests.swift';swift.write_text(source(sys.argv[1]),encoding='utf-8')
        binary=Path(folder)/'CloudIdentityTests'
        subprocess.run(['xcrun','swiftc','-swift-version','5','-warnings-as-errors',str(swift),'-o',str(binary)],check=True)
        subprocess.run([str(binary)],check=True)
