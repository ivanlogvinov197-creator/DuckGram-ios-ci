import Foundation
import CryptoKit
import Postbox
import SwiftSignalKit

// Only this small wire format crosses accounts. In particular no Postbox
// objects, arbitrary download locations, text of Telegram messages or files.
struct VisualGramChatEvent: Decodable, Equatable {
    struct Body: Decodable, Equatable {
        let file: Int64?
        let pack: Int64?
        let hash: Int64?
        let values: [String]?
        let tasks: [Int32]?
        let done: [String: [Int64]]?
        let box: Data?
    }
    let id: Int32
    let sender: Int64
    let kind: String
    let key: String
    let date: Int32
    let version: UInt32
    let body: Body

    var messageId: Int32 { 2_000_000_000 + id }
    var valid: Bool {
        guard id > 0, id < 147_483_647, version > 0, date > 0, sender > 0,
              key.utf8.count == (kind == "effect" || kind == "reaction" ? 64 : 32),
              key.allSatisfy({ $0.isHexDigit }) else { return false }
        switch kind {
        case "sticker": return (body.file ?? 0) > 0 && (body.pack ?? 0) > 0 && body.hash != nil
        case "effect": return (body.file ?? 0) > 0
        case "reaction":
            guard let values = body.values, values.count <= 3, Set(values).count == values.count else { return false }
            return values.allSatisfy { value in
                if value.first == "c" { return (Int64(value.dropFirst()) ?? 0) > 0 }
                return value.first == "b" && value.count == 2 && value.utf8.count <= 96
            }
        case "todo":
            guard let tasks = body.tasks, let box = body.box else { return false }
            return (1...256).contains(tasks.count) && Set(tasks).count == tasks.count && (29...24576).contains(box.count)
        default: return false
        }
    }
}

struct VisualGramChatPair: Hashable {
    let account: Int64
    let peer: Int64

    static func pair(_ account: PeerId, _ peer: PeerId) -> Self? {
        guard account.namespace == Namespaces.Peer.CloudUser, peer.namespace == Namespaces.Peer.CloudUser,
              account != peer, let a = VisualGramCloudIdentity.accountId(localPeerId: account.toInt64()),
              let p = VisualGramCloudIdentity.accountId(localPeerId: peer.toInt64()) else { return nil }
        return Self(account: a, peer: p)
    }
}

struct VisualGramChatList: Codable {
    struct Item: Codable {
        let id: Int32
        let text: String
    }
    let title: String
    let items: [Item]

    var valid: Bool {
        func check(_ s: String) -> Bool {
            (1...4096).contains(s.utf16.count) && !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        return check(title) && (1...256).contains(items.count) && Set(items.map(\.id)).count == items.count
            && items.allSatisfy { check($0.text) }
    }

    // This is separate from the private backup key. The service derives the
    // pair secret too; this is not Telegram Secret Chat / E2E encryption.
    static func secret(_ key: Data) -> SymmetricKey {
        SymmetricKey(data: SHA256.hash(data: Data("duckgram-todo-v1".utf8) + key))
    }
    static func aad(_ sender: Int64, _ key: String) -> Data {
        Data("todo:\(sender):\(key)".utf8)
    }
    func sealed(key: Data, sender: Int64, event: String) -> [String: Any]? {
        guard valid, let data = try? JSONEncoder().encode(self), data.count <= 24548,
              let box = try? AES.GCM.seal(data, using: Self.secret(key), authenticating: Self.aad(sender, event)),
              let bytes = box.combined else { return nil }
        return ["tasks": items.map(\.id), "box": bytes.base64EncodedString()]
    }
    static func open(_ event: VisualGramChatEvent, key: Data) -> Self? {
        guard let bytes = event.body.box, let box = try? AES.GCM.SealedBox(combined: bytes),
              let plain = try? AES.GCM.open(box, using: secret(key), authenticating: aad(event.sender, event.key)),
              let list = try? JSONDecoder().decode(Self.self, from: plain), list.valid,
              list.items.map(\.id) == event.body.tasks else { return nil }
        return list
    }
}

struct VisualGramChatSnapshot {
    let pair: VisualGramChatPair
    let key: Data
    let events: [VisualGramChatEvent]
    let lists: [Int32: VisualGramChatList]
    let expires: Date

    func item(_ message: MessageId) -> VisualGramChatEvent? {
        guard message.namespace == Int32.max - 42 else { return nil }
        return events.first { ($0.kind == "todo" || $0.kind == "sticker") && $0.messageId == message.id }
    }

    func send(_ kind: String, key: String, body: [String: Any], version: UInt32 = 0,
              failure: @escaping () -> Void = {}, accepted: @escaping (UInt32) -> Void = { _ in }) {
        let record: [String: Any] = ["kind": kind, "key": key, "body": body, "version": version]
        DispatchQueue.main.async {
            let sync = VisualGramCloudSync.shared
            guard VisualGramSharedChat.shared.current(self.pair)?.key == self.key else { failure(); return }
            sync.requestEmoji(self.pair.account, peer: self.pair.peer, record: record, sharedChat: true) { reply in
                // Fetch even on a revision conflict: show the newest server state.
                if reply?["ready"] as? Bool == true {
                    accepted((reply?["version"] as? NSNumber)?.uint32Value ?? (version &+ 1))
                } else { failure() }
                VisualGramSharedChat.shared.refetch?(self.pair)
            }
        }
    }
}

public final class VisualGramSharedChat {
    public static let shared = VisualGramSharedChat()
    private static let capacity = 5000
    private static let pageSize = 200

