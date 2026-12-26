from test_native_account_sync import identity_source
"""Compile the production channel model and shared appearance transaction."""
from pathlib import Path
import subprocess
import tempfile


def source():
    native = Path(__file__).resolve().parents[1] / "native"
    model = (native / "VisualGramChannels.swift").read_text(encoding="utf-8")
    model = "\n".join(line for line in model.splitlines() if line != "import Postbox")
    appearance = (native / "VisualGramLocalAppearance.swift").read_text(encoding="utf-8")
    field = next(line for line in appearance.splitlines() if line.startswith("    var visualChannels:"))
    read = appearance[appearance.index("    public func appearance("):appearance.index("    public func update(accountId:")]
    start = appearance.index("    @discardableResult\n    func updateValues(")
    transaction = appearance[start:appearance.index("    public static func chatGiftHash(", start)]
    menu = (native / "VisualGramChannelsMenu.swift").read_text(encoding="utf-8")
    for required in ("makePeerSelectionController(", ".onlyChannels", "case let .broadcast(",
                     "ItemListPeerItem(", "ItemListSingleLineInputItem(", "duckGramPostMetricsController(",
                     "self.store.setProfileChannel(", "self.store.profileChannel(", "duckGramSection("):
        assert required in menu, required
    for forbidden in ("UIAlertController(", "engine.peers.update", "engine.peers.set", "engine.messages.",
                      "engine.payments.", "engine.accountData.", "engine.peers.join"):
        assert forbidden not in menu, forbidden
    patch = (native.parent / "scripts/apply_native_channel_chat.py").read_text(encoding="utf-8")
    for required in ("duckGramPostMetricsController(", "VisualGramActivation.shared.hasAccess",
                     "message.id.namespace == Namespaces.Message.Cloud", "message.id.peerId == channel.id",
                     "message.adAttribute == nil", "case .broadcast = channel.info"):
        assert required in patch, required
    query = menu[menu.index("private enum VisualGramChannelQuery"):menu.index("private enum VisualGramChannelsAction")]
    imports = (native / "VisualGramCollectionImport.swift").read_text(encoding="utf-8")
    start = imports.index("    public static func username(")
    username = imports[start:imports.index("\n    }", start) + 6]
    return (identity_source() + STUBS.replace("__CHANNEL_FIELD__", field) + read + transaction + "}\n" + model +
            "\nenum VisualGramCollectionImport {\n" + username + "\n}\n" + query + CHECKS)


