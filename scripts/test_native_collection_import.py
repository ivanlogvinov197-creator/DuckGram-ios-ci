"""Run the production public-gift and username import code with isolated storage."""
from pathlib import Path
import subprocess
import tempfile


def source():
    root = Path(__file__).resolve().parents[1]
    actual = (root / "native/VisualGramCollectionImport.swift").read_text(encoding="utf-8")
    pages = actual[actual.index("public enum VisualGramCollectionImport"):actual.index("    // NETWORK:")] + "}\n"
    methods = actual[actual.index("public extension VisualGramLocalAppearance"):]
    appearance = (root / "native/VisualGramLocalAppearance.swift").read_text(encoding="utf-8")
    reference = appearance[appearance.index("    var localReferenceId: Int32"):appearance.index("    public func reference(accountId:")]
    operations = (root / "native/VisualGramGiftOperations.swift").read_text(encoding="utf-8")
    cancel = operations[operations.index("    func cancelGiftOperation("):operations.index("    private static func restoreGiftOperation(")]
    return STUBS.replace("    // REFERENCE", reference).replace("    // CANCEL", cancel) + pages + methods + CHECKS


STUBS = r'''
import Foundation
public struct EnginePeer {
    public struct Id: Equatable {
        let value: Int64
        func toInt64() -> Int64 { self.value }
    }
}
public enum StarGift: Codable, Equatable {
    public struct UniqueGift: Codable, Equatable { let slug: String }
    case generic(Int64), unique(UniqueGift)
}
public struct VisualGramUsername: Codable, Equatable {
    var name: String
    var purchaseDate: Int32
    var tonAmount: Int64
    var usdAmount: Int64
}
public struct VisualGramGift: Codable, Equatable {
    enum Direction: Codable { case received, sent }
    var gift: StarGift
    var direction: Direction = .received
    var isHistoryOnly: Bool?
    var localIdentifier: String? = UUID().uuidString
    var identifier: String { localIdentifier! }
    // REFERENCE
    var collectionSourceKey: String?
    var lifecycleEventId: String?
    var operationEventId: String?
    var operationEventKind: String?
    var operationImportCount: Int?
    var operationUndo: Data?
    var text: String
    var savedToProfile: Bool?
    var pinnedToTop: Bool?
    init(gift: StarGift, counterpartyId: Int64?, date: Int32, text: String) { self.gift = gift; self.text = text }
}
public struct VisualGramAppearance: Codable, Equatable {
    var enabled = false
    var gifts: [VisualGramGift] = []
    var usernames: [VisualGramUsername] = []
    var giftOrder: [String]?
    var giftOperationHistory: [VisualGramGift]?
}
final class VisualGramActivation {
    static let shared = VisualGramActivation()
    var hasAccess = true
}
enum VisualGramGiftUndoResult { case success, notFound, legacyUnavailable, dependentOperation, balanceChanged, invalidData }
struct VisualGramGiftUndo: Decodable { let version: Int; let event: String }
public final class VisualGramLocalAppearance {
    // CANCEL
    private static func restoreGiftOperation(_ undo: VisualGramGiftUndo, values: inout [String: VisualGramAppearance]) -> VisualGramGiftUndoResult {
        fatalError("imports must not use the per-gift undo path")
    }
    static func removeGiftData(from value: inout VisualGramAppearance, identifiers: Set<String>) {
        value.gifts.removeAll { identifiers.contains($0.identifier) }
        value.giftOrder?.removeAll { identifiers.contains($0) }
    }
    var values: [String: VisualGramAppearance] = [:]
    var failWrite = false
    func updateValues(recordOperations: Bool = true, _ transform: (inout [String: VisualGramAppearance]) -> Void) -> Bool {
        guard VisualGramActivation.shared.hasAccess, !self.failWrite else { return false }
        var candidate = self.values
        transform(&candidate)
        self.values = candidate
        return true
    }
    func appearance(accountId: EnginePeer.Id, targetPeerId: EnginePeer.Id) -> VisualGramAppearance {
        self.values[String(targetPeerId.toInt64())] ?? .init()
    }
    static func orderedOwnedGifts(in value: VisualGramAppearance) -> [VisualGramGift] { value.gifts }
    static func giftOperations(in value: VisualGramAppearance) -> [VisualGramGift] { value.giftOperationHistory ?? value.gifts }
}
'''


