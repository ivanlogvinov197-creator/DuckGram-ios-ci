"""Exercise actual TelegramCore emoji transport and rendering against isolated engine stand-ins."""
from pathlib import Path
import subprocess
import sys
import tempfile


STUBS = r'''
import Foundation
#if canImport(CryptoKit)
import CryptoKit
#else
// Linux CI only. Use the system OpenSSL primitives for the CryptoKit calls.
@_silgen_name("SHA256") func sha256(_ d: UnsafeRawPointer, _ count: Int, _ md: UnsafeMutableRawPointer) -> UnsafeRawPointer?
@_silgen_name("EVP_sha256") func sha256Type() -> OpaquePointer
@_silgen_name("HMAC") func hmac(_ kind: OpaquePointer, _ key: UnsafeRawPointer, _ length: Int32, _ d: UnsafeRawPointer, _ count: Int, _ md: UnsafeMutableRawPointer, _ n: UnsafeMutablePointer<UInt32>) -> UnsafeRawPointer?
struct SHA256 {
    static func hash(data: Data) -> [UInt8] {
        var md = [UInt8](repeating:0,count:32)
        _ = data.withUnsafeBytes { sha256($0.baseAddress!,data.count,&md) }
        return md
    }
}
struct SymmetricKey { let data: Data }
enum HMAC<T> {
    static func authenticationCode(for data: Data, using key: SymmetricKey) -> [UInt8] {
        var md = [UInt8](repeating:0,count:32)
        var n: UInt32 = 0
        _ = data.withUnsafeBytes { d in key.data.withUnsafeBytes { k in
            hmac(sha256Type(), k.baseAddress!, Int32(key.data.count), d.baseAddress!, data.count, &md, &n)
        } }
        precondition(n == 32)
        return md
    }
}
#endif
public struct PeerId: Hashable {
    let id: Int64
    let namespace: Int
    init(_ id: Int64, _ namespace: Int = 0) { self.id = id; self.namespace = namespace }
    func toInt64() -> Int64 { id }
}
enum Namespaces {
    enum Peer { static let CloudUser = 0 }
    enum Message { static let Local = 1; static let Cloud = 0 }
    enum Media { static let CloudFile = 0 }
}
public struct MessageId: Hashable { let peerId: PeerId; let namespace: Int; let id: Int32 }
struct MediaId: Hashable { let namespace: Int; let id: Int64 }
protocol Media {}
enum FileAttribute { case CustomEmoji(Bool,Bool,String,Int?) }
struct TelegramMediaFile: Media {
    let fileId: MediaId
    let isPremiumEmoji: Bool
    let attributes: [FileAttribute]
    let isCustomEmoji = true
}
struct TelegramUser { let id: PeerId; let isPremium: Bool }
enum EntityType { case CustomEmoji(stickerPack:Int?,fileId:Int64), bold }
struct MessageTextEntity { let range: Range<Int>; let type: EntityType }
protocol MessageAttribute {}
struct TextEntitiesMessageAttribute: MessageAttribute { let entities: [MessageTextEntity] }
struct OutgoingMessageInfoAttribute: MessageAttribute { let uniqueId: Int64 }
struct PaidStarsMessageAttribute: MessageAttribute {}
struct OutgoingScheduleInfoMessageAttribute: MessageAttribute {}
struct OutgoingQuickReplyMessageAttribute: MessageAttribute {}
struct EditedMessageAttribute: MessageAttribute {}
struct EngineMessageReplyQuote { let richText: Int?; var entities: [MessageTextEntity] }
enum EnqueueMessage {
    case message(text:String, attributes:[MessageAttribute],inlineStickers:[MediaId:Media],mediaReference:Int?,threadId:Int?,replyToMessageId:Int?,replyToStoryId:Int?,localGroupingKey:Int?,correlationId:Int?,bubbleUpEmojiOrStickersets:[Int])
    case forward
}
enum Flag { case Incoming }
public struct Message {
    let stableId: UInt32
    let stableVersion: UInt32
    let id: MessageId
    let globallyUniqueId: Int?
    let groupingKey: Int?
    let groupInfo: Int?
    let threadId: Int?
    let timestamp: Int32
    let flags: [Flag]
    let tags,globalTags,localTags,customTags: Int
    let forwardInfo: Int?
    let author: TelegramUser?
    let text: String
    let attributes: [MessageAttribute]
    let media: [Media]
    let peers,associatedMessages,associatedMessageIds: Int
    let associatedMedia: [MediaId:Media]
    let associatedThreadInfo,associatedStories: Int
    var textEntitiesAttribute: TextEntitiesMessageAttribute? {
        attributes.compactMap { $0 as? TextEntitiesMessageAttribute }.first
    }
}
public enum NoError {}
public struct Signal<T,E> { let value:T; func startStandalone(next:(T)->Void) { next(value) } }
struct ValuePromise<T> {
    let value:T
    init(_ value:T, ignoreRepeated:Bool) { self.value = value }
    func get()->Signal<T,NoError>{ Signal(value:value) }
    func set(_ value:T) {}
}
infix operator |>: AdditionPrecedence
func |> <T,E>(value:Signal<T,E>, op:(Signal<T,E>)->Signal<T,E>) ->Signal<T,E>{ op(value) }
func deliverOnMainQueue<T,E>(_ value:Signal<T,E>)->Signal<T,E>{ value }
public struct TelegramEngine {
    var stickers: Self { self }
    func resolveInlineStickers(fileIds:[Int64])->Signal<[Int64:TelegramMediaFile],NoError>{
        Signal(value: [11: premium])
    }
}
final class VisualGramLocalAppearance {
    static let shared = VisualGramLocalAppearance()
    var premium = true
    func hasVisualPremium(accountId:PeerId)->Bool{ self.premium }
}
enum VisualGramCloudIdentity {
    static func accountId(localPeerId:Int64)->Int64?{ localPeerId }
}
final class VisualGramCloudSync {
    static let shared = VisualGramCloudSync()
    var enabled = true
    var key = Data(repeating: 4, count:32)
    var records:[VisualGramEmojiRecord] = []
    func canUsePremiumEmoji(accountId:Int64, peerId:Int64)->Bool{ enabled && VisualGramLocalAppearance.shared.premium }
    func emojiKey(accountId:Int64, peerId:Int64)->Data?{ enabled ? key : nil }
    func observeEmojiChat(accountId:Int64, peerId:Int64){}
    func publishEmoji(accountId:Int64, peerId:Int64, record:VisualGramEmojiRecord){records.append(record)}
    func emojiRecords(accountId:Int64, peerId:Int64)->[VisualGramEmojiRecord]{ records }
}
'''

