"""Compile real checklist storage code with an isolated protected-store substitute."""
import subprocess
import tempfile
from pathlib import Path


STUBS = r'''
import Foundation
enum Namespaces {
    enum Peer {
        static let CloudUser = 1, CloudGroup = 2, CloudChannel = 3, SecretChat = 4
    }
}
public struct PeerId: Equatable {
    let namespace: Int
    let id: Int64
    func toInt64() -> Int64 { return Int64(self.namespace) * 10000 + self.id }
}
public struct MessageId {
    let peerId: PeerId
    let namespace: Int32
    let id: Int32
}
struct MessageTextEntity: Codable, Equatable { let range: Range<Int> }
public struct TelegramMediaTodo {
    struct Flags {}
    struct Item {
        let text: String
        let entities: [MessageTextEntity]
        let id: Int32
    }
    struct Completion {
        let id: Int32
        let date: Int32
        let completedBy: PeerId
    }
    let flags: Flags
    let text: String
    let textEntities: [MessageTextEntity]
    let items: [Item]
    let completions: [Completion]
}
struct Profile: Codable, Equatable {
    var enabled = true
    var premium = true
    var premiumChecklists: [String: Data]?
}
public final class VisualGramLocalAppearance {
    var writable = true
    var values = ["10001":Profile(), "10002":Profile()]
    func updateValues(recordOperations: Bool, _ transform: (inout [String:Profile]) -> Void) -> Bool {
        precondition(!recordOperations)
        var candidate = values
        transform(&candidate)
        guard self.writable else { return false }
        self.values = candidate
        return true
    }
}
'''

CHECKS = r'''
let me = PeerId(namespace:1,id:1), other = PeerId(namespace:1,id:2)
let group = PeerId(namespace:2,id:2), channel = PeerId(namespace:3,id:2), secret = PeerId(namespace:4,id:2)
let store = VisualGramLocalAppearance()
func media(_ ids:[Int32] = [1,2], title:String = "Сегодня") -> TelegramMediaTodo {
    .init(flags:.init(), text:title, textEntities:[], items:ids.map {
        .init(text:"Шаг " + String($0), entities:[MessageTextEntity(range:0..<3)], id:$0)
    }, completions:[])
}
func read(_ peer:PeerId = other, account:PeerId = me) -> [VisualGramChecklist] {
    VisualGramChecklist.decode(store.values[String(account.toInt64())]?.premiumChecklists?[String(peer.toInt64())])!
}
precondition(!store.saveVisualChecklist(account:me,peer:secret,todo:media()))
precondition(!store.saveVisualChecklist(account:me,peer:other,todo:media([])))
precondition(!store.saveVisualChecklist(account:me,peer:other,todo:media([1,1])))
precondition(!store.saveVisualChecklist(account:me,peer:other,todo:media(title:"   ")))
for peer in [other, me, group, channel] {
    precondition(store.saveVisualChecklist(account:me,peer:peer,todo:media()))
    precondition(read(peer).count == 1 && read(peer,account:other).isEmpty)
}
let list = read()[0]
let message = MessageId(peerId:other,namespace:Int32.max-42,id:list.id)
let real = MessageId(peerId:other,namespace:0,id:list.id)
precondition(list.id > 0 && list.tasks.first?.entities.first?.range == 0..<3)
precondition(!store.checkVisualTask(account:me,message:real,task:1,checked:true))
precondition(!store.deleteVisualChecklist(account:me,message:real))
precondition(!store.checkVisualTask(account:other,message:message,task:1,checked:true))
precondition(!store.checkVisualTask(account:me,message:message,task:3,checked:true))
precondition(store.checkVisualTask(account:me,message:message,task:1,checked:true))
let checked = read()[0]
let rendered = checked.media(author:me)
precondition(rendered.completions.count == 1 && rendered.completions[0].completedBy == me)
precondition(rendered.completions[0].id == 1 && checked.version != list.version)
precondition(!store.saveVisualChecklist(account:me,peer:other,todo:media(),replacing:message,expected:list.version))
precondition(store.saveVisualChecklist(account:me,peer:other,todo:media([2,1,3],title:"Завтра"),replacing:message,expected:checked.version))
let encoded = try! JSONEncoder().encode(store.values)
store.values = try! JSONDecoder().decode([String:Profile].self,from:encoded)
let edited = read()[0]
precondition(edited.title == "Завтра" && edited.id == list.id && edited.date == list.date && edited.tasks.count == 3)
precondition(edited.tasks[1].checkedAt == checked.tasks[0].checkedAt)
precondition(store.checkVisualTask(account:me,message:message,task:1,checked:false))
precondition(read()[0].media(author:me).completions.isEmpty)
store.writable = false
let before = store.values
precondition(!store.deleteVisualChecklist(account:me,message:message))
precondition(!store.saveVisualChecklist(account:me,peer:other,todo:media()))
precondition(!store.checkVisualTask(account:me,message:message,task:2,checked:true))
precondition(before == store.values)
store.writable = true
for id:Int32 in [1,3] { precondition(store.deleteVisualChecklist(account:me,message:message,task:id)) }
precondition(!store.deleteVisualChecklist(account:me,message:message,task:2))
store.values["10001"]!.premium = false
precondition(!store.checkVisualTask(account:me,message:message,task:2,checked:true))
precondition(!store.saveVisualChecklist(account:me,peer:other,todo:media()))
precondition(store.deleteVisualChecklist(account:me,message:message))
precondition(read().isEmpty && read(group).count == 1 && read(channel).count == 1)
precondition(VisualGramChecklist.decode(Data([0,2])) == nil)
print("PASS: local checklist creation, private/group/saved chats, validation, isolation, toggle, edit, stale versions, persistence, failed writes, deletion")
'''


def source():
    file = Path(__file__).resolve().parents[1] / 'native/VisualGramPremiumTodos.swift'
    return STUBS + '\n'.join(s for s in file.read_text(encoding='utf8').splitlines() if not s.startswith('import ')) + '\n' + CHECKS


if __name__ == '__main__':
    with tempfile.TemporaryDirectory() as tmp:
        test = Path(tmp) / 'Lists.swift'
        test.write_text(source(), encoding='utf8')
        out = Path(tmp) / 'test'
        subprocess.run(['swiftc', '-swift-version', '5', '-warnings-as-errors', str(test), '-o', str(out)], check=True)
        subprocess.run([str(out)], check=True)
