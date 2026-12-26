import Foundation
import CryptoKit

/// Cloud APIs use Telegram user IDs; local storage uses Postbox's packed PeerId.
public enum VisualGramCloudIdentity {
    public static func accountId(localPeerId: Int64) -> Int64? {
        guard localPeerId > 0 else { return nil }
        let packed = UInt64(localPeerId)
        guard ((packed >> 32) & 7) == 0 else { return nil }
        let raw = (packed & 0xffff_ffff) | ((packed >> 35) << 32)
        guard raw > 0, raw < (1 << 52) else { return nil }
        return Int64(raw)
    }
    public static func localPeerId(accountId: Int64) -> Int64? {
        guard accountId > 0, accountId < (1 << 52) else { return nil }
        let raw = UInt64(accountId)
        return Int64((raw & 0xffff_ffff) | ((raw >> 32) << 35))
    }
}

// The durable list protects saved accounts from foreign-profile cleanup. It is
// not proof of a current login. Keep inactive profile keys separate and private.
enum VisualGramInactiveProfiles {
    private static let lock = NSLock()
    private static var keys = Set<String>()
    static func snapshot() -> Set<String> {
        lock.lock()
        defer { lock.unlock() }
        return keys
    }
    static func update(_ account: Int64, active: Bool) {
        guard let local = VisualGramCloudIdentity.localPeerId(accountId: account) else { return }
        lock.lock()
        if active { keys.remove(String(local)) }
        else { keys.insert(String(local)) }
        lock.unlock()
    }
}

// Three-way merge: unchanged local fields accept the server; local edits/deletions
// win concurrent edits. Stable-id arrays merge item by item, keeping remote additions.
enum VisualGramCloudMerge {
    static func equal(_ a: Any?, _ b: Any?) -> Bool {
        switch (a, b) {
        case (nil, nil): return true
        case let (left?, right?): return (left as? NSObject)?.isEqual(right) == true
        default: return false
        }
    }
    static func merge(base: Any?, local: Any?, remote: Any?) -> Any? {
        if equal(local, base) { return remote }
        if equal(remote, base) || equal(local, remote) { return local }
        guard let local else { return nil }
        if let l = local as? [String: Any], let r = remote as? [String: Any] {
            let b = base as? [String: Any] ?? [:]
            var result: [String: Any] = [:]
            for key in Set(l.keys).union(r.keys).union(b.keys) {
                result[key] = merge(base: b[key], local: l[key], remote: r[key])
            }
            return result
        }
        func indexed(_ value: Any?) -> (keys: [String], values: [String: Any])? {
            guard let array = value as? [[String: Any]] else { return nil }
            var keys: [String] = []; var values: [String: Any] = [:]
            for item in array {
                let id: String?
                if let value = item["localIdentifier"] as? String { id = "local:" + value }
                else if let value = item["id"] as? String { id = "id:" + value }
                else if let value = item["id"] as? NSNumber { id = "number:" + value.stringValue }
                else if let value = item["name"] as? String { id = "name:" + value }
                else { id = nil }
                guard let id, values[id] == nil else { return nil }
                keys.append(id); values[id] = item
            }
            return (keys, values)
        }
        if let l = indexed(local), let r = indexed(remote), let b = indexed(base ?? [[String: Any]]()) {
            var keys = l.keys
            for key in r.keys where l.values[key] == nil { keys.append(key) }
            return keys.compactMap { merge(base: b.values[$0], local: l.values[$0], remote: r.values[$0]) }
        }
        // Scalar arrays include persisted Set<String> hide markers and ordered IDs.
        // Keep local order, merge remote additions, and retain either side's deletions.
        func scalarIndex(_ value: Any?) -> (keys: [String], values: [String: Any])? {
            guard let array = value as? [Any] else { return nil }
            var keys: [String] = []; var values: [String: Any] = [:]
            for item in array {
                if let string = item as? String {
                    let key = "s:" + string
                    guard values[key] == nil else { return nil }
                    keys.append(key); values[key] = item
                    continue
                }
                guard item is NSNumber,
                      let encoded = try? JSONSerialization.data(withJSONObject: [item], options: [.sortedKeys]),
                      let key = String(data: encoded, encoding: .utf8), values[key] == nil else { return nil }
                keys.append(key); values[key] = item
            }
            return (keys, values)
        }
        if let l = scalarIndex(local), let r = scalarIndex(remote), let b = scalarIndex(base ?? [Any]()) {
            var keys = l.keys
            for key in r.keys where l.values[key] == nil { keys.append(key) }
            return keys.compactMap { merge(base: b.values[$0], local: l.values[$0], remote: r.values[$0]) }
        }
        return local
    }
}

