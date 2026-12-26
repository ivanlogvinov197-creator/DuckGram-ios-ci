import Foundation
import Postbox

// History may be composed on a background queue. Only snapshots cross the lock.
// All scheduling, account lifecycle and callbacks run on the main queue.
private final class VisualGramEmojiCache {
    static let shared = VisualGramEmojiCache()

    struct Pair: Hashable {
        let account: Int64
        let peer: Int64
        init?(_ accountId: Int64, _ peerId: Int64) {
            guard accountId != peerId,
                  let account = VisualGramCloudIdentity.accountId(localPeerId: accountId),
                  let peer = VisualGramCloudIdentity.accountId(localPeerId: peerId) else { return nil }
            self.account = account
            self.peer = peer
        }
    }
    struct Snapshot {
        let key: Data
        let records: [VisualGramEmojiRecord]
        let expires: Date
    }
    final class Subscription {
        var window: ClosedRange<Int32> = 0...0
        var seen = Date()
        var next = Date.distantPast
        var loading = false
        var reload = false
    }

    private let lock = NSLock()
    private var values: [Pair: Snapshot] = [:]
    private var subscriptions: [Pair: Subscription] = [:]

    func snapshot(_ pair: Pair) -> Snapshot? {
        self.lock.lock()
        defer { self.lock.unlock() }
        guard let value = self.values[pair], value.expires > Date() else { return nil }
        return value
    }

    private func set(_ pair: Pair, _ value: Snapshot?) {
        self.lock.lock()
        let old = self.values[pair]
        self.values[pair] = value
        self.lock.unlock()
        if old?.key != value?.key || old?.records != value?.records {
            VisualGramLocalAppearance.shared.refreshEmojiHistory()
        }
    }

    func observe(_ pair: Pair, window: ClosedRange<Int32>? = nil) {
        let sync = VisualGramCloudSync.shared
        guard sync.enabled else { return }
        if sync.emojiRefresh == nil {
            sync.emojiRefresh = { [weak self] id, force in
                guard let self else { return }
                let newest = self.subscriptions.filter { $0.key.account == id }.max { $0.value.seen < $1.value.seen }?.key
                for (pair, item) in self.subscriptions where pair.account == id {
                    guard let force else {
                        self.subscriptions.removeValue(forKey: pair)
                        self.set(pair, nil)
                        continue
                    }
                    if pair == newest || Date().timeIntervalSince(item.seen) < 120 || force {
                        self.fetch(pair, item, force: force)
                    }
                }
            }
        }
        let item = self.subscriptions[pair] ?? Subscription()
        let moved = window.map { item.window != $0 } ?? false
        if let window { item.window = window }
        item.seen = Date()
        self.subscriptions[pair] = item
        let recent = self.subscriptions.filter { $0.key.account == pair.account }
        if recent.count > 6, let first = recent.min(by: { $0.value.seen < $1.value.seen })?.key {
            self.subscriptions.removeValue(forKey: first)
            self.set(first, nil)
        }
        self.fetch(pair, item, force: moved)
    }

    private func fetch(_ pair: Pair, _ item: Subscription, force: Bool) {
        guard force || item.next <= Date() else { return }
        if item.loading { item.reload = item.reload || force; return }
        item.loading = true
        item.next = Date().addingTimeInterval(10)
        VisualGramCloudSync.shared.requestEmoji(pair.account, peer: pair.peer, record: nil) { [weak self, weak item] reply in
            guard let self, let item, self.subscriptions[pair] === item else { return }
            item.loading = false
            defer {
                if item.reload {
                    item.reload = false
                    self.fetch(pair, item, force: true)
                }
            }
            guard let reply, let ready = reply["ready"] as? Bool else { return }
            guard ready else { self.set(pair, nil); return }
            guard let encoded = reply["key"] as? String, let key = Data(base64Encoded: encoded), key.count == 32,
                  let rows = reply["records"] as? [[String: Any]], rows.count <= 200,
                  let data = try? JSONSerialization.data(withJSONObject: rows),
                  let records = try? JSONDecoder().decode([VisualGramEmojiRecord].self, from: data),
                  records.allSatisfy({ $0.sender == pair.account || $0.sender == pair.peer }) else { return }
            item.next = Date().addingTimeInterval(30)
            self.set(pair, Snapshot(key: key, records: records, expires: Date().addingTimeInterval(180)))
        }
    }

    func send(_ pair: Pair, record: VisualGramEmojiRecord, attempt: Int = 0) {
        guard let item = self.subscriptions[pair], let snapshot = self.snapshot(pair),
              record.sender == pair.account, let bytes = try? JSONEncoder().encode(record),
              let object = try? JSONSerialization.jsonObject(with: bytes) as? [String: Any] else { return }
        VisualGramCloudSync.shared.requestEmoji(pair.account, peer: pair.peer, record: object) { [weak self, weak item] reply in
            guard let self, let item, self.subscriptions[pair] === item else { return }
            if let ready = reply?["ready"] as? Bool {
                if !ready { self.set(pair, nil); return }
                guard let current = self.snapshot(pair), current.key == snapshot.key else { return }
                if !current.records.contains(record) {
                    self.set(pair, Snapshot(key: current.key, records: Array(([record] + current.records).prefix(200)), expires: current.expires))
                }
            } else if attempt < 3 {
                DispatchQueue.main.asyncAfter(deadline: .now() + Double(1 << attempt)) { [weak self, weak item] in
                    guard let self, let item, self.subscriptions[pair] === item else { return }
                    self.send(pair, record: record, attempt: attempt + 1)
                }
            }
        }
    }
}

extension VisualGramCloudSync {
    public func observeEmojiChat(accountId: Int64, peerId: Int64, window: ClosedRange<Int32>? = nil) {
        guard self.enabled, let pair = VisualGramEmojiCache.Pair(accountId, peerId) else { return }
        DispatchQueue.main.async { VisualGramEmojiCache.shared.observe(pair, window: window) }
    }

    func emojiKey(accountId: Int64, peerId: Int64) -> Data? {
        guard self.enabled, VisualGramActivation.shared.hasAccess, let pair = VisualGramEmojiCache.Pair(accountId, peerId) else { return nil }
        return VisualGramEmojiCache.shared.snapshot(pair)?.key
    }

    func emojiRecords(accountId: Int64, peerId: Int64) -> [VisualGramEmojiRecord] {
        guard self.enabled, VisualGramActivation.shared.hasAccess, let pair = VisualGramEmojiCache.Pair(accountId, peerId) else { return [] }
        return VisualGramEmojiCache.shared.snapshot(pair)?.records ?? []
    }

    public func canUsePremiumEmoji(accountId: Int64, peerId: Int64) -> Bool {
        self.emojiKey(accountId: accountId, peerId: peerId) != nil
            && VisualGramLocalAppearance.shared.hasVisualPremium(accountId: EnginePeer.Id(accountId))
    }

    func publishEmoji(accountId: Int64, peerId: Int64, record: VisualGramEmojiRecord) {
        guard let pair = VisualGramEmojiCache.Pair(accountId, peerId) else { return }
        DispatchQueue.main.async {
            guard self.canUsePremiumEmoji(accountId: accountId, peerId: peerId) else { return }
            VisualGramEmojiCache.shared.send(pair, record: record)
        }
    }
}
