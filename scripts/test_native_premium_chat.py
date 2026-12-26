"""Compile the patched private chat code against two isolated account models."""
import subprocess
import sys
import tempfile
from pathlib import Path
from test_native_premium_local import STUB
from test_native_premium_emoji import STUBS
from test_native_premium_todos import STUBS as TODOS
from test_native_account_sync import identity_source


SWIFT = r'''
#if !canImport(CryptoKit)
// Linux models only the authenticated envelope contract. CI on macOS uses AES.GCM.
extension SymmetricKey { init(data: [UInt8]) { self.init(data: Data(data)) } }
enum AES {
    enum GCM {
        enum Invalid: Error { case tag }
        struct SealedBox {
            let combined: Data?
            init(combined: Data) throws { self.combined = combined }
        }
        static func seal(_ data: Data, using key: SymmetricKey, authenticating aad: Data) throws -> SealedBox {
            try SealedBox(combined: data + Data(HMAC<SHA256>.authenticationCode(for: aad + data, using: key)))
        }
        static func open(_ box: SealedBox, using key: SymmetricKey, authenticating aad: Data) throws -> Data {
            let data = Data(box.combined!.dropLast(32))
            guard try seal(data, using: key, authenticating: aad).combined == box.combined else { throw Invalid.tag }
            return data
        }
    }
}
#endif
struct TelegramMediaImage { let imageId: MediaId }
struct TelegramMediaWebpage {}
struct PaidStarsMessageAttribute {}
struct EffectMessageAttribute { let id: Int64 }
struct EditedMessageAttribute {}
struct TelegramUser { let id: PeerId; var isPremium = false }
struct MediaId { let id: Int64 }
enum Ref { case id(id: Int64, accessHash: Int64) }
enum Attr { case Sticker(String, Ref?, Int?) }
public struct TelegramMediaFile {
    let isPremiumSticker: Bool
    let fileId: MediaId
    let attributes: [Attr]
    func _parse() -> Self { self }
}
enum EnqueueMessage {
    case message(String,[Any],Int,Int?,Int64?,Int?,Int?,Int64?,Int64?,[Int])
}
enum Flag { case Incoming }
extension PeerId { var namespace: Int { 0 } }
extension Namespaces { enum Peer { static let CloudUser = 0,CloudGroup = 1,CloudChannel = 2 } }
final class MetaDisposable {
    func dispose() {}
    func set(_ value: Int) {}
}
struct PackItem { let file: TelegramMediaFile }
enum PackResult { case result(Int, [PackItem], Bool), fetching }
struct Pack {
    func start(next: (PackResult)->Void, completed: ()->Void) -> Int { 0 }
}
infix operator |>
func |> (lhs: Pack,rhs:(Pack)->Pack) -> Pack { rhs(lhs) }
func deliverOnMainQueue(_ x: Pack) -> Pack { x }
public final class TelegramEngine {
    var stickers: TelegramEngine { self }
    func loadedStickerPack(reference: Ref, forceActualized: Bool) -> Pack { Pack() }
}
extension VisualGramLocalAppearance {
    func updateValues(recordOperations: Bool, _ f: (inout [String:State])->Void) -> Bool { false }
}
extension VisualGramCloudSync {
    func requestEmoji(_ id: Int64, peer: Int64, record: [String:Any]?, sharedChat: Bool = false, history: [String:Any]? = nil, completion: @escaping ([String: Any]?) -> Void) {
        if let record {
            precondition(sharedChat)
            self.sent.append(record)
            completion(["ready":true])
        } else {
            var reply: [String:Any] = ["ready":true,"key":pairKey.base64EncodedString(),"records":[[String:Any]]()]
            if let events { reply["events"] = events }
            if let pageSource {
                let page = pageSource(history!)
                reply["events"] = page.0
                reply["more"] = page.1
                reply["removed"] = page.2
            }
            completion(reply)
        }
    }
}
'''