    // Round outwards so small scrolls can reuse the same page. The renderer
    // still uses exact message times. A blocked chat has no visible window.
    public static func historyWindow(start: Int32?, end: Int32?, allowed: Bool) -> ClosedRange<Int32> {
        guard allowed else { return 0...0 }
        let low = max(0, Int64(start ?? 0) / 3600 * 3600)
        let high = (Int64(end ?? Int32.max) / 3600 + 1) * 3600 - 1
        return Int32(clamping: low)...Int32(clamping: max(low, high))
    }

    func inventory(_ pair: VisualGramChatPair, window: ClosedRange<Int32>) -> [String: Any] {
        lock.lock()
        let previous = snapshots[pair]
        lock.unlock()
        let known = previous?.events.map { [UInt32($0.id), $0.version] } ?? []
        return ["known": known, "start": window.lowerBound, "end": window.upperBound]
    }
    private let lock = NSLock()
    private var snapshots: [VisualGramChatPair: VisualGramChatSnapshot] = [:]
    private var files: [VisualGramChatPair: [Int64: TelegramMediaFile]] = [:]
    private var loading: [VisualGramChatPair: [Int64: MetaDisposable]] = [:]
    private var retry: [VisualGramChatPair: [Int64: Date]] = [:]
    private final class ReactionEdit {
        var values: [String]
        var version: UInt32
        var busy = false
        init(_ values: [String], _ version: UInt32) {
            self.values = values
            self.version = version
        }
    }
    // Both gesture handlers run on the main queue. Coalesce taps until the
    // preceding write has a revision, without publishing old local selections.
    private var edits: [VisualGramChatPair: [String: ReactionEdit]] = [:]
    var refetch: ((VisualGramChatPair) -> Void)?

    func selection(_ state: VisualGramChatSnapshot, key: String) -> [String] {
        if let edit = edits[state.pair]?[key] { return edit.values }
        return state.events.first { $0.kind == "reaction" && $0.sender == state.pair.account && $0.key == key }?.body.values ?? []
    }

    func select(_ state: VisualGramChatSnapshot, key: String, values: [String]) {
        let pair = state.pair
        let existing = state.events.first { $0.kind == "reaction" && $0.sender == pair.account && $0.key == key }
        let edit = edits[pair]?[key] ?? ReactionEdit(values, existing?.version ?? 0)
        edits[pair, default: [:]][key] = edit
        edit.values = values
        if edit.busy { return }
        edit.busy = true
        state.send("reaction", key: key, body: ["values": values], version: edit.version, failure: { [weak self] in
            if self?.edits[pair]?[key] === edit { self?.edits[pair]?[key] = nil }
        }, accepted: { [weak self] version in
            guard let self, self.edits[pair]?[key] === edit else { return }
            edit.busy = false
            edit.version = version
            if edit.values != values { self.select(state, key: key, values: edit.values) }
        })
    }

    @discardableResult
    func install(_ pair: VisualGramChatPair, key: Data?, rows: [[String: Any]]?, removed: [Int32]? = nil) -> Bool {
        lock.lock()
        let old = snapshots[pair]
        lock.unlock()
        var next: VisualGramChatSnapshot?
        var advanced = false
        if let key, let rows, rows.count <= Self.pageSize,
           let data = try? JSONSerialization.data(withJSONObject: rows),
           let decoded = try? JSONDecoder().decode([VisualGramChatEvent].self, from: data) {
            // A legacy reply replaces the snapshot. A delta only replaces
            // changed IDs and evicts deleted, expired or out-of-window rows.
            let prior = removed != nil && old?.key == key ? old : nil
            let evicted = Set(removed ?? [])
            var lists = prior?.lists ?? [:]
            for id in evicted { lists[id] = nil }
            var updates: [Int32: VisualGramChatEvent] = [:]
            for event in decoded {
                guard event.valid, event.sender == pair.account || event.sender == pair.peer,
                      !evicted.contains(event.id), updates[event.id] == nil else { continue }
                if event.kind == "todo" {
                    guard let value = VisualGramChatList.open(event, key: key) else { continue }
                    lists[event.id] = value
                }
                updates[event.id] = event
            }
            var events = prior?.events ?? []
            if !updates.isEmpty || !evicted.isEmpty {
                events.removeAll { updates[$0.id] != nil || evicted.contains($0.id) }
                events.append(contentsOf: updates.values)
                events.sort { $0.id > $1.id }
                guard events.count <= Self.capacity else { return false }
                advanced = !updates.isEmpty && old?.events != events
            }
            next = VisualGramChatSnapshot(pair: pair, key: key, events: events, lists: lists, expires: Date().addingTimeInterval(180))
        }
        let validFiles = Set(next?.events.filter { $0.kind == "sticker" }.compactMap { $0.body.file } ?? [])
        lock.lock()
        snapshots[pair] = next
        files[pair] = next == nil ? nil : files[pair]?.filter { validFiles.contains($0.key) }
        lock.unlock()
        if next == nil {
            edits.removeValue(forKey: pair)
            loading.removeValue(forKey: pair)?.values.forEach { $0.dispose() }
            retry.removeValue(forKey: pair)
        } else if let pending = edits[pair], let next {
            for event in next.events where event.kind == "reaction" && event.sender == pair.account {
                if let edit = pending[event.key], !edit.busy, event.version >= edit.version {
                    edits[pair]?[event.key] = nil
                }
            }
        }
        if old?.events != next?.events || old?.key != next?.key {
            VisualGramLocalAppearance.shared.refreshEmojiHistory()
        }
        return advanced
    }