public final class VisualGramCloudSync {
    public static let shared = VisualGramCloudSync()
    public static let changed = Notification.Name("DuckGram.accountSync.changed.v1")
    public typealias Authenticator = (String, @escaping (String?) -> Void) -> Void
    private final class Account {
        let authenticate: Authenticator
        var token: String?
        var key: Data?
        var busy = false
        var preparing: Progress?
        var nextAttempt: TimeInterval = 0
        var generation = 0
        var pendingProfiles = Set<Int64>()
        var publicBusy = false
        var publicNextAttempt: TimeInterval = 0
        var publicGeneration = 0
        var publicWorkTicket = 0
        var publicWork: DispatchWorkItem?
        var disabling = false
        var needsSync = false
        var watchedProfiles: [Int64] = []
        var watchBusy = false
        var watchGeneration = 0
        var watchCursor = ""
        var emojiVersion: Int64?
        var supportsEmoji = false
        var supportsChat = false
        var supportsHistory = false
        var emojiRegistered = false
        var emojiRegistering = false
        var watchFailures = 0
        var watchWork: DispatchWorkItem?
        var giftBusy = false
        var giftGeneration = 0
        var giftFailures: [String: Int] = [:]
        var giftRetryAt: [String: TimeInterval] = [:]
        var giftWork: DispatchWorkItem?
        init(authenticate: @escaping Authenticator) { self.authenticate = authenticate }
    }
    private let backupQueue = DispatchQueue(label: "DuckGram.Backup", qos: .utility)
    private var accounts: [Int64: Account] = [:]
    // Called on the main queue. nil invalidates all in-memory data for an account.
    var emojiRefresh: ((Int64, Bool?) -> Void)?
    private var export: ((Int64) -> Data?)?
    private var install: ((Int64, Data, Data, Progress) -> Bool)?
    private var publish: ((Int64) -> [String: Any]?)?
    private var receive: ((Int64, [[String: Any]]) -> [String]?)?
    private var sent: ((Int64, String) -> Void)?
    private var giftPending: ((Int64, Int64, String) -> Bool?)?
    private var installPublic: ((Int64, [String: Any]) -> Void)?
    private var observers: [NSObjectProtocol] = []
    private var timer: Timer?
    private var pendingSave: DispatchWorkItem?
    private let defaults = UserDefaults.standard
    private var message = "Оформление сохраняется автоматически для каждого Telegram-аккаунта."
    private var outgoing: [Int64: [[String: Any]]] = [:]
    public var statusText: String { self.message }
    public var enabled: Bool {
        get { self.defaults.object(forKey: "DuckGram.accountSync.enabled.v1") as? Bool ?? true }
        set {
            guard Thread.isMainThread else { DispatchQueue.main.async { self.enabled = newValue }; return }
            let wasEnabled = self.enabled
            self.defaults.set(newValue, forKey: "DuckGram.accountSync.enabled.v1")
            self.pendingSave?.cancel()
            self.suspendRealtime()
            self.message = newValue ? "Синхронизация включена." : "Синхронизация выключена. Данные на устройстве сохранены."
            for (id, account) in self.accounts {
                self.emojiRefresh?(id, nil)
                account.emojiRegistered = false
                account.emojiRegistering = false
                account.preparing?.cancel()
                account.disabling = !newValue
                account.giftGeneration &+= 1; account.giftBusy = false
                account.giftWork?.cancel(); account.giftWork = nil
                account.publicGeneration &+= 1
                account.publicBusy = false
                account.publicWork?.cancel(); account.publicWork = nil
                if newValue {
                    account.publicNextAttempt = 0
                    if !wasEnabled { account.token = nil; account.key = nil }
                } else if account.token == nil {
                    // Retain an old device-bound token solely for retrying server opt-out.
                    account.token = self.defaults.string(forKey: "DuckGram.accountSync.deviceToken.v1.\(id)")
                }
            }
            self.notify(); self.synchronize(force: true)
        }
    }
    private init() {
        for id in self.defaults.stringArray(forKey: "DuckGram.accountSync.localAccounts.v1") ?? [] {
            if let raw = Int64(id) { VisualGramInactiveProfiles.update(raw, active: false) }
        }
        // Retire the old analytics queue without sending any of it.
        self.defaults.removeObject(forKey: "DuckGram.analytics.queue.v1")
        self.defaults.removeObject(forKey: "DuckGram.analytics.enabled.v1")
    }
    private func notify() { NotificationCenter.default.post(name: Self.changed, object: nil) }
    func configure(export: @escaping (Int64) -> Data?, install: @escaping (Int64, Data, Data, Progress) -> Bool,
                   publish: @escaping (Int64) -> [String: Any]?, receive: @escaping (Int64, [[String: Any]]) -> [String]?,
                   installPublic: @escaping (Int64, [String: Any]) -> Void, giftPending: @escaping (Int64, Int64, String) -> Bool?,
                   sent: @escaping (Int64, String) -> Void) {
        DispatchQueue.main.async { [self] in
            guard self.export == nil else { return }
            self.export = export; self.install = install; self.publish = publish; self.receive = receive; self.installPublic = installPublic; self.sent = sent
            self.giftPending = giftPending
            for name in [VisualGramActivation.changed, Notification.Name("VisualGramAppearanceSaved.v1")] {
                self.observers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                    guard let self else { return }
                    self.pendingSave?.cancel()
                    let work = DispatchWorkItem { [weak self] in self?.synchronize(force: true) }
                    self.pendingSave = work; DispatchQueue.main.asyncAfter(deadline: .now() + 2, execute: work)
                })
            }
            self.timer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in self?.synchronize() }
            self.synchronize(force: true)
        }
    }
    public func register(accountId: Int64, authenticate: @escaping Authenticator) {
        if !Thread.isMainThread { DispatchQueue.main.async { self.register(accountId: accountId, authenticate: authenticate) }; return }
        guard accountId > 0 else { return }
        var localAccounts = Set(self.defaults.stringArray(forKey: "DuckGram.accountSync.localAccounts.v1") ?? [])
        localAccounts.insert(String(accountId))
        self.defaults.set(Array(localAccounts).sorted(), forKey: "DuckGram.accountSync.localAccounts.v1")
        VisualGramInactiveProfiles.update(accountId, active: true)
        self.accounts[accountId]?.preparing?.cancel()
        self.accounts[accountId]?.publicWork?.cancel()
        self.accounts[accountId]?.watchWork?.cancel()
        self.accounts[accountId]?.giftWork?.cancel()
        self.accounts[accountId]?.generation &+= 1
        let account = Account(authenticate: authenticate)
        self.emojiRefresh?(accountId, nil)
        if !self.enabled {
            account.token = self.defaults.string(forKey: "DuckGram.accountSync.deviceToken.v1.\(accountId)")
            account.disabling = account.token != nil
        }
        self.accounts[accountId] = account
        self.synchronize(force: true)
    }
    public func unregister(accountId: Int64) {
        if !Thread.isMainThread { DispatchQueue.main.async { self.unregister(accountId: accountId) }; return }
        if self.accounts[accountId] != nil { VisualGramInactiveProfiles.update(accountId, active: false) }
        self.accounts[accountId]?.preparing?.cancel()
        self.accounts[accountId]?.publicWork?.cancel()
        self.accounts[accountId]?.watchWork?.cancel()
        self.accounts[accountId]?.giftWork?.cancel()
        self.accounts[accountId]?.generation &+= 1; self.accounts.removeValue(forKey: accountId)
        self.outgoing.removeValue(forKey: accountId)
        self.emojiRefresh?(accountId, nil)
    }
    public func observeProfile(accountId: Int64, peerId: Int64) {
        DispatchQueue.main.async {
            guard self.enabled, peerId > 0, peerId != accountId, let account = self.accounts[accountId],
                  account.pendingProfiles.count < 100 || account.pendingProfiles.contains(peerId) else { return }
            account.pendingProfiles.insert(peerId)
            // Bound the combined live response. Public snapshots can each be 2 MiB.
            account.watchedProfiles.removeAll { $0 == peerId }
            account.watchedProfiles.append(peerId)
            if account.watchedProfiles.count > 6 { account.watchedProfiles.removeFirst() }
            if account.token == nil { self.synchronize() }
            else { self.schedulePublicRead(accountId, account, after: 0.1) }
        }
    }
    func queueGift(accountId: Int64, recipient: Int64, id: String, gift: [String: Any]) {
        DispatchQueue.main.async {
            guard self.enabled, self.accounts[accountId] != nil, recipient > 0, recipient != accountId,
                  UUID(uuidString: id.hasPrefix("sent:") ? String(id.dropFirst(5)) : id) != nil else { return }
            if self.outgoing[accountId]?.contains(where: { $0["id"] as? String == id }) == true { return }
            self.outgoing[accountId, default: []].append(["id": id, "recipient": recipient, "gift": gift])
            if let account = self.accounts[accountId] {
                self.drainGifts(accountId, account)
                if account.token == nil && !account.busy { self.synchronize(force: true, only: accountId) }
            }
        }
    }
    func flushOutgoingGifts() {
        DispatchQueue.main.async {
            guard self.enabled, VisualGramActivation.shared.isForegroundForCloud else { return }
            // Export rehydrates the already persisted outbox even while a backup is busy.
            let ids = Array(self.accounts.keys)
            let export = self.export
            DispatchQueue.global(qos: .userInitiated).async {
                for id in ids where self.enabled { _ = export?(id) }
            }
        }
    }
    public func synchronize(force: Bool = false) {
        self.synchronize(force: force, only: nil)
    }
    private func synchronize(force: Bool, only target: Int64?) {
        if !Thread.isMainThread { DispatchQueue.main.async { self.synchronize(force: force, only: target) }; return }
        guard VisualGramActivation.shared.isForegroundForCloud else { return }
        for (id, account) in self.accounts where target == nil || target == id {
            if self.enabled { self.readPublicProfiles(id, account); self.startWatch(id, account); self.drainGifts(id, account) }
            if self.enabled && account.supportsEmoji { self.connectEmoji(id, account) }
            guard !account.busy else {
                if force { account.needsSync = true }
                continue
            }
            if !self.enabled {
                if account.disabling && account.token == nil {
                    account.token = self.defaults.string(forKey: "DuckGram.accountSync.deviceToken.v1.\(id)")
                }
                guard account.disabling, let token = account.token else { continue }
                account.busy = true
                self.request(id, account, "disable", ["account_token": token]) { result in
                    account.busy = false
                    if case .success = result {
                        account.disabling = false; account.token = nil; account.key = nil
                        self.defaults.removeObject(forKey: "DuckGram.accountSync.deviceToken.v1.\(id)")
                    }
                    if self.enabled {
                        // Finish the old disable request before fresh auth can re-enable it.
                        account.token = nil; account.key = nil
                        self.synchronize(force: true)
                    }
                }
                continue
            }
            guard force || ProcessInfo.processInfo.systemUptime >= account.nextAttempt else { continue }
            account.busy = true; account.nextAttempt = ProcessInfo.processInfo.systemUptime + 20
            if account.token == nil { self.authenticate(id, account) } else { self.pull(id, account, retry: 0) }
        }
    }
    private func requiresReauthentication(_ error: Error) -> Bool {
        let error = error as NSError
        return error.code == 401 || (error.code == 403 && error.userInfo["VisualGramServerError"] as? String == "sync_disabled")
    }
    private func request(_ id: Int64, _ account: Account, _ path: String, _ body: [String: Any], completion: @escaping (Result<[String: Any], Error>) -> Void) {
        let generation = account.generation
        let token = account.token
        let giftGeneration = account.giftGeneration
        let canSend = {
            guard self.accounts[id] === account, account.generation == generation else { return false }
            if path == "gift" {
                // A user can undo a transfer while the device proof is being prepared.
                guard self.enabled, account.token == token, account.giftGeneration == giftGeneration,
                      VisualGramActivation.shared.isForegroundForCloud, VisualGramActivation.shared.hasAccess,
                      let peer = body["recipient"] as? Int64, let wire = body["id"] as? String else { return false }
                let local = wire.hasPrefix("sent_") ? "sent:" + String(wire.dropFirst(5)) : wire
                return self.giftPending?(id, peer, local) == true
            }
            return !["push", "emoji", "emoji_put", "chat", "chat_put", "chat_history"].contains(path) ||
                (self.enabled && account.token == token && VisualGramActivation.shared.hasAccess && VisualGramActivation.shared.isForegroundForCloud)
        }
        VisualGramActivation.shared.cloudRequest("/v2/cloud/account/" + path, body: body, canSend: canSend) { result in
            guard self.accounts[id] === account, account.generation == generation else { return }
            completion(result)
        }
    }
    private func authenticate(_ id: Int64, _ account: Account) {
        self.stopWatch(account)
        // A late public reply from an old token must not clear a newly authenticated key.
        account.publicGeneration &+= 1
        account.publicBusy = false
        account.publicWork?.cancel(); account.publicWork = nil
        self.request(id, account, "challenge", [:]) { result in
            guard self.enabled else { account.busy = false; self.synchronize(force: true); return }
            guard case let .success(object) = result, let nonce = object["nonce"] as? String else { self.finish(id, account, result: result); return }
            let generation = account.generation
            account.authenticate(nonce) { initData in
                DispatchQueue.main.async {
                    guard self.accounts[id] === account, generation == account.generation else { return }
                    guard self.enabled else { account.busy = false; self.synchronize(force: true); return }
                    guard let initData else { self.finish(id, account, error: "Telegram не подтвердил аккаунт. Синхронизация повторится автоматически."); return }
                    self.request(id, account, "auth", ["init_data": initData]) { result in
                        guard case let .success(object) = result else { self.finish(id, account, result: result); return }
                        guard (object["account_id"] as? NSNumber)?.int64Value == id,
                              let token = object["account_token"] as? String, token.count >= 32,
                              let encoded = object["key"] as? String, let key = Data(base64Encoded: encoded), key.count == 32 else {
                            self.finish(id, account, error: "Не удалось подтвердить принадлежность аккаунта."); return
                        }
                        account.token = token; account.key = key
                        account.supportsEmoji = object["emoji_v1"] as? Bool == true
                        account.supportsChat = object["chat_v1"] as? Bool == true
                        account.supportsHistory = account.supportsChat && object["chat_history_v1"] as? Bool == true
                        account.emojiRegistered = false
                        account.emojiRegistering = false
                        if account.supportsEmoji { self.connectEmoji(id, account) }
                        // This token is also bound to the hardware-proved device on the server.
                        self.defaults.set(token, forKey: "DuckGram.accountSync.deviceToken.v1.\(id)")
                        if !self.enabled { account.busy = false; account.disabling = true; self.synchronize(force: true); return }
                        self.schedulePublicRead(id, account, after: 0)
                        self.startWatch(id, account)
                        VisualGramActivation.shared.refresh { error in
                            guard self.accounts[id] === account, generation == account.generation else { return }
                            if let error { self.finish(id, account, error: error) } else { self.pull(id, account, retry: 0) }
                        }
                    }
                }
            }
        }
    }
    private func seal(_ data: Data, key: Data, id: Int64) throws -> Data {
        guard let combined = try AES.GCM.seal(data, using: SymmetricKey(data: key), authenticating: Data("duckgram-account-v1:\(id)".utf8)).combined else { throw CocoaError(.coderInvalidValue) }; return combined
    }
    private func open(_ data: Data, key: Data, id: Int64) throws -> Data {
        try AES.GCM.open(AES.GCM.SealedBox(combined: data), using: SymmetricKey(data: key), authenticating: Data("duckgram-account-v1:\(id)".utf8))
    }
    private struct Upload {
        let cipher: Data
        let ciphertext: String
        let appearance: [String: Any]
        let savedIds: [String]
    }

    private func pull(_ id: Int64, _ account: Account, retry: Int) {
        guard self.enabled, VisualGramActivation.shared.hasAccess, let token = account.token, let key = account.key else { account.busy = false; return }
        self.startWatch(id, account)
        self.drainGifts(id, account)
        self.request(id, account, "pull", ["account_token": token]) { result in
            guard case let .success(object) = result else { self.finish(id, account, result: result); return }
            guard self.enabled, account.token == token, account.key == key,
                  let revision = object["revision"] as? NSNumber, revision.int64Value >= 0, revision.int64Value < Int64.max,
                  let export = self.export, let install = self.install, let receive = self.receive, let publish = self.publish else {
                self.finish(id, account, error: "Данные синхронизации изменились. Повторим позже.")
                return
            }
            let baselineName = "DuckGram.accountSync.base.v1.\(id)"
            let ticket = Progress(totalUnitCount: 1)
            account.preparing = ticket
            // Account and transport state stay on main. Only immutable inputs and
            // the lock-protected store callbacks cross onto the serial worker.
            self.backupQueue.async {
                let prepared = Result<Upload, Error> {
                    guard !ticket.isCancelled, let local = export(id) else { throw CocoaError(.userCancelled) }
                    let remote: Data
                    if revision.int64Value == 0 { remote = Data("{}".utf8) }
                    else {
                        guard let encoded = object["ciphertext"] as? String, let encrypted = Data(base64Encoded: encoded) else { throw CocoaError(.coderInvalidValue) }
                        remote = try self.open(encrypted, key: key, id: id)
                    }
                    let base = try self.defaults.data(forKey: baselineName).map { try self.open($0, key: key, id: id) } ?? Data("{}".utf8)
                    let b = try JSONSerialization.jsonObject(with: base), l = try JSONSerialization.jsonObject(with: local), r = try JSONSerialization.jsonObject(with: remote)
                    guard let merged = VisualGramCloudMerge.merge(base: b, local: l, remote: r) as? [String: Any] else { throw CocoaError(.coderInvalidValue) }
                    let mergedData = try JSONSerialization.data(withJSONObject: merged, options: [.sortedKeys])
                    guard mergedData.count <= 8 * 1024 * 1024 - 28, !ticket.isCancelled,
                          install(id, mergedData, local, ticket) else { throw CocoaError(.userCancelled) }
                    let deliveries = object["deliveries"] as? [[String: Any]] ?? []
                    guard !ticket.isCancelled, let savedIds = deliveries.isEmpty ? [String]() : receive(id, deliveries) else {
                        throw CocoaError(.fileWriteUnknown)
                    }
                    guard !ticket.isCancelled, let finalData = export(id), finalData.count <= 8 * 1024 * 1024 - 28,
                          let appearance = publish(id) else { throw CocoaError(.userCancelled) }
                    let cipher = try self.seal(finalData, key: key, id: id)
                    return Upload(cipher: cipher, ciphertext: cipher.base64EncodedString(), appearance: appearance, savedIds: savedIds)
                }
                DispatchQueue.main.async {
                    guard self.accounts[id] === account, account.preparing === ticket else { return }
                    account.preparing = nil
                    guard !ticket.isCancelled, self.enabled, account.token == token, account.key == key,
                          VisualGramActivation.shared.hasAccess, VisualGramActivation.shared.isForegroundForCloud,
                          case let .success(upload) = prepared else {
                        self.finish(id, account, error: "Не удалось обновить резервную копию. Повторим позже.")
                        return
                    }
                    self.request(id, account, "push", ["account_token": token, "revision": revision, "ciphertext": upload.ciphertext, "appearance": upload.appearance]) { result in
                        do {
                            let response = try result.get()
                            if response["conflict"] as? Bool == true {
                                if retry < 3 { self.pull(id, account, retry: retry + 1) } else { self.finish(id, account, error: "Другое устройство обновляет данные. Повторим позже.") }; return
                            }
                            guard (response["revision"] as? NSNumber)?.int64Value == revision.int64Value + 1 else { throw CocoaError(.coderInvalidValue) }
                            self.defaults.set(upload.cipher, forKey: baselineName)
                            self.afterPush(id, account, token: token, ack: upload.savedIds)
                        } catch {
                            if self.requiresReauthentication(error) { account.token = nil; account.key = nil }
                            self.finish(id, account, error: error.localizedDescription)
                        }
                    }
                }
            }
        }
    }
    private func afterPush(_ id: Int64, _ account: Account, token: String, ack: [String]) {
        if !ack.isEmpty {
            self.request(id, account, "ack", ["account_token": token, "ids": ack]) { result in
                guard case .success = result else { self.finish(id, account, result: result); return }
                self.finish(id, account)
                self.drainGifts(id, account)
            }
        } else { self.finish(id, account); self.drainGifts(id, account) }
    }
    private func drainGifts(_ id: Int64, _ account: Account) {
        guard self.enabled, VisualGramActivation.shared.isForegroundForCloud, VisualGramActivation.shared.hasAccess,
              !account.disabling, !account.giftBusy,
              let token = account.token, let pending = self.outgoing[id], !pending.isEmpty else { return }
        let now = ProcessInfo.processInfo.systemUptime
        let generation = account.giftGeneration
        guard var gift = pending.first(where: { (account.giftRetryAt[$0["id"] as? String ?? ""] ?? 0) <= now }),
              let sentId = gift["id"] as? String, let recipient = gift["recipient"] as? Int64 else {
            guard account.giftWork == nil, let next = account.giftRetryAt.values.min() else { return }
            let work = DispatchWorkItem { [weak self, weak account] in
                guard let self, let account, self.accounts[id] === account,
                      account.giftGeneration == generation else { return }
                account.giftWork = nil
                self.drainGifts(id, account)
            }
            account.giftWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + max(0.05, next - now), execute: work)
            return
        }
        // The durable outbox is authoritative, including after a cancelled retry,
        // a restored backup or an older export that arrived out of order.
        let stillPending = self.giftPending?(id, recipient, sentId)
        if stillPending != true {
            if stillPending == nil {
                account.giftRetryAt[sentId] = now + 0.25
            } else {
                self.outgoing[id]?.removeAll { $0["id"] as? String == sentId }
                account.giftFailures.removeValue(forKey: sentId)
                account.giftRetryAt.removeValue(forKey: sentId)
            }
            DispatchQueue.main.async { [weak self, weak account] in
                guard let self, let account, self.accounts[id] === account, account.giftGeneration == generation else { return }
                self.drainGifts(id, account)
            }
            return
        }
        account.giftBusy = true
        gift["account_token"] = token
        // Preserve the local ID for persistence callbacks; use the server's
        // permitted alphabet for historical transfer IDs (sent:<UUID>).
        let wireId = sentId.replacingOccurrences(of: ":", with: "_")
        gift["id"] = wireId
        self.request(id, account, "gift", gift) { [weak self, weak account] result in
            guard let self, let account else { return }
            guard account.giftGeneration == generation else { return }
            account.giftBusy = false
            guard self.enabled, account.token == token else { return }
            if case let .success(reply) = result, reply["delivered"] as? Bool == true, reply["id"] as? String == wireId {
                account.giftFailures.removeValue(forKey: sentId)
                account.giftRetryAt.removeValue(forKey: sentId)
                self.sent?(id, sentId)
                self.outgoing[id]?.removeAll { $0["id"] as? String == sentId }
            } else {
                if case let .failure(error) = result, self.requiresReauthentication(error) {
                    account.token = nil; account.key = nil
                    self.stopWatch(account); self.synchronize(force: true)
                    return
                }
                let failures = min((account.giftFailures[sentId] ?? 0) + 1, 7)
                account.giftFailures[sentId] = failures
                var delay = min(60.0, pow(2.0, Double(failures - 1)))
                if case let .failure(error) = result {
                    switch (error as NSError).code {
                    case 400, 409, 413: delay = 600
                    case 429: delay = 60
                    default: break
                    }
                }
                account.giftRetryAt[sentId] = ProcessInfo.processInfo.systemUptime + delay
                account.giftWork?.cancel(); account.giftWork = nil
            }
            DispatchQueue.main.async { [weak self, weak account] in
                guard let self, let account, self.accounts[id] === account, account.giftGeneration == generation else { return }
                self.drainGifts(id, account)
            }
        }
    }
    private func schedulePublicRead(_ id: Int64, _ account: Account, after delay: TimeInterval) {
        guard self.enabled, !account.pendingProfiles.isEmpty, account.publicWork == nil else { return }
        let generation = account.generation, publicGeneration = account.publicGeneration
        account.publicWorkTicket &+= 1
        let ticket = account.publicWorkTicket
        let work = DispatchWorkItem { [weak self, weak account] in
            guard let self, let account, self.accounts[id] === account,
                  account.generation == generation, account.publicGeneration == publicGeneration,
                  account.publicWorkTicket == ticket else { return }
            account.publicWork = nil
            guard self.enabled else { return }
            if account.token == nil { self.synchronize() }
            else { self.readPublicProfiles(id, account) }
        }
        account.publicWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + max(0, delay), execute: work)
    }
    private func readPublicProfiles(_ id: Int64, _ account: Account) {
        guard self.enabled, VisualGramActivation.shared.isForegroundForCloud,
              !account.publicBusy, !account.pendingProfiles.isEmpty, let token = account.token else { return }
        let now = ProcessInfo.processInfo.systemUptime
        guard now >= account.publicNextAttempt else {
            self.schedulePublicRead(id, account, after: account.publicNextAttempt - now)
            return
        }
        account.publicWork?.cancel(); account.publicWork = nil
        account.publicWorkTicket &+= 1
        let peers = Array(account.pendingProfiles.prefix(100))
        // Keep in-flight peers in the bounded set until success, including across opt-out.
        account.publicBusy = true
        account.publicNextAttempt = now + 1
        let publicGeneration = account.publicGeneration
        self.request(id, account, "public", ["account_token": token, "accounts": peers]) { result in
            guard account.publicGeneration == publicGeneration else { return }
            account.publicBusy = false
            guard self.enabled else { return }
            if case let .success(object) = result, let profiles = self.profileReply(object, peers: peers) {
                account.pendingProfiles.subtract(peers)
                self.installPublic?(id, profiles)
                if !account.pendingProfiles.isEmpty { self.schedulePublicRead(id, account, after: 1) }
            } else {
                account.publicNextAttempt = ProcessInfo.processInfo.systemUptime + 20
                if case let .failure(error) = result {
                    if self.requiresReauthentication(error) {
                        account.token = nil; account.key = nil
                        account.nextAttempt = max(account.nextAttempt, account.publicNextAttempt)
                    }
                    self.message = error.localizedDescription
                    self.notify()
                }
                self.schedulePublicRead(id, account, after: 20)
            }
        }
    }
    private func finish(_ id: Int64, _ account: Account, result: Result<[String: Any], Error>) {
        if case let .failure(error) = result {
            if self.requiresReauthentication(error) { account.token = nil; account.key = nil }
            self.finish(id, account, error: error.localizedDescription)
        } else { self.finish(id, account) }
    }
    private func finish(_ id: Int64, _ account: Account, error: String? = nil) {
        account.busy = false
        self.message = error ?? "Синхронизировано. Оформление сохранено для Telegram-аккаунта."
        self.notify()
        if !self.enabled && account.disabling { self.synchronize(force: true) }
        else if self.enabled && error == nil && account.needsSync {
            account.needsSync = false
            DispatchQueue.main.async { [weak self, weak account] in
                guard let self, let account, self.accounts[id] === account else { return }
                self.synchronize(force: true)
            }
        }
    }

    public func isRegisteredAccount(_ id: Int64) -> Bool { self.accounts[id] != nil }

    private func profileReply(_ object: [String: Any], peers: [Int64]) -> [String: Any]? {
        guard let profiles = object["profiles"] as? [String: Any] else { return nil }
        let versions = object["profile_versions"] as? [String: NSNumber]
        var result: [String: Any] = [:]
        for peer in peers {
            let key = String(peer)
            let profile = profiles[key] ?? NSNull()
            if let version = versions?[key], version.int64Value >= 0 {
                result[key] = ["_duckgram_version": version, "_duckgram_profile": profile]
            } else { result[key] = profile }
        }
        return result
    }

    public func isLocalAccount(_ id: Int64) -> Bool {
        (self.defaults.stringArray(forKey: "DuckGram.accountSync.localAccounts.v1") ?? []).contains(String(id))
    }

    private func connectEmoji(_ id: Int64, _ account: Account) {
        guard self.enabled, VisualGramActivation.shared.hasAccess, !account.disabling,
              !account.emojiRegistering, let token = account.token else { return }
        if account.emojiRegistered {
            self.emojiRefresh?(id, false)
            return
        }
        account.emojiRegistering = true
        self.request(id, account, account.supportsChat ? "chat" : "emoji", ["peer": 0, "account_token": token]) { result in
            account.emojiRegistering = false
            guard self.enabled, account.token == token, case let .success(reply) = result,
                  reply["ready"] as? Bool == true else { return }
            account.emojiRegistered = true
            self.emojiRefresh?(id, true)
        }
    }

    func requestEmoji(_ id: Int64, peer: Int64, record: [String: Any]?, sharedChat: Bool = false, history: [String: Any]? = nil, completion: @escaping ([String: Any]?) -> Void) {
        guard self.enabled, VisualGramActivation.shared.isForegroundForCloud,
              VisualGramActivation.shared.hasAccess, let account = self.accounts[id],
              account.emojiRegistered, let token = account.token else { completion(nil); return }
        var body: [String: Any] = ["account_token": token, "peer": peer]
        if let record { body["record"] = record }
        guard !sharedChat || account.supportsChat else { completion(nil); return }
        let path: String
        if record == nil, account.supportsHistory, let history {
            path = "chat_history"
            body.merge(history) { current, _ in current }
        } else {
            path = record == nil ? (account.supportsChat ? "chat" : "emoji") : (sharedChat ? "chat_put" : "emoji_put")
        }
        self.request(id, account, path, body) { result in
            guard self.enabled, account.token == token, account.emojiRegistered else { completion(nil); return }
            completion(try? result.get())
        }
    }

    private func stopWatch(_ account: Account) {
        account.watchGeneration &+= 1
        account.watchWork?.cancel(); account.watchWork = nil
        account.watchBusy = false; account.watchCursor = ""
    }

    public func suspendRealtime() {
        if !Thread.isMainThread { DispatchQueue.main.async { self.suspendRealtime() }; return }
        for account in self.accounts.values { self.stopWatch(account) }
        VisualGramActivation.shared.cancelCloudWatches()
    }

    private func startWatch(_ id: Int64, _ account: Account) {
        guard self.enabled, VisualGramActivation.shared.isForegroundForCloud,
              VisualGramActivation.shared.hasAccess, !account.disabling,
              !account.watchBusy, account.watchWork == nil, let token = account.token else { return }
        account.watchBusy = true
        let generation = account.watchGeneration
        let peers = Array(account.watchedProfiles.sorted().prefix(100))
        self.request(id, account, "watch", ["account_token": token, "accounts": peers, "cursor": account.watchCursor]) { [weak self, weak account] result in
            guard let self, let account else { return }
            guard account.watchGeneration == generation else { return }
            account.watchBusy = false
            guard self.enabled, VisualGramActivation.shared.isForegroundForCloud,
                  VisualGramActivation.shared.hasAccess, account.token == token else { return }
            var delay: TimeInterval = 0.05
            var needsBackup = false
            do {
                let object = try result.get()
                guard let cursor = object["cursor"] as? String, cursor.count == 64,
                      cursor.allSatisfy({ "0123456789abcdef".contains($0) }),
                      let changed = object["changed"] as? Bool else { throw CocoaError(.coderInvalidValue) }
                if changed {
                    guard let deliveries = object["deliveries"] as? [[String: Any]],
                          let profiles = self.profileReply(object, peers: peers) else { throw CocoaError(.coderInvalidValue) }
                    if !deliveries.isEmpty {
                        // Persist before advancing the cursor; ACK still follows the encrypted backup.
                        guard let savedIds = self.receive?(id, deliveries) else { throw CocoaError(.fileWriteUnknown) }
                        needsBackup = !savedIds.isEmpty
                    }
                    self.installPublic?(id, profiles)
                    if let version = (object["emoji_revision"] as? NSNumber)?.int64Value, version != account.emojiVersion {
                        account.emojiVersion = version
                        if account.emojiRegistered { self.emojiRefresh?(id, true) }
                    }
                }
                account.watchCursor = cursor; account.watchFailures = 0
            } catch {
                account.watchFailures = min(account.watchFailures + 1, 5)
                delay = min(20, pow(2, Double(account.watchFailures - 1)))
                if self.requiresReauthentication(error) {
                    account.token = nil; account.key = nil
                    self.stopWatch(account)
                    self.synchronize(force: true)
                    return
                }
            }
            let work = DispatchWorkItem { [weak self, weak account] in
                guard let self, let account, self.accounts[id] === account,
                      account.watchGeneration == generation else { return }
                account.watchWork = nil
                self.startWatch(id, account)
            }
            account.watchWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
            if needsBackup { self.synchronize(force: true, only: id) }
        }
    }
}