STUBS = r'''
import Foundation
final class VisualGramCloudSync {
    static let shared = VisualGramCloudSync()
    var enabled = false
    func observeProfile(accountId: Int64, peerId: Int64) {}
    func isLocalAccount(_ id: Int64) -> Bool { false }
    func flushOutgoingGifts() {}
}
public struct VisualGramGift: Codable, Equatable {
    enum Direction: String, Codable { case received, sent }
    var direction: Direction
    var counterpartyId: Int64?
    var identifier: String
    var isHistoryOnly: Bool?
    var savedToProfile: Bool?
    var assetIdentifier: String
    var date: Int32
}

enum Namespaces {
    enum Peer {
        static let CloudUser: Int32 = 0
        static let CloudChannel: Int32 = 2
    }
}
public enum EnginePeer {
    public struct Id: Equatable, Sendable {
        let value: Int64
        init(_ value: Int64) { self.value = value }
        var namespace: Int32 { self.value < 0 ? Namespaces.Peer.CloudChannel : Namespaces.Peer.CloudUser }
        func toInt64() -> Int64 { self.value }
    }
}
public struct VisualGramAppearance: Codable, Equatable {
    var enabled = false
    var gifts: [VisualGramGift] = []
    var giftPinOrder: [String]?
    var cloudGiftOutbox: [VisualGramGift]?
    var scheduledGifts: [Schedule]?
    var hiddenChatGifts: [String: Set<String>]?
__CHANNEL_FIELD__
    var profileChannelId: Int64?

    struct Schedule: Codable, Equatable { let targetPeerId: Int64 }
}
final class VisualGramActivation {
    static let shared = VisualGramActivation()
    var allowed = true
    func authorizesAppearance() -> Bool { self.allowed }
}
enum Queue {
    case main
    static func mainQueue() -> Self { .main }
    func async(_ f: () -> Void) { f() }
}
struct Revision { func set(_ value: Int) {} }
public final class VisualGramLocalAppearance: @unchecked Sendable {
    let lock = NSLock()
    private var cloudProfiles: [String: VisualGramAppearance] = [:]
    private var cloudProfileTimes: [String: TimeInterval] = [:]
    var cloudProfilePolicies: [String: Bool] = [:]
    var cloudProfilePurges = Set<String>()
    var values: [String: VisualGramAppearance]
    var vaultKey: Data? = Data()
    var revisionValue = 0
    let revision = Revision()
    var allowWrites = true
    var persisted: Data?
    init(_ values: [String: VisualGramAppearance] = [:]) { self.values = values }
    func writeProtectedValues(_ values: [String: VisualGramAppearance]) -> Bool {
        guard self.allowWrites, let encoded = try? JSONEncoder().encode(values) else { return false }
        self.persisted = encoded
        return true
    }
    static func recordGiftOperations(previous: [String: VisualGramAppearance], values: inout [String: VisualGramAppearance]) {
        fatalError("Channel writes must not run the gift journal")
    }
'''