    func current(_ pair: VisualGramChatPair) -> VisualGramChatSnapshot? {
        lock.lock()
        defer { lock.unlock() }
        guard let snapshot = snapshots[pair], snapshot.expires > Date() else { return nil }
        return snapshot
    }

    func snapshot(_ account: PeerId, _ peer: PeerId) -> VisualGramChatSnapshot? {
        guard let pair = VisualGramChatPair.pair(account, peer),
              let key = VisualGramCloudSync.shared.emojiKey(accountId: account.toInt64(), peerId: peer.toInt64()),
              let value = current(pair), value.key == key else { return nil }
        return value
    }

    public func canSend(_ account: PeerId, _ peer: PeerId?) -> Bool {
        guard let peer, snapshot(account, peer) != nil else { return false }
        return VisualGramLocalAppearance.shared.hasVisualPremium(accountId: account)
    }

    public func owner(account: PeerId, message: MessageId) -> Bool? {
        guard let state = snapshot(account, message.peerId), let event = state.item(message) else { return nil }
        return event.sender == state.pair.account
    }

    func sticker(_ pair: VisualGramChatPair, id: Int64) -> TelegramMediaFile? {
        lock.lock()
        defer { lock.unlock() }
        return files[pair]?[id]
    }

    private func remember(_ pair: VisualGramChatPair, file: TelegramMediaFile) {
        lock.lock()
        files[pair, default: [:]][file.fileId.id] = file
        lock.unlock()
    }

    public func sendSticker(account: PeerId, peer: PeerId, file: TelegramMediaFile, failure: @escaping () -> Void) -> Bool {
        guard file.isPremiumSticker, canSend(account, peer), let state = snapshot(account, peer) else { return false }
        for attribute in file.attributes {
            if case let .Sticker(_, reference, _) = attribute, case let .id(id, hash)? = reference {
                remember(state.pair, file: file)
                state.send("sticker", key: Self.nonce(), body: ["file": file.fileId.id, "pack": id, "hash": hash], failure: failure)
                return true
            }
        }
        return false
    }

    // Resolve only the requested premium stickers from Telegram's pack. Never
    // deserialize a file or make a request to a URL supplied by the other user.
    func resolve(_ state: VisualGramChatSnapshot, engine: TelegramEngine) {
        DispatchQueue.main.async { [weak self, weak engine] in
            guard let self, let engine, let fresh = self.current(state.pair), fresh.key == state.key else { return }
            let pair = fresh.pair
            for event in fresh.events where event.kind == "sticker" {
                if (self.loading[pair]?.count ?? 0) >= 3 { break }
                guard let id = event.body.file, let pack = event.body.pack, let hash = event.body.hash,
                      self.sticker(pair, id: id) == nil, self.loading[pair]?[pack] == nil,
                      (self.retry[pair]?[pack] ?? .distantPast) < Date() else { continue }
                let disposable = MetaDisposable()
                self.loading[pair, default: [:]][pack] = disposable
                self.retry[pair, default: [:]][pack] = Date().addingTimeInterval(60)
                disposable.set((engine.stickers.loadedStickerPack(reference: .id(id: pack, accessHash: hash), forceActualized: false)
                    |> deliverOnMainQueue).start(next: { [weak self] result in
                        guard let self, let latest = self.current(pair), case let .result(_, items, _) = result else { return }
                        let ids = Set(latest.events.filter { $0.kind == "sticker" && $0.body.pack == pack }.compactMap { $0.body.file })
                        var changed = false
                        for item in items where ids.contains(item.file.fileId.id) {
                            let file = item.file._parse()
                            if file.isPremiumSticker {
                                self.remember(pair, file: file)
                                changed = true
                            }
                        }
                        if changed {
                            if ids.allSatisfy({ self.sticker(pair, id: $0) != nil }) { self.retry[pair]?[pack] = nil }
                            VisualGramLocalAppearance.shared.refreshEmojiHistory()
                        }
                    }, completed: { [weak self, weak engine] in
                        guard let self, self.loading[pair]?[pack] === disposable else { return }
                        self.loading[pair]?[pack] = nil
                        if let engine, let latest = self.current(pair) { self.resolve(latest, engine: engine) }
                    }))
            }
        }
    }

    static func nonce() -> String { UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased() }
}
