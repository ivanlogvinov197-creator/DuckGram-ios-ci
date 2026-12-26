"""Exercise actual account-local presentation helpers without Telegram or an online backend."""
from pathlib import Path
import subprocess, tempfile, sys
from test_native_account_sync import identity_source

ROOT = Path(__file__).resolve().parents[1]

def swift(name):
    return '\n'.join(s for s in (ROOT/'native'/('VisualGram'+name+'.swift')).read_text(encoding='utf-8').splitlines() if not s.startswith('import ')) + '\n'

def source():
    record = swift('PremiumEmoji')
    record = record[record.index('public struct VisualGramEmojiRecord'):record.index('    static func valid(')] + '}\n'
    return 'import Foundation\n' + identity_source() + record + STUB + swift('PremiumLocal') + swift('PremiumReactions') + swift('EmojiSync') + TEST

STUB = r'''
public struct PeerId: Hashable {
    var value:Int64
    init(_ value:Int64){self.value=value}
    func toInt64()->Int64 {value}
}
public enum EnginePeer { public typealias Id = PeerId }
public struct PeerNameColor: Equatable {let rawValue:Int32}
public struct ChatListFilterData {var color:PeerNameColor?}
public enum ChatListFilter {
    case all,filter(id:Int32,title:String,emoticon:String?,data:ChatListFilterData)
    var id:Int32 {if case let .filter(id,_,_,_) = self {return id};return 0}
}
struct State {
    var enabled = true
    var premium = true
    var premiumFolderTags:Bool?
    var premiumFolderOrder:[Int32]?
    var premiumFolderColors:[String:Int32]?
    var premiumReactionChoices:[String:[String]]?
    var premiumTagTitles:[String:String]?
    var premiumTagThreads:[String:Int64]?
}
public final class VisualGramLocalAppearance {
    static let shared=VisualGramLocalAppearance()
    var accounts=[PeerId:State]()
    func appearance(accountId:PeerId)->State { accounts[accountId] ?? State() }
    func hasVisualPremium(accountId:PeerId)->Bool { appearance(accountId:accountId).premium }
    func update(accountId:PeerId,_ f:(inout State)->Void){ f(&accounts[accountId,default:State()]) }
    var changes=0
    func refreshEmojiHistory(){changes += 1}
    static func visualPaidReactionKey(_ id:MessageId)->String {"\(id.peerId.value):\(id.namespace):\(id.id)"}
}
public enum Namespaces {public enum Message {static let Cloud:Int32=0}}
public struct MessageId: Hashable {let peerId:PeerId;let namespace:Int32;let id:Int32}
public struct MessageReaction {
    public enum Reaction: Hashable,Comparable {
        case builtin(String),custom(Int64),stars
        public static func <(a:Reaction,b:Reaction)->Bool {String(describing:a)<String(describing:b)}
    }
    let value:Reaction
    var count:Int32
    var chosenOrder:Int?
    var isSelected:Bool {chosenOrder != nil}
}
struct ReactionsMessageAttribute {let canViewList:Bool;let isTags:Bool;let reactions:[MessageReaction];let recentPeers:[Int];let topPeers:[Int]}
struct TelegramChannel { enum Info {case broadcast,group}; let info:Info }
public struct Message {
    let id:MessageId;let threadId:Int64?
    var attributes=[Any]();var stableVersion:UInt32=1;var peers=[PeerId:Any]()
    var index:Int32 {id.id}
    func withUpdatedAttributes(_ a:[Any])->Message {var v=self;v.attributes=a;return v}
    func withUpdatedStableVersion(stableVersion:UInt32)->Message {var v=self;v.stableVersion=stableVersion;return v}
}
public struct SavedMessageTags {public struct Tag {let reaction:MessageReaction.Reaction;let title:String?;let count:Int};let hash:Int64;let tags:[Tag]}
struct MutableMessageHistoryEntryAttributes {let authorIsContact:Bool}
struct MessageHistoryEntry {let message:Message;let isRead:Bool;let location:Int?;let monthLocation:Int?;let attributes:MutableMessageHistoryEntryAttributes}
public struct MessageHistoryView {let tag:Int?;let namespaces:Int;let entries:[MessageHistoryEntry];let holeEarlier:Bool;let holeLater:Bool;let isLoading:Bool}
public enum NoError {}
public struct Signal<T,E> {let value:T;static func single(_ v:T)->Signal<T,E>{Signal(value:v)}}
final class Box {
    var messages=[MessageId:Message]()
    func transaction<T>(_ f:(Box)->T)->Signal<T,NoError> { .single(f(self)) }
    func getMessage(_ id:MessageId)->Message? {messages[id]}
}
public struct Account {let peerId:PeerId;let postbox=Box()}
class VisualGramActivation {static let shared = VisualGramActivation();var hasAccess=true}
public class VisualGramCloudSync {
    static let shared=VisualGramCloudSync()
    var enabled=true
    var emojiRefresh:((Int64,Bool?)->Void)?
    var ready=false
    var sent=[[String:Any]]()
    func requestEmoji(_ id:Int64,peer:Int64,record:[String:Any]?,completion:@escaping ([String:Any]?)->Void) {
        assert(id==123 && peer==456)
        if let record {sent.append(record)}
        completion(["ready":ready,"key":Data(repeating:10,count:32).base64EncodedString(),"records":sent])
    }
}
'''

