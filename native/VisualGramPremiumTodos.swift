import Foundation
import Postbox

/// The payload stays in the protected local appearance store. It never becomes
/// a Postbox message and cannot be forwarded to Telegram or another DuckGram.
struct VisualGramChecklist: Codable {
    struct Task: Codable {
        let id: Int32
        let text: String
        let entities: [MessageTextEntity]
        var checkedAt: Int32?
    }

    let id: Int32
    let date: Int32
    var version: UInt32
    let title: String
    let entities: [MessageTextEntity]
    var tasks: [Task]

    static func supported(_ peer: PeerId) -> Bool {
        peer.namespace == Namespaces.Peer.CloudUser || peer.namespace == Namespaces.Peer.CloudGroup || peer.namespace == Namespaces.Peer.CloudChannel
    }

    static func decode(_ data: Data?) -> [Self]? {
        guard let data else { return [] }
        guard let lists = try? JSONDecoder().decode([Self].self, from: data),
              Set(lists.map(\.id)).count == lists.count, lists.allSatisfy({ $0.valid }) else { return nil }
        return lists
    }

    private static func validText(_ text: String, _ entities: [MessageTextEntity]) -> Bool {
        let size = text.utf16.count
        return (1...4096).contains(size) && !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && entities.allSatisfy { $0.range.lowerBound >= 0 && !$0.range.isEmpty && $0.range.upperBound <= size }
    }

    var valid: Bool {
        self.id > 0 && self.date > 0 && Self.validText(self.title, self.entities)
            && (1...256).contains(self.tasks.count) && Set(self.tasks.map(\.id)).count == self.tasks.count
            && self.tasks.allSatisfy { Self.validText($0.text, $0.entities) }
    }

    func media(author: PeerId) -> TelegramMediaTodo {
        TelegramMediaTodo(flags: .init(), text: self.title, textEntities: self.entities, items: self.tasks.map {
            .init(text: $0.text, entities: $0.entities, id: $0.id)
        }, completions: self.tasks.compactMap { task -> TelegramMediaTodo.Completion? in
            guard let time = task.checkedAt else { return nil }
            return .init(id: task.id, date: time, completedBy: author)
        })
    }
}

extension VisualGramLocalAppearance {
    private func mutateChecklists(account: PeerId, peer: PeerId, allowRemoval: Bool = false, change: (inout [VisualGramChecklist]) -> Bool) -> Bool {
        guard VisualGramChecklist.supported(peer) else { return false }
        let owner = String(account.toInt64())
        let key = String(peer.toInt64())
        var changed = false
        let saved = self.updateValues(recordOperations: false) { values in
            guard var profile = values[owner], profile.enabled, profile.premium || allowRemoval else { return }
            var chats = profile.premiumChecklists ?? [:]
            guard var lists = VisualGramChecklist.decode(chats[key]), change(&lists) else { return }
            if lists.isEmpty {
                chats.removeValue(forKey: key)
            } else {
                guard let data = try? JSONEncoder().encode(lists) else { return }
                chats[key] = data
            }
            profile.premiumChecklists = chats.isEmpty ? nil : chats
            values[owner] = profile
            changed = true
        }
        return saved && changed
    }

    public func saveVisualChecklist(account: PeerId, peer: PeerId, todo: TelegramMediaTodo, replacing: MessageId? = nil, expected: UInt32? = nil) -> Bool {
        return self.mutateChecklists(account: account, peer: peer) { lists in
            let date = Int32(clamping: Int64(Date().timeIntervalSince1970))
            let tasks = todo.items.map { VisualGramChecklist.Task(id: $0.id, text: $0.text, entities: $0.entities) }
            if let replacing {
                guard replacing.peerId == peer, replacing.namespace == Int32.max - 42,
                      let index = lists.firstIndex(where: { $0.id == replacing.id }), lists[index].version == expected else { return false }
                let old = lists[index]
                var next = VisualGramChecklist(id: old.id, date: old.date, version: old.version &+ 1, title: todo.text, entities: todo.textEntities, tasks: tasks)
                guard next.valid else { return false }
                for i in next.tasks.indices {
                    let id = next.tasks[i].id
                    next.tasks[i].checkedAt = old.tasks.first(where: { $0.id == id })?.checkedAt
                }
                lists[index] = next
            } else {
                // Local gifts, GRAM and paid messages use negative IDs.
                var id = Int32.random(in: 1 ..< Int32.max)
                while lists.contains(where: { $0.id == id }) { id = Int32.random(in: 1 ..< Int32.max) }
                let next = VisualGramChecklist(id: id, date: date, version: 1, title: todo.text, entities: todo.textEntities, tasks: tasks)
                guard next.valid else { return false }
                lists.append(next)
            }
            return true
        }
    }

    public func checkVisualTask(account: PeerId, message: MessageId, task: Int32, checked: Bool) -> Bool {
        guard message.namespace == Int32.max - 42 else { return false }
        return self.mutateChecklists(account: account, peer: message.peerId) { lists in
            guard let list = lists.firstIndex(where: { $0.id == message.id }),
                  let item = lists[list].tasks.firstIndex(where: { $0.id == task }) else { return false }
            if (lists[list].tasks[item].checkedAt != nil) != checked {
                lists[list].tasks[item].checkedAt = checked ? Int32(clamping: Int64(Date().timeIntervalSince1970)) : nil
                lists[list].version &+= 1
            }
            return true
        }
    }

    public func deleteVisualChecklist(account: PeerId, message: MessageId, task: Int32? = nil) -> Bool {
        guard message.namespace == Int32.max - 42 else { return false }
        return self.mutateChecklists(account: account, peer: message.peerId, allowRemoval: true) { lists in
            guard let index = lists.firstIndex(where: { $0.id == message.id }) else { return false }
            if let task {
                guard lists[index].tasks.count > 1, let item = lists[index].tasks.firstIndex(where: { $0.id == task }) else { return false }
                lists[index].tasks.remove(at: item)
                lists[index].version &+= 1
            } else {
                lists.remove(at: index)
            }
            return true
        }
    }
}