TEST = r'''
let a=PeerId(123), b=PeerId(456), c=PeerId(789)
let shared=VisualGramSharedChat.shared, sync=VisualGramCloudSync.shared, local=VisualGramLocalAppearance.shared
let pairKey=Data(repeating: 9, count:32)
var events: [[String:Any]]?
var pageSource: (([String:Any]) -> ([[String:Any]],Bool,[Int32]))?
func spin() { RunLoop.main.run(until: Date().addingTimeInterval(0.04)) }
sync.observeEmojiChat(accountId:123,peerId:456)
spin()
precondition(!shared.canSend(a,b))
events=[]
sync.emojiRefresh?(123,true)
sync.observeEmojiChat(accountId:456,peerId:123)
spin()
precondition(shared.canSend(a,b) && shared.canSend(b,a))
precondition(!shared.canSend(a,a) && !shared.canSend(a,c))
let file=TelegramMediaFile(isPremiumSticker:true,fileId:MediaId(id:21),attributes:[.Sticker("",.id(id:42,accessHash:-9),nil)])
precondition(shared.sendSticker(account:a,peer:b,file:file,failure:{fatalError()}))
spin()
func delivered(_ record:[String:Any],_ sender:Int64=123,_ version:UInt32=1) {
    var row=record
    row["date"]=1000
    row["sender"]=sender
    row["version"]=version
    row["id"]=events!.count+1
    events!.append(row)
    sync.emojiRefresh?(123,true)
    sync.emojiRefresh?(456,true)
}
precondition(sync.sent.count==1 && sync.sent[0]["kind"] as? String=="sticker")
delivered(sync.sent[0])
precondition(shared.snapshot(b,a)!.events[0].body.file==21)
let list=TelegramMediaTodo(flags:[],text:"Купить",textEntities:[],items:[.init(text:"Чай",entities:[],id:11)],completions:[])
precondition(shared.save(account:a,peer:b,todo:list,share:true,failure:{fatalError()}))
spin()
let sent=sync.sent.last!
precondition(sent["kind"] as? String=="todo" && !String(describing:sent).contains("Чай"))
delivered(sent)
let state=shared.snapshot(b,a)!
let task=state.events.first { $0.kind == "todo" }!
precondition(state.media(task,account:b,peer:a)?.items.first?.text=="Чай")
precondition(VisualGramChatList.open(task,key:Data(repeating:1,count:32))==nil)
let messageId=MessageId(peerId:a,namespace:Int32.max-42,id:task.messageId)
local.update(accountId:b){ $0.premium=false }
precondition(shared.owner(account:b,message:messageId)==false)
precondition(!shared.remove(account:b,message:messageId,expected:1,failure:{fatalError()}))
precondition(shared.check(account:b,message:messageId,task:11,checked:true,failure:{fatalError()}))
spin()
precondition(sync.sent.last!["kind"] as? String=="check")
var updated=events![1]["body"] as! [String:Any]
updated["done"]=["11":[456,1001]]
events![1]["body"]=updated
events![1]["version"]=2
sync.emojiRefresh?(123,true)
let own=shared.snapshot(a,b)!
precondition(own.media(own.events.first { $0.kind == "todo" }!,account:a,peer:b)?.completions.first?.completedBy==b)
let mine=MessageId(peerId:b,namespace:Int32.max-42,id:task.messageId)
precondition(!shared.save(account:a,peer:b,todo:list,replacing:mine,expected:1,share:true,failure:{fatalError()}))
let raw="Сообщение 🦆"
let user=TelegramUser(id:a)
var outgoing=Message(id:MessageId(peerId:b,namespace:0,id:18),threadId:nil)
outgoing.text=raw;outgoing.author=user
var incoming=Message(id:MessageId(peerId:a,namespace:0,id:91),threadId:nil)
incoming.text=raw;incoming.author=user;incoming.flags=[.Incoming]
let enqueue=EnqueueMessage.message(raw,[],0,nil,nil,nil,nil,nil,7,[])
VisualGramChatEffects.reserve(account:a,peer:b,correlation:7,effect:99)
VisualGramChatEffects.enqueue(enqueue,account:user,peer:b,random:44)
VisualGramChatEffects.delivered(account:a,message:outgoing,random:44,date:1000,text:raw)
VisualGramChatEffects.delivered(account:a,message:outgoing,random:44,date:1000,text:raw)
spin()
precondition(sync.sent.count==4 && sync.sent[3]["kind"] as? String=="effect")
precondition(!String(describing:sync.sent[3]).contains(raw))
delivered(sync.sent[3])
let reactions=VisualGramReactions(account:a,realPremium:false)!
precondition(!reactions.toggle(.stars,message:outgoing))
precondition(!reactions.toggle(.builtin("👍"),message:outgoing))
precondition(reactions.toggle(.custom(12345),message:outgoing))
spin()
precondition(sync.sent.count==5 && sync.sent[4]["kind"] as? String=="reaction")
delivered(sync.sent[4])
let engine=TelegramEngine()
func render(_ messages:[Message])->Message {
    VisualGramChatDecorations(account:b,peer:a,messages:messages,engine:engine)!.render(messages.first!)
}
let shown=render([incoming])
precondition(shown.attributes.compactMap{$0 as? EffectMessageAttribute}.first?.id==99)
let remote=shown.attributes.compactMap{$0 as? ReactionsMessageAttribute}.first!.reactions
precondition(remote.count==1 && !remote[0].isSelected && remote[0].value == .custom(12345))
precondition(incoming.attributes.isEmpty && outgoing.attributes.isEmpty)
var duplicate=incoming;duplicate.id=MessageId(peerId:a,namespace:0,id:92)
precondition(render([incoming,duplicate]).attributes.isEmpty)
precondition(reactions.toggle(.custom(12345),message:outgoing))
spin()
let removed=sync.sent.last!["body"] as! [String:Any]
precondition((removed["values"] as! [String]).isEmpty)
precondition(reactions.toggle(.custom(2),message:outgoing))
precondition(reactions.toggle(.custom(3),message:outgoing))
precondition(reactions.toggle(.custom(4),message:outgoing))
spin()
let rapid=sync.sent.last!["body"] as! [String:Any]
precondition(rapid["values"] as? [String] == ["c2","c3","c4"])
precondition(sync.sent.last!["version"] as? UInt32 == 3)
precondition(!shared.canSend(b,a))
sync.enabled=false
precondition(!shared.canSend(a,b) && shared.snapshot(a,b)==nil)
sync.enabled=true
sync.emojiRefresh?(123,nil)
precondition(!shared.canSend(a,b) && shared.snapshot(a,b)==nil)
let window=VisualGramSharedChat.historyWindow(start:3700,end:4500,allowed:true)
precondition(window == 3600...7199)
precondition(VisualGramSharedChat.historyWindow(start:nil,end:nil,allowed:false) == 0...0)
var pages=0
let stickerRow=events![0]
pageSource = { inventory in
    let known=inventory["known"] as! [[UInt32]]
    precondition(inventory["start"] as? Int32==3600 && inventory["end"] as? Int32==7199)
    precondition(known.count==pages*200)
    let first=5000-known.count
    let rows = (0..<200).map { offset -> [String:Any] in
        var row=stickerRow
        row["id"]=first-offset
        row["date"]=4000
        return row
    }
    pages += 1
    return (rows,first>200,[])
}
sync.observeEmojiChat(accountId:123,peerId:456,window:window)
spin()
precondition(pages==25 && shared.snapshot(a,b)?.events.count==5000)
precondition(shared.snapshot(a,b)?.events.last?.id==1)
pageSource = { inventory in
    precondition((inventory["known"] as! [[UInt32]]).count==5000)
    var edited=stickerRow
    edited["id"]=17
    edited["version"]=2
    return ([edited],false,[1,2])
}
sync.emojiRefresh?(123,true)
let refreshed=shared.snapshot(a,b)!
precondition(refreshed.events.count==4998 && refreshed.events.last?.id==3)
precondition(refreshed.events.first { $0.id==17 }?.version==2)
pageSource=nil
sync.emojiRefresh?(123,nil)
precondition(shared.snapshot(a,b)==nil)
print("PASS: 5000 shared events, 25 pages, incremental changes, deletions, visible windows")
print("PASS: private chat compatibility, stickers, task binding, stale edits, completions, effect ack, reaction toggle, duplicate messages, logout")
'''