TEST = r'''
let a=PeerId(123), b=PeerId(456), local=VisualGramLocalAppearance.shared
local.setLocalFolderTags(true,accountId:a)
assert(local.localFolderTags(accountId:a,fallback:false) && !local.localFolderTags(accountId:b,fallback:false))
let f=ChatListFilter.filter(id:8,title:"test",emoticon:nil,data:.init(color:.init(rawValue:4)))
local.setLocalFolderOrder([8,8,3,0],accountId:a)
assert(local.localFolderOrder([.all,f],accountId:a).map(\.id)==[8,0])
assert(local.localFolderOrder([.all,f],accountId:b).map(\.id)==[0,8])
func color(_ user:PeerId)->Int32? {
    guard case let .filter(_,_,_,data)=local.folderWithLocalColor(f,accountId:user) else {fatalError()}
    return data.color?.rawValue
}
local.setLocalFolderColor(.init(rawValue:0),filterId:8,accountId:a)
assert(color(a)==0 && color(b)==4)
local.setLocalFolderColor(nil,filterId:8,accountId:a)
assert(color(a)==nil)
func overlay()->VisualGramReactions {VisualGramReactions(account:a,realPremium:false)!}
assert(VisualGramReactions(account:a,realPremium:true)==nil)
let m=Message(id:MessageId(peerId:a,namespace:0,id:55),threadId:10)
let r=MessageReaction.Reaction.custom(45)
assert(!overlay().toggle(.stars,message:m))
assert(overlay().toggle(r,message:m))
assert(overlay().render(m).attributes.count==1 && m.attributes.isEmpty)
assert(overlay().counts([:],thread:nil)[r]==1 && overlay().counts([:],thread:11).isEmpty)
assert(VisualGramReactions(account:b,realPremium:false)!.counts([:],thread:nil).isEmpty)
overlay().setTitle("Test",for:r)
assert(overlay().tags(nil).tags.first?.title=="Test")
let account=Account(peerId:a)
account.postbox.messages[m.id]=m
let view=MessageHistoryView(tag:0,namespaces:0,entries:[],holeEarlier:false,holeLater:false,isLoading:false)
let filtered=overlay().includingLocalTags(in:view,account:account,reaction:r,thread:10).value
assert(filtered.entries.count==1 && overlay().includingLocalTags(in:filtered,account:account,reaction:r,thread:10).value.entries.count==1)
assert(overlay().toggle(r,message:m))
assert(overlay().counts([:],thread:nil).isEmpty)
let dm=Message(id:MessageId(peerId:b,namespace:0,id:55),threadId:nil)
assert(!overlay().toggle(.builtin("ok"),message:dm))
assert(overlay().toggle(r,message:dm))
assert(overlay().render(dm).stableVersion != dm.stableVersion)
assert(overlay().toggle(r,message:overlay().render(dm)))
let sync=VisualGramCloudSync.shared
func drain(){RunLoop.main.run(until:Date().addingTimeInterval(0.05))}
sync.observeEmojiChat(accountId:123,peerId:456)
drain()
assert(!sync.canUsePremiumEmoji(accountId:123,peerId:456))
sync.ready=true
sync.emojiRefresh?(123,true)
assert(sync.canUsePremiumEmoji(accountId:123,peerId:456))
assert(sync.emojiKey(accountId:123,peerId:789)==nil)
let record=VisualGramEmojiRecord(sender:123,messageId:42,date:1211,digest:String(repeating:"a",count:64),items:[.init(offset:1,length:2,fileId:3)])
sync.publishEmoji(accountId:123,peerId:456,record:record)
drain()
assert(sync.sent.count==1 && sync.sent[0]["text"]==nil)
sync.emojiRefresh?(123,true)
assert(sync.emojiRecords(accountId:123,peerId:456)==[record])
local.update(accountId:a){$0.premium=false}
assert(!sync.canUsePremiumEmoji(accountId:123,peerId:456) && color(a)==4)
assert(VisualGramReactions(account:a,realPremium:false)==nil)
sync.emojiRefresh?(123,nil)
assert(sync.emojiRecords(accountId:123,peerId:456).isEmpty && local.changes==3)
print("Premium folders, tags, reactions and emoji session lifecycle passed")
'''

if __name__=='__main__':
    with tempfile.TemporaryDirectory() as d:
        path=Path(d)/'main.swift'
        path.write_text(source(),encoding='utf-8')
        cmd=['xcrun','swiftc'] if sys.platform=='darwin' else ['swiftc']
        subprocess.run(cmd+[str(path),'-o',d+'/tests'],check=True)
        subprocess.run([d+'/tests'],check=True)