CHECKS = r'''
let account = EnginePeer.Id(value: 10), target = EnginePeer.Id(value: 20)
let a = VisualGramCollectionImport.Item(gift: .generic(1), date: 100, sourceKey: "user:1")
let b = VisualGramCollectionImport.Item(gift: .generic(1), date: 100, sourceKey: "user:2")
let nft = VisualGramCollectionImport.Item(gift: StarGift.UniqueGift(slug: "Bear-1"), date: 100)
let duplicateNFT = VisualGramCollectionImport.Item(gift: StarGift.UniqueGift(slug: "BEAR-1"), date: 100)
let large = VisualGramCollectionImport.Pages()
let untouched = VisualGramLocalAppearance()
for page in 0..<50 {
    let batch = (0..<100).map { index in
        VisualGramCollectionImport.Item(gift: .generic(1), date: 1, sourceKey: "copy:\(page):\(index)")
    }
    _ = try large.append(batch + batch, nextOffset: page == 49 ? nil : "\(page)")
    assert(large.items.count == 100 * (page + 1))
    assert(untouched.values.isEmpty, "pending/cancelled download wrote partial data")
}
assert(untouched.importPublicCollection(accountId: account, targetPeerId: target, items: large.items) == 5000)
assert(untouched.importPublicCollection(accountId: account, targetPeerId: target, items: large.items) == 0)
assert(Set(untouched.values["20"]!.gifts.map { $0.localReferenceId }).count == 5000)
do {
    _ = try large.append([a], nextOffset: nil)
    assertionFailure("overflow accepted")
} catch VisualGramCollectionImport.ImportError.tooLarge {}
let largeEvent = untouched.values["20"]!.giftOperationHistory!.first!
assert(largeEvent.operationImportCount == 5000 && untouched.values["20"]!.giftOperationHistory?.count == 1)
assert(untouched.cancelGiftOperation(accountId: account, targetPeerId: target, identifier: largeEvent.identifier) == .success)
assert(untouched.values["20"]!.gifts.isEmpty && untouched.values["20"]!.giftOrder == [])
let cycle = VisualGramCollectionImport.Pages()
_ = try cycle.append([a], nextOffset: "x")
do {
    _ = try cycle.append([a], nextOffset: "x")
    assertionFailure("cyclic pagination")
} catch VisualGramCollectionImport.ImportError.invalidPagination {}
let pages = VisualGramCollectionImport.Pages()
let next = try pages.append([a, nft], nextOffset: "next")
assert(next == "next")
let end = try pages.append([a, b, duplicateNFT], nextOffset: nil)
assert(end == nil)
assert(pages.items.count == 3 && pages.items.map(\.sourceKey) == ["saved:user:1", "unique:bear-1", "saved:user:2"])
let store = VisualGramLocalAppearance()
assert(store.importPublicCollection(accountId: account, targetPeerId: target, items: pages.items) == 3)
let profile = store.values["20"]!
assert(profile.gifts.count == 3 && Set(profile.gifts.map(\.identifier)).count == 3)
assert(profile.gifts[0].gift == .generic(1) && profile.gifts[2].gift == .generic(1))
assert(profile.giftOperationHistory?.count == 1 && store.values["10"] == nil)
assert(profile.giftOperationHistory?.first?.operationImportCount == 3)
assert(profile.giftOperationHistory?.first?.operationEventKind == "collectionImport")
assert(store.importPublicCollection(accountId: account, targetPeerId: target, items: [b, a, duplicateNFT]) == 0)
let batches = VisualGramLocalAppearance()
assert(batches.importPublicCollection(accountId: account, targetPeerId: target, items: [a]) == 1)
let beforeBatch = batches.values["20"]!
assert(batches.importPublicCollection(accountId: account, targetPeerId: target, items: pages.items, sourceName: "sample") == 2)
let journal = batches.values["20"]!.giftOperationHistory!
assert(journal.count == 2 && journal.last?.text == "sample" && journal.last?.operationImportCount == 2)
let eventId = journal.last!.identifier
let reloaded = VisualGramLocalAppearance()
reloaded.values = try JSONDecoder().decode([String: VisualGramAppearance].self, from: JSONEncoder().encode(batches.values))
reloaded.values["20"]!.gifts[1].lifecycleEventId = "later-transfer"
let withDependency = reloaded.values
assert(reloaded.cancelGiftOperation(accountId: account, targetPeerId: target, identifier: eventId) == .dependentOperation)
assert(reloaded.values == withDependency)
reloaded.values = batches.values
reloaded.failWrite = true
assert(reloaded.cancelGiftOperation(accountId: account, targetPeerId: target, identifier: eventId) != .success)
assert(reloaded.values == batches.values)
reloaded.failWrite = false
assert(reloaded.cancelGiftOperation(accountId: account, targetPeerId: account, identifier: eventId) == .notFound)
assert(reloaded.cancelGiftOperation(accountId: account, targetPeerId: target, identifier: eventId) == .success)
assert(reloaded.values["20"] == beforeBatch)
assert(reloaded.cancelGiftOperation(accountId: account, targetPeerId: target, identifier: eventId) == .notFound)
assert(reloaded.importPublicCollection(accountId: account, targetPeerId: target, items: pages.items) == 2)
let restored = VisualGramLocalAppearance()
restored.values = try JSONDecoder().decode([String: VisualGramAppearance].self, from: JSONEncoder().encode(store.values))
assert(restored.importPublicCollection(accountId: account, targetPeerId: target, items: pages.items) == 0)
assert(restored.importPublicUsernames(accountId: account, targetPeerId: target,
    names: ["Alice", "ALICE", "Other_name", "AlreadyHere", "@@bad", ""], existingNames: ["alreadyhere"], now: 123) == 2)
let names = restored.values["20"]!.usernames
assert(names.map(\.name) == ["Alice", "Other_name"] && names.allSatisfy { $0.tonAmount == 0 && $0.usdAmount == 0 })
assert(restored.importPublicUsernames(accountId: account, targetPeerId: target, names: ["alice", "other_name"], existingNames: [], now: 124) == 0)
let receipt = VisualGramUsername(name: "Alice", purchaseDate: 42, tonAmount: 123000000000, usdAmount: 60000)
assert(restored.importPublicUsernames(accountId: account, targetPeerId: target, names: ["Alice"], existingNames: [], now: 124, purchases: ["alice": receipt]) == 0)
assert(restored.appearance(accountId: account, targetPeerId: target).usernames.first == receipt)
assert(restored.importPublicUsernames(accountId: account, targetPeerId: target, names: ["Alice"], existingNames: [], now: 124, purchases: [:]) == 0)
assert(restored.appearance(accountId: account, targetPeerId: target).usernames.first == receipt)

restored.failWrite = true
assert(restored.importPublicCollection(accountId: account, targetPeerId: target, items: [VisualGramCollectionImport.Item(gift: .generic(2), date: 101, sourceKey: "user:3")]) == nil)
assert(restored.importPublicUsernames(accountId: account, targetPeerId: target, names: ["NewName"], existingNames: [], now: 125) == nil)
VisualGramActivation.shared.hasAccess = false
assert(store.importPublicCollection(accountId: account, targetPeerId: target, items: [a]) == nil)
assert(store.importPublicUsernames(accountId: account, targetPeerId: target, names: ["NewName"], existingNames: [], now: 125) == nil)
print("PASS public gift and username imports, distinct ordinary copies, pagination, duplicates, persistence, failed writes and access")
'''


if __name__ == "__main__":
    with tempfile.TemporaryDirectory(prefix="duckgram-collection-") as folder:
        swift = Path(folder) / "CollectionImportTests.swift"
        executable = Path(folder) / "collection-import-tests"
        swift.write_text(source(), encoding="utf-8")
        subprocess.run(["xcrun", "swiftc", str(swift), "-o", str(executable)], check=True)
        subprocess.run([str(executable)], check=True)