TESTS = r'''
let me = PeerId(123)
let friend = PeerId(456)
let account = TelegramUser(id: me, isPremium:false)
let premium = TelegramMediaFile(fileId: .init(namespace:0,id:11), isPremiumEmoji:true, attributes:[.CustomEmoji(true,false,"🦆",nil)])
let free = TelegramMediaFile(fileId: .init(namespace:0,id:12), isPremiumEmoji:false, attributes:[.CustomEmoji(false,false,"🌟",nil)])
let custom = MessageTextEntity(range:0..<2,type:.CustomEmoji(stickerPack:nil,fileId:11))
let freeItem = MessageTextEntity(range:2..<4,type:.CustomEmoji(stickerPack:nil,fileId:12))
let bold = MessageTextEntity(range:4..<6,type:.bold)
let sync = VisualGramCloudSync.shared
func send(_ text:String, _ entities:[MessageTextEntity], random:Int64, sender:TelegramUser = account, peer:PeerId = friend, extra:[MessageAttribute]=[]) -> EnqueueMessage {
    let outgoing = EnqueueMessage.message(text:text,attributes:[TextEntitiesMessageAttribute(entities: entities)] + extra,
        inlineStickers:[premium.fileId:premium,free.fileId:free],mediaReference:nil,threadId:nil,replyToMessageId:5,
        replyToStoryId:nil,localGroupingKey:nil,correlationId:65,bubbleUpEmojiOrStickersets:[3])
    return VisualGramPremiumEmoji.normalize(outgoing,account:sender,peer:peer,randomId:random,cached: { _ in nil })
}
func bubble(_ text:String,id:Int32 = 88,incoming:Bool=true,local:Bool=false,attrs:[MessageAttribute] = []) -> Message {
    Message(stableId:5,stableVersion:0,id:MessageId(peerId:incoming ? me : friend,namespace:local ? 1 : 0,id:id),globallyUniqueId:nil,
            groupingKey:nil,groupInfo:nil,threadId:nil,timestamp:900,flags:incoming ? [.Incoming] : [],tags:0,globalTags:0,localTags:0,customTags:0,
            forwardInfo:nil,author:account,text:text,attributes:attrs,media:[],peers:0,associatedMessages:0,associatedMessageIds:0,associatedMedia:[:],associatedThreadInfo:0,associatedStories:0)
}
func ack(_ random:Int64,_ text:String) {
    let local = bubble(text,id:-1,incoming:false,local:true,attrs:[OutgoingMessageInfoAttribute(uniqueId:random)])
    VisualGramPremiumEmoji.delivered(account:me,outgoing:local,id:55,date:900,text:text)
}
let text = "🦆🌟ok"
if case let .message(body,attributes,files,_,_,reply,_,_,correlation,packs) = send(text,[custom,freeItem,bold],random:1) {
    precondition(body == text && reply == 5 && correlation == 65 && packs.isEmpty)
    precondition(files[premium.fileId] == nil && files[free.fileId] != nil)
    let remaining = (attributes.first as! TextEntitiesMessageAttribute).entities
    precondition(remaining.map(\.range) == [2..<4,4..<6])
} else { fatalError() }
if case let .message(_,attrs,_,_,_,_,_,_,_,_) = send("🦆",[custom],random:2,sender:TelegramUser(id:me,isPremium:true)) {
    precondition(attrs.count == 1)
}
if case let .message(_,attrs,_,_,_,_,_,_,_,_) = send("🦆",[custom],random:3,peer: PeerId(525,2)) { precondition(attrs.count == 1) }
if case .forward = VisualGramPremiumEmoji.normalize(.forward,account:account,peer:friend,randomId:42,cached:{ _ in nil }) {} else { fatalError() }
_ = send("🦆",[custom],random:4,extra:[PaidStarsMessageAttribute()])
_ = send("🦆",[custom],random:5,extra:[OutgoingScheduleInfoMessageAttribute()])
for i:Int64 in [2,3,4,5,42] { ack(i,"🦆") }
precondition(sync.records.isEmpty)
ack(1,text)
ack(1,text)
precondition(sync.records.count == 1)
let encoded = try JSONEncoder().encode(sync.records)
precondition(!String(decoding:encoded,as:UTF8.self).contains(text))
let plain = bubble(text,attrs:[TextEntitiesMessageAttribute(entities:[freeItem,bold])])
let received = VisualGramEmojiHistory()
let engine = TelegramEngine()
func incoming(_ messages:[Message]) -> [MessageId:Message] {
    received.decorate(account:friend,peer:me,messages:messages,engine:engine)
}
VisualGramLocalAppearance.shared.premium = false
_ = incoming([plain])
let rendered = incoming([plain])[plain.id]!
precondition(rendered.textEntitiesAttribute!.entities.count == 3 && rendered.associatedMedia.count == 1)
precondition(plain.textEntitiesAttribute!.entities.count == 2 && plain.associatedMedia.isEmpty)
let quote = EngineMessageReplyQuote(richText:nil,entities:rendered.textEntitiesAttribute!.entities)
precondition(VisualGramPremiumEmoji.cleanQuote(quote,original:plain).entities.count == 2)
precondition(incoming([bubble("🦆🌟no")]).isEmpty)
precondition(incoming([bubble(text,attrs:[EditedMessageAttribute()])]).isEmpty)
precondition(incoming([plain,bubble(text,id:89)]).isEmpty)
sync.key[1] = 0
precondition(incoming([plain]).isEmpty)
sync.key[1] = 4
let own = bubble(text,id:55,incoming:false)
precondition(received.decorate(account:me,peer:friend,messages:[own],engine:engine).count == 1)
precondition(received.decorate(account:me,peer:friend,messages:[bubble(text,id:56,incoming:false)],engine:engine).isEmpty)
VisualGramLocalAppearance.shared.premium = true
sync.records = []
if case let .message(body,attrs,files,_,_,_,_,_,_,_) = send("🦆",[custom],random:6) {
    precondition(body == "🦆" && attrs.isEmpty && files[premium.fileId] == nil)
}
ack(6,"🦆")
precondition(incoming([bubble("🦆")]).values.first?.associatedMedia[premium.fileId] != nil)
sync.enabled = false
precondition(incoming([bubble("🦆")]).isEmpty)
_ = send("🦆",[custom],random:7)
ack(7,"🦆")
precondition(sync.records.count == 1)
typealias Item = VisualGramEmojiRecord.Item
for invalid in [Item(offset:Int.max,length:2,fileId:11),Item(offset:1,length:1,fileId:11),Item(offset:0,length:1,fileId:11),Item(offset:2,length:1,fileId:11)] {
    precondition(!VisualGramEmojiRecord.valid([invalid], in:"🦆A"), "Accepted invalid UTF16 offset \(invalid.offset), length \(invalid.length)")
}
for emoji in ["🦆", "👩‍💻", "🇺🇦", "1️⃣", "👍🏽", "❤️"] {
    let length = emoji.utf16.count
    let full = Item(offset:1,length:length,fileId:11)
    let sample = "a" + emoji + "🦆"
    precondition(VisualGramEmojiRecord.valid([full,Item(offset:1+length,length:2,fileId:12)],in:sample))
    precondition(!VisualGramEmojiRecord.valid([full,full],in:sample))
    for n in 1..<length {
        precondition(!VisualGramEmojiRecord.valid([Item(offset:1,length:n,fileId:11)],in:sample))
        precondition(!VisualGramEmojiRecord.valid([Item(offset:1+n,length:length-n,fileId:11)],in:sample))
    }
}
print("PASS: native emoji fallback, formatting, quotes, paid/real-Premium isolation, ack, private matching, two message ID spaces, ambiguity, single emoji, UTF16 validation")
'''


def source():
    src = (Path(__file__).resolve().parents[1] / 'native/VisualGramPremiumEmoji.swift').read_text(encoding='utf8')
    return STUBS + '\n'.join(line for line in src.splitlines() if not line.startswith('import ')) + '\n' + TESTS


if __name__ == '__main__':
    with tempfile.TemporaryDirectory() as folder:
        test = Path(folder) / 'Emoji.swift'
        test.write_text(source(), encoding='utf8')
        out = Path(folder) / 'test'
        command = ['swiftc', '-swift-version', '5', '-warnings-as-errors', str(test), '-o', str(out)]
        if sys.platform.startswith('linux'):
            command.append('-Xlinker')
            command.append('-l:libcrypto.so.3')
        subprocess.run(command, check=True)
        subprocess.run([str(out)], check=True)
