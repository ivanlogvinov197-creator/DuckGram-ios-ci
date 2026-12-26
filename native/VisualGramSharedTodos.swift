import Foundation
import Postbox

extension VisualGramChatSnapshot {
    func media(_ event: VisualGramChatEvent, account: PeerId, peer: PeerId) -> TelegramMediaTodo? {
        guard let list = lists[event.id] else { return nil }
        let completions = list.items.compactMap { item -> TelegramMediaTodo.Completion? in
            guard let done = event.body.done?[String(item.id)], done.count == 2,
                  done[0] == pair.account || done[0] == pair.peer,
                  let date = Int32(exactly: done[1]), date > 0 else { return nil }
            return .init(id: item.id, date: date, completedBy: done[0] == pair.account ? account : peer)
        }
        return TelegramMediaTodo(flags: [.othersCanComplete], text: list.title, textEntities: [], items: list.items.map {
            .init(text: $0.text, entities: [], id: $0.id)
        }, completions: completions)
    }
}

extension VisualGramSharedChat {
    // Existing device-only lists are never uploaded, including after an edit.
    public func save(account: PeerId, peer: PeerId, todo: TelegramMediaTodo, replacing: MessageId? = nil,
                     expected: UInt32? = nil, share: Bool, failure: @escaping () -> Void) -> Bool {
        if !share {
            return VisualGramLocalAppearance.shared.saveVisualChecklist(account: account, peer: peer, todo: todo,
                replacing: replacing, expected: expected)
        }
        guard canSend(account, peer), let state = snapshot(account, peer) else { return false }
        var key = Self.nonce()
        var version: UInt32 = 0
        if let replacing {
            guard replacing.peerId == peer, let item = state.item(replacing), item.kind == "todo",
                  item.sender == state.pair.account, item.version == expected else { return false }
            key = item.key
            version = item.version
        }
        let list = VisualGramChatList(title: todo.text, items: todo.items.map { .init(id: $0.id, text: $0.text) })
        guard let body = list.sealed(key: state.key, sender: state.pair.account, event: key) else { return false }
        state.send("todo", key: key, body: body, version: version, failure: failure)
        return true
    }

    public func check(account: PeerId, message: MessageId, task: Int32, checked: Bool, failure: @escaping () -> Void) -> Bool {
        guard let state = snapshot(account, message.peerId), let event = state.item(message) else {
            return VisualGramLocalAppearance.shared.checkVisualTask(account: account, message: message, task: task, checked: checked)
        }
        guard event.kind == "todo", event.body.tasks?.contains(task) == true else { return false }
        state.send("check", key: event.key, body: ["id": event.id, "task": task, "checked": checked],
                   version: event.version, failure: failure)
        return true
    }

    public func remove(account: PeerId, message: MessageId, expected: UInt32, task: Int32? = nil,
                       failure: @escaping () -> Void) -> Bool {
        guard let state = snapshot(account, message.peerId), let event = state.item(message) else {
            return VisualGramLocalAppearance.shared.deleteVisualChecklist(account: account, message: message, task: task)
        }
        guard event.sender == state.pair.account, event.version == expected else { return false }
        if let task {
            guard canSend(account, message.peerId), let list = state.lists[event.id],
                  list.items.contains(where: { $0.id == task }) else { return false }
            let updated = VisualGramChatList(title: list.title, items: list.items.filter { $0.id != task })
            guard let body = updated.sealed(key: state.key, sender: event.sender, event: event.key) else { return false }
            state.send("todo", key: event.key, body: body, version: event.version, failure: failure)
        } else {
            state.send("remove", key: event.key, body: ["id": event.id], version: event.version, failure: failure)
        }
        return true
    }
}