def source(root):
    core = root / 'submodules/TelegramCore/Sources'
    def read(name):
        return '\n'.join(line for line in (core / ('VisualGram'+name+'.swift')).read_text(encoding='utf8').splitlines()
                         if not line.startswith('import ')) + '\n'
    common = STUB[:STUB.index('    func requestEmoji')] + '}\n'
    common = common.replace('var premium = true', 'var premium = true\n    var premiumChecklists: [String:Data]?')
    common = common.replace('let id:MessageId;let threadId:Int64?', '''var id:MessageId;let threadId:Int64?
    var author:TelegramUser?;var forwardInfo:Int?;var flags=[Flag]();var media=[Any]()
    var timestamp:Int32=1000;var text=""''')
    todo = TODOS[TODOS.index('struct MessageTextEntity'):TODOS.index('struct Profile:')].replace(
        'struct Flags {}', 'struct Flags:OptionSet {let rawValue:Int;static let othersCanComplete=Flags(rawValue:1)}')
    record = read('PremiumEmoji').split("public enum VisualGramPremiumEmoji")[0]
    return (STUBS.split('public struct PeerId:')[0] + identity_source() + common + todo + SWIFT + record +
            ''.join(read(n) for n in ['SharedChat','SharedTodos','ChatDecorations','PremiumTodos','PremiumReactions','EmojiSync']) + TEST)


if __name__ == '__main__':
    root = Path(sys.argv[1])
    ui = root / 'submodules/TelegramUI/Sources'
    def read(path): return (ui / path).read_text(encoding='utf8')
    assert "let messageEffect, !messageEffect.visualOnly" in read('ChatControllerNode.swift')
    assert "VisualGramChatEffects.reserve(" in read('ChatControllerNode.swift')
    assert "if showShared {" in read('ChatHistoryEntriesForView.swift')
    assert "Item.Peer.IsBlocked(id: peerId)" in read('ChatHistoryListNode.swift')
    assert "VisualGramSharedChat.shared.sendSticker(" in read('ChatController.swift')
    assert "VisualGramSharedChat.shared.save(" in read('ChatControllerOpenAttachmentMenu.swift')
    assert 'if owner == false { return items }' in read('Chat/ChatControllerOpenMessageContextMenu.swift')
    cloud = (root / 'submodules/TelegramCore/Sources/VisualGramCloudSync.swift').read_text(encoding='utf8')
    assert 'account.supportsChat ? "chat" : "emoji"' in cloud and 'sharedChat ? "chat_put" : "emoji_put"' in cloud
    with tempfile.TemporaryDirectory() as d:
        path = Path(d) / 'main.swift'
        path.write_text(source(root), encoding='utf8')
        out = Path(d) / 'tests'
        cmd = ['swiftc', '-swift-version', '5', '-warnings-as-errors', str(path), '-o', str(out)]
        if sys.platform == 'linux':
            cmd.extend(['-Xlinker', '-l:libcrypto.so.3'])
        subprocess.run(cmd, check=True)
        subprocess.run([str(out)], check=True)