CHECKS = r'''
assert(VisualGramChannelQuery(" @Duck_Channel ") == .username("Duck_Channel"))
assert(VisualGramChannelQuery("1234567890") == .id(1234567890))
assert(VisualGramChannelQuery("-1001234567890") == .id(1234567890))
for invalid in ["0", "-1000000000000", "-1234", "-9223372036854775808", "9223372036854775807", "@bad!"] {
    assert(VisualGramChannelQuery(invalid) == nil)
}
assert(VisualGramChannelLink(" https://t.me/Duck_Channel/ ")?.channel == .username("Duck_Channel"))
assert(VisualGramChannelLink("https://telegram.me/s/Duck_Channel/25?single")?.post == 25)
assert(VisualGramChannelLink("t.me/c/1234567890/121")?.channel == .id(1234567890))
assert(VisualGramChannelLink("-1001234567890")?.channel == .id(1234567890))
assert(VisualGramChannelLink("@Duck_Channel")?.channel == .username("Duck_Channel"))
for invalid in ["t.me/c/1234567890", "t.me/c/1234567890/-1", "https://other.t.me/Duck_Channel/7",
                "t.me/Duck_Channel/7?comment=1", "https://example.com/Duck_Channel/7", "t.me/Duck_Channel/0",
                "t.me/Duck_Channel/2/7", "t.me/Duck_Channel/999999999999999999", "https://t.me/+example"] {
    assert(VisualGramChannelLink(invalid) == nil, invalid)
}
func post(_ input: String) -> Int32? {
    VisualGramChannelLink.postNumber(input, channelId: 1234567890, usernames: ["Duck_Channel", "Alias"])
}
assert(post("27") == 27 && post("t.me/c/1234567890/42") == 42)
assert(post("https://t.me/duck_CHANNEL/25?single") == 25 && post("t.me/alias/9") == 9)
assert(post("t.me/c/1234567891/42") == nil && post("t.me/wrong_channel/25") == nil)
assert(post("0") == nil && post("abc/25") == nil && post("https://t.me/alias/9?thread=1") == nil)
let account = EnginePeer.Id(1), other = EnginePeer.Id(2)
let source = EnginePeer.Id(-100123), additional = EnginePeer.Id(-100456), user = EnginePeer.Id(3)
let initial = VisualGramChannelProperties(title: "Original", about: "Description", username: " @Actual ", subscriberCount: 420)
let legacy = try JSONDecoder().decode([String: VisualGramAppearance].self, from: Data(#"{"1":{"enabled":true,"gifts":[]}}"#.utf8))
assert(legacy["1"]?.visualChannels == nil, "legacy channel field must remain absent")
let store = VisualGramLocalAppearance(legacy)
private func submit(_ metric: VisualGramMetric, _ values: [String]) -> Bool {
    metric.save(values, store: store, account: account, source: source, initial: initial)
}
assert(!submit(.subscribers, ["+5"]) && !submit(.subscribers, ["2147483648"]))
assert(!submit(.boosts, ["20", "101"]) && !submit(.boosts, ["999"]))
assert(!submit(.post(4), ["7", "🔥", ""]) && !submit(.post(4), ["", "", "4"]))
assert(submit(.subscribers, ["10 000"]) && submit(.boosts, ["21", "2"]))
assert(submit(.post(4), ["0", "🔥", "12"]) && submit(.post(8), ["99", "", ""]))
assert(VisualGramMetric.subscribers.fields(store.visualChannel(accountId: account, sourcePeerId: source)) == ["10000"])
assert(VisualGramMetric.post(4).fields(store.visualChannel(accountId: account, sourcePeerId: source)) == ["0", "🔥", "12"])
assert(submit(.post(4), ["", "", ""]) && submit(.boosts, ["", ""]))
assert(VisualGramMetric.post(8).fields(store.visualChannel(accountId: account, sourcePeerId: source)) == ["99", "", ""])
assert(submit(.post(8), ["", "", ""]) && submit(.subscribers, [""]))
assert(store.visualChannels(accountId: account).isEmpty)
print("PASS: channel links, native picker and menu guards, per-post isolation, inline edits and resets")
assert(store.profileChannel(accountId: account) == nil)
assert(!store.setProfileChannel(accountId: account, channelId: user, replacing: nil))
assert(store.setProfileChannel(accountId: account, channelId: source, replacing: nil))
assert(store.profileChannel(accountId: other) == nil)
assert(store.profileChannel(accountId: other, targetPeerId: account) == source)
let reopenedProfile = VisualGramLocalAppearance(try JSONDecoder().decode([String: VisualGramAppearance].self, from: store.persisted!))
assert(reopenedProfile.profileChannel(accountId: account) == source)
assert(!store.setProfileChannel(accountId: account, channelId: additional, replacing: nil))
store.allowWrites = false
assert(!store.setProfileChannel(accountId: account, channelId: additional, replacing: source))
assert(store.profileChannel(accountId: account) == source)
store.allowWrites = true
assert(store.setProfileChannel(accountId: account, channelId: additional, replacing: source))
assert(store.profileChannel(accountId: other, targetPeerId: account) == additional)
assert(store.setProfileChannel(accountId: account, channelId: nil, replacing: additional))
assert(store.profileChannel(accountId: account) == nil)

assert(store.profileChannel(accountId: other, targetPeerId: account) == nil)
assert(!store.setChannelMetrics(accountId: account, sourcePeerId: source, initial: initial, post: 1, views: -1))
assert(!store.setChannelMetrics(accountId: account, sourcePeerId: source, initial: initial, post: 1, reaction: "A", count: 1))
assert(store.setChannelMetrics(accountId: account, sourcePeerId: source, initial: initial, post: 1, views: 40, reaction: "👍", count: 2))
assert(store.setChannelMetrics(accountId: account, sourcePeerId: source, initial: initial, boosts: 10, level: 2))
assert(store.setVisualChannelSubscriberCount(accountId: account, sourcePeerId: source, count: nil, initial: initial))
assert(store.visualChannel(accountId: account, sourcePeerId: source)?.postMetrics?["1"]?.count == 2)
assert(store.visualChannel(accountId: other, sourcePeerId: source) == nil)
assert(store.setChannelMetrics(accountId: account, sourcePeerId: source, initial: initial, post: 1))
assert(store.visualChannel(accountId: account, sourcePeerId: source)?.level == 2)
assert(store.setChannelMetrics(accountId: account, sourcePeerId: source, initial: initial))
assert(store.visualChannels(accountId: account).isEmpty)
assert(!store.copyVisualChannel(accountId: account, sourcePeerId: user, initial: initial))
assert(!store.copyVisualChannel(accountId: account, sourcePeerId: source, initial: .init(title: " ")))
assert(!store.setVisualChannelSubscriberCount(accountId: account, sourcePeerId: source, count: -1, initial: initial))
assert(store.setVisualChannelSubscriberCount(accountId: account, sourcePeerId: source, count: 0, initial: initial))
let countOnly = store.visualChannel(accountId: account, sourcePeerId: source)!
assert(!countOnly.isCopied && countOnly.subscriberCountOverride == 0 && countOnly.properties.username == "Actual")
assert(!store.addVisualChannelPost(accountId: account, sourcePeerId: source, text: "no privileges", now: 12))
assert(!store.updateVisualChannelProperties(accountId: account, sourcePeerId: source, properties: initial))

assert(store.copyVisualChannel(accountId: account, sourcePeerId: source, initial: initial))
assert(store.copyVisualChannel(accountId: account, sourcePeerId: additional, initial: initial))
assert(store.visualChannel(accountId: account, sourcePeerId: source)?.subscriberCountOverride == 0)
assert(store.visualChannel(accountId: account, sourcePeerId: additional)?.subscriberCountOverride == nil)
assert(store.visualChannel(accountId: account, sourcePeerId: additional)?.properties.subscriberCount == 420)
assert(store.visualChannels(accountId: other).isEmpty)
assert(!store.addVisualChannelPost(accountId: other, sourcePeerId: source, text: "different account", now: 15))
assert(!store.addVisualChannelPost(accountId: account, sourcePeerId: source, text: " \n ", now: 15))
assert(!store.addVisualChannelPost(accountId: account, sourcePeerId: source, text: String(repeating: "🦆", count: 2049), now: 15))
assert(store.addVisualChannelPost(accountId: account, sourcePeerId: source, text: "First\npost", now: 15))
assert(store.addVisualChannelPost(accountId: account, sourcePeerId: source, text: "Second", now: 15))
let first = store.visualChannel(accountId: account, sourcePeerId: source)!.posts[0]
let second = store.visualChannel(accountId: account, sourcePeerId: source)!.posts[1]
assert(first.id != second.id && first.date == second.date)
assert(store.editVisualChannelPost(accountId: account, sourcePeerId: source, postId: first.id, text: "Edited"))
assert(!store.removeVisualChannelPost(accountId: account, sourcePeerId: additional, postId: first.id))
assert(!store.editVisualChannelPost(accountId: account, sourcePeerId: source, postId: first.id, text: ""))
assert(store.removeVisualChannelPost(accountId: account, sourcePeerId: source, postId: second.id))
let edited = store.visualChannel(accountId: account, sourcePeerId: source)!.posts
assert(edited.count == 1 && edited[0].id == first.id && edited[0].text == "Edited" && edited[0].date == 15)

assert(store.updateVisualChannelProperties(accountId: account, sourcePeerId: source) {
    $0.title = "Edited title"
    $0.about = "Edited description"
    $0.verified = true
    $0.signaturesEnabled = true
    $0.showAuthors = true
    $0.color = 3
})
assert(store.visualChannel(accountId: account, sourcePeerId: source)?.subscriberCountOverride == 0)
assert(!store.updateVisualChannelProperties(accountId: account, sourcePeerId: source) { $0.username = "invalid-link/" })
assert(store.updateVisualChannelProperties(accountId: account, sourcePeerId: source) { $0.subscriberCount = 900 })
assert(store.visualChannel(accountId: account, sourcePeerId: source)?.subscriberCountOverride == 900)
assert(store.updateVisualChannelProperties(accountId: account, sourcePeerId: source) { $0.signaturesEnabled = false })
let customized = store.visualChannel(accountId: account, sourcePeerId: source)!
assert(!customized.properties.showAuthors && customized.properties.verified && customized.properties.color == 3)
assert(store.copyVisualChannel(accountId: account, sourcePeerId: source, initial: .init(title: "New source title")))
assert(store.visualChannel(accountId: account, sourcePeerId: source) == customized)

store.allowWrites = false
assert(!store.addVisualChannelPost(accountId: account, sourcePeerId: source, text: "Uncommitted", now: 18))
assert(!store.removeVisualChannelCopy(accountId: account, sourcePeerId: source))
assert(store.visualChannel(accountId: account, sourcePeerId: source) == customized)
store.allowWrites = true
store.vaultKey = nil
assert(!store.editVisualChannelPost(accountId: account, sourcePeerId: source, postId: first.id, text: "No key"))
store.vaultKey = Data()
VisualGramActivation.shared.allowed = false
assert(store.visualChannels(accountId: account).isEmpty)
assert(store.visualChannel(accountId: account, sourcePeerId: source) == nil)
assert(!store.addVisualChannelPost(accountId: account, sourcePeerId: source, text: "No access", now: 19))
VisualGramActivation.shared.allowed = true
assert(store.visualChannel(accountId: account, sourcePeerId: source) == customized)

let restored = VisualGramLocalAppearance(try JSONDecoder().decode([String: VisualGramAppearance].self, from: store.persisted!))
assert(restored.visualChannel(accountId: account, sourcePeerId: source) == customized)
restored.reset(accountId: account)
assert(!restored.appearance(accountId: account).enabled)
assert(restored.visualChannel(accountId: account, sourcePeerId: source) == customized)
assert(restored.removeVisualChannelCopy(accountId: account, sourcePeerId: source))
let afterDeletion = restored.visualChannel(accountId: account, sourcePeerId: source)!
assert(!afterDeletion.isCopied && afterDeletion.posts.isEmpty && afterDeletion.subscriberCountOverride == 900)
assert(afterDeletion.properties.title == "Original" && !afterDeletion.properties.verified)
assert(restored.setVisualChannelSubscriberCount(accountId: account, sourcePeerId: source, count: nil, initial: initial))
assert(restored.visualChannel(accountId: account, sourcePeerId: source) == nil)
assert(restored.setVisualChannelSubscriberCount(accountId: account, sourcePeerId: additional, count: 999, initial: initial))
var latest = initial
latest.subscriberCount = 485
assert(restored.setVisualChannelSubscriberCount(accountId: account, sourcePeerId: additional, count: nil, initial: latest))
assert(restored.visualChannel(accountId: account, sourcePeerId: additional)?.subscriberCountOverride == nil)
assert(restored.visualChannel(accountId: account, sourcePeerId: additional)?.properties.subscriberCount == 485)

DispatchQueue.concurrentPerform(iterations: 24) { index in
    assert(restored.addVisualChannelPost(accountId: account, sourcePeerId: additional, text: "Post \(index)", now: 30))
}
let concurrent = restored.visualChannel(accountId: account, sourcePeerId: additional)!.posts
assert(concurrent.count == 24 && Set(concurrent.map(\.id)).count == 24)
assert(restored.removeVisualChannelCopy(accountId: account, sourcePeerId: additional))
assert(restored.visualChannels(accountId: account).isEmpty)
print("PASS: visual channel copies, count overrides, persistence, post editing, and access gates")
'''


def main():
    with tempfile.TemporaryDirectory() as root:
        swift = Path(root) / "VisualChannelTests.swift"
        binary = Path(root) / "VisualChannelTests"
        swift.write_text(source(), encoding="utf-8")
        subprocess.run(["xcrun", "swiftc", str(swift), "-o", str(binary)], check=True)
        subprocess.run([str(binary)], check=True)


if __name__ == "__main__":
    main()
