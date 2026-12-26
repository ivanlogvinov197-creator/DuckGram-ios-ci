"""Run the installed DuckGram rating logic with Telegram's real rating types."""
import argparse
from pathlib import Path
import subprocess
import tempfile


def fixture(root):
    core = root / "submodules/TelegramCore/Sources"
    peer = root / "submodules/TelegramUI/Components/PeerInfo"
    types = (core / "SyncCore/SyncCore_CachedUserData.swift").read_text(encoding="utf-8")
    types = types[types.index("public final class TelegramStarRating:"):types.index("public enum TelegramProfileTab:")]
    code = (core / "VisualGramRating.swift").read_text(encoding="utf-8").replace("import SwiftSignalKit\n", "")
    playback = (peer / "ProfileLevelInfoScreen/Sources/VisualGramRatingPlayback.swift").read_text(encoding="utf-8")
    sheet = (peer / "ProfileLevelInfoScreen/Sources/ProfileLevelInfoScreen.swift").read_text(encoding="utf-8")
    form = (peer / "PeerInfoScreen/Sources/VisualGramRatingEditor.swift").read_text(encoding="utf-8")
    controller = (peer / "PeerInfoScreen/Sources/VisualGramAppearanceController.swift").read_text(encoding="utf-8")
    update = (core / "TelegramEngine/Peers/UpdateCachedPeerData.swift").read_text(encoding="utf-8")
    assert "observeTelegram(mappedStarRating)" in update and "observeTelegram(pendingRating?.rating)" in update
    assert "VisualGramRatingEditor(" in controller and "reachedNextLevel" not in controller
    assert "ratingChanges(accountId:" in controller and "value.ratingPlan.map" in controller
    assert "Порог следующего уровня" not in controller and "Баллы на начало уровня" not in controller
    assert "ProfileLevelInfoScreen(context:" in form and "self.retainedDeadline ??" in form
    assert "self.present(alert, in: .window(.root))" in form and "self.present(alert, animated:" not in form
    assert "DuckGramRatingPlayback(context:" in sheet and "TransitionHint(isChangingPreview: wrap)" in sheet
    assert "progress(for: visibleRating)" in sheet and "ProfileLevelRatingBarComponent.TransitionHint(animate: true)" in sheet
    assert "self.isPreviewingPendingRating = !self.isPreviewingPendingRating" in sheet
    assert "host.navigationController?.topViewController === host" in playback
    for screen in ("ProfileScreen", "PeerInfoScreen"):
        source = (peer / screen / "Sources" / (screen + ".swift")).read_text(encoding="utf-8")
        assert source.count("ProfileLevelInfoScreen.duckGramShowLevelUp(") == 2
    playback = playback[playback.index("final class DuckGramRatingPlayback"):playback.index("public extension ProfileLevelInfoScreen")]
    return "import Foundation\n" + types + r'''
public enum EnginePeer { public typealias Id = Int64 }
extension Int64 { func toInt64() -> Int64 { self } }
public struct VisualGramAppearance: Codable {
    var enabled = false
    var starRating: TelegramStarRating?
    var pendingStarRating: TelegramStarPendingRating?
    var peerOverrides: [String: VisualGramAppearance]?
    var unrelated = 418
}
public enum NoError {}
public final class Subscriber<T> {
    let emit: (T) -> Void
    init(_ emit: @escaping (T) -> Void) { self.emit = emit }
    func putNext(_ value: T) { emit(value) }
    func putCompletion() {}
}
final class ActionDisposable {
    let dispose: () -> Void
    init(_ dispose: @escaping () -> Void) { self.dispose = dispose }
}
final class MetaDisposable {
    var item: ActionDisposable?
    func set(_ item: ActionDisposable) { self.item?.dispose(); self.item = item }
    func dispose() { self.item?.dispose() }
}
struct Queue {
    static func mainQueue() -> Queue { Queue() }
    func async(_ body: () -> Void) { body() }
}
public final class Signal<T, E> {
    let run: (Subscriber<T>) -> ActionDisposable
    init(_ run: @escaping (Subscriber<T>) -> ActionDisposable) { self.run = run }
    static func single(_ value: T) -> Signal<T,E> {
        Signal { s in s.putNext(value); return ActionDisposable {} }
    }
    func start(next: @escaping (T) -> Void) -> ActionDisposable { run(Subscriber(next)) }
}
infix operator |> : AdditionPrecedence
func |> <T,R>(value: T, transform: (T) -> R) -> R { transform(value) }
func deliverOnMainQueue<T,E>(_ input: Signal<T,E>) -> Signal<T,E> { input }
func mapToSignal<T,R,E>(_ f: @escaping (T) -> Signal<R,E>) -> (Signal<T,E>) -> Signal<R,E> {
    return { signal in
        Signal { subscriber in
            let inner = MetaDisposable()
            let outer = signal.start(next: { inner.set(f($0).start(next: subscriber.putNext)) })
            return ActionDisposable { outer.dispose(); inner.dispose() }
        }
    }
}
struct AccountContext {
    struct Account { let peerId: Int64 }
    let account: Account
}
enum UIAccessibility { static var isReduceMotionEnabled = false }
public final class VisualGramLocalAppearance {
    static let shared = VisualGramLocalAppearance()
    var profiles: [String: VisualGramAppearance] = [:]
    var writable = true
    var changes: Signal<Int32, NoError> { .single(1) }
    func appearance(accountId: Int64, targetPeerId: Int64) -> VisualGramAppearance {
        profiles[String(targetPeerId)] ?? VisualGramAppearance()
    }
    func canEditProfile(accountId: Int64, targetPeerId: Int64) -> Bool { accountId == targetPeerId }
    func updateValues(recordOperations: Bool, _ body: (inout [String:VisualGramAppearance]) -> Void) -> Bool {
        guard writable else { return false }
        body(&profiles)
        return true
    }
}
''' + code + '\n' + playback + r'''
let scale = VisualGramRatingScale()
assert(scale.maximumLevel == 100)
for index in 0...scale.maximumLevel {
    let start = scale.minimum(level: index)!
    assert(scale.rating(start).level == Int32(index))
    assert(scale.rating(start).currentLevelStars == start)
    assert(scale.rating(start - 1).level == Int32(index - 1))
    if let next = scale.minimum(level: index + 1) {
        assert(next > start && scale.rating(next - 1).level == Int32(index))
        assert(scale.rating(start).nextLevelStars == next)
    } else { assert(index == 100 && scale.rating(start).nextLevelStars == nil) }
}
assert(scale.rating(12000).level == 3 && scale.rating(18999).nextLevelStars == 19000)
assert(scale.rating(19000).level == 4 && scale.rating(19000).nextLevelStars == 27000)
assert(scale.rating(-1).level == -1 && scale.rating(0).level == 0 && scale.rating(1).level == 1)
assert(scale.rating(836885652).level == 100 && scale.rating(Int64.max).nextLevelStars == nil)
assert(scale.minimum(level: -2) == nil && scale.minimum(level: 101) == nil)
var learned = scale
assert(learned.learn(TelegramStarRating(level: 3, currentLevelStars: 12001, stars: 13000, nextLevelStars: 19001)))
assert(learned.rating(12000).level == 2 && learned.rating(19000).level == 3 && learned.rating(19001).level == 4)
assert(!learned.learn(TelegramStarRating(level: 3, currentLevelStars: 0, stars: 13000, nextLevelStars: 14000)))
assert(!learned.learn(TelegramStarRating(level: 3, currentLevelStars: 12000, stars: 13000, nextLevelStars: 31000)))
assert(VisualGramRatingScale(saved: [1,0]).rating(12000).level == 3)
for (start, add, target) in [(18999,1,4), (12000,1,3), (12000,34000,7), (1,1000000,80), (-10,11,1), (81000,836885652,100)] {
    let plan = scale.plan(stars: Int64(start), addition: Int64(add), deadline: 200, now: 100)!
    assert(plan.current(at: 199).stars == Int64(start) && plan.upcoming(at: 199) != nil)
    assert(plan.current(at: 200).level == Int32(target) && plan.current(at: 201).stars == Int64(start + add))
    assert(plan.upcoming(at: 200) == nil && (plan.transitionId != nil) == (target != Int(plan.initial.level)))
}
assert(scale.plan(stars: .max, addition: 1, deadline: 100, now: 1) == nil)
assert(scale.plan(stars: .min, addition: 0, deadline: nil, now: 1) == nil)
assert(scale.plan(stars: 1, addition: 1, deadline: 10, now: 10) == nil)
assert(scale.plan(stars: 1, addition: 1, deadline: .max, now: 10) == nil)
assert(scale.plan(stars: 1, addition: -1, deadline: 11, now: 10) == nil)
assert(scale.plan(stars: 1, addition: 0, deadline: nil, now: 10)?.pending == nil)
let store = VisualGramLocalAppearance.shared
let deadline = Int64(Date().timeIntervalSince1970) + 2
let plan = scale.plan(stars: 18500, addition: 30000, deadline: deadline, now: deadline - 1)!
let id = Int64.random(in: 100000...9999999)
assert(store.saveRating(accountId: id, peerId: id, plan: plan))
assert(!store.saveRating(accountId: id, peerId: id + 1, plan: plan))
let data = try! JSONEncoder().encode(store.profiles[String(id)]!)
var restored = try! JSONDecoder().decode(VisualGramAppearance.self, from: data)
assert(restored.ratingPlan == plan)
restored.pendingStarRating = TelegramStarPendingRating(rating: TelegramStarRating(level: 4, currentLevelStars: 19000, stars: 48500, nextLevelStars: nil), timestamp: Int32(deadline))
assert(restored.ratingPlan == plan && restored.ratingPlan!.pending!.rating.nextLevelStars == 57000)
let context = AccountContext(account: .init(peerId: id))
var updates = 0
var animations = 0
let observer = store.ratingChanges(accountId: id, peerId: id).start(next: { _ in updates += 1 })
let playback = DuckGramRatingPlayback(context: context, peerId: id, rating: plan.initial, pending: plan.pending, invalidate: { fatalError() }, refresh: { animated in if animated { animations += 1 } })!
assert(!playback.applied && updates == 1)
RunLoop.main.run(until: Date(timeIntervalSince1970: Double(deadline) + 0.2))
assert(updates == 2 && animations == 1 && playback.rating.level == 7 && playback.pending == nil)
assert(!DuckGramRatingPlayback.unseen(plan, accountId: id) && DuckGramRatingPlayback.unseen(plan, accountId: id + 1))
let reopened = DuckGramRatingPlayback(context: context, peerId: id, rating: playback.rating, pending: nil, invalidate: {}, refresh: { _ in fatalError() })!
assert(reopened.applied && reopened.rating == playback.rating)
observer.dispose()
store.writable = false
assert(!store.saveRating(accountId: id, peerId: id, plan: nil))
store.writable = true
assert(store.saveRating(accountId: id, peerId: id, plan: nil))
assert(store.profiles[String(id)]!.ratingPlan == nil && store.profiles[String(id)]!.unrelated == 418)
UserDefaults.standard.removeObject(forKey: "DuckGram.rating.seen.v1.\(id)")
print("PASS rating boundaries, live timer, native playback state, legacy import, reset and account isolation")
'''


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("root", type=Path)
    args = parser.parse_args()
    with tempfile.TemporaryDirectory(prefix="duckgram-rating-") as directory:
        src = Path(directory) / "main.swift"
        src.write_text(fixture(args.root), encoding="utf-8")
        exe = Path(directory) / "rating"
        subprocess.run(["xcrun", "swiftc", "-warnings-as-errors", str(src), "-o", str(exe)], check=True)
        subprocess.run([str(exe)], check=True)
