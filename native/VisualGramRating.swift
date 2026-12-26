import Foundation
import SwiftSignalKit

/// Only point boundaries are cached. No peer IDs or individual balances enter this table.
public struct VisualGramRatingScale {
    // Offline seed (https://t.me/s/AlexAza/197, https://tokengram.ru/posts/647118).
    // Actual starsRating values from Telegram supersede these community observations.
    private static let seed: [Int64] = [
        0, 1, 5_000, 12_000, 19_000, 27_000, 36_000, 46_000, 57_000, 68_000,
        81_000, 94_000, 107_000, 120_000, 133_000, 146_000, 160_000, 173_000, 186_000, 199_000,
        212_000, 225_000, 238_000, 251_000, 265_000, 278_000, 291_000, 304_000, 317_000, 330_000,
        343_000, 356_000, 370_000, 383_000, 396_000, 409_000, 422_000, 435_000, 448_000, 461_000,
        475_000, 488_000, 501_000, 514_000, 527_000, 540_000, 553_000, 566_000, 580_000, 593_000,
        606_000, 619_000, 632_000, 645_000, 658_000, 671_000, 685_000, 698_000, 711_000, 724_000,
        737_000, 750_000, 763_000, 776_000, 790_000, 803_000, 816_000, 829_000, 842_000, 855_000,
        868_000, 881_000, 885_000, 908_000, 921_000, 934_000, 947_000, 960_000, 973_000, 986_000,
        1_000_000, 1_400_000, 1_960_000, 2_744_000, 3_842_000, 5_379_000, 7_531_000, 10_543_000, 14_760_000, 20_664_000,
        28_930_000, 40_502_000, 56_703_000, 79_384_000, 111_138_949, 155_596_417, 217_837_627, 304_976_379, 426_972_112, 597_768_211,
        836_885_652
    ]
    private static let cacheKey = "DuckGram.rating.thresholds.v1"
    private static let lock = NSLock()
    private static var cached = VisualGramRatingScale(saved: UserDefaults.standard.array(forKey: cacheKey) as? [Int64])
    private var starts: [Int64]
    public var maximumLevel: Int { self.starts.count - 1 }

    init(saved: [Int64]? = nil) {
        if let saved, saved.count == Self.seed.count, saved[0] == 0, saved[1] == 1,
           zip(saved, saved.dropFirst()).allSatisfy({ $0.0 < $0.1 }) {
            self.starts = saved
        } else {
            self.starts = Self.seed
        }
    }

    public static var current: VisualGramRatingScale {
        self.lock.lock()
        defer { self.lock.unlock() }
        return self.cached
    }

    // Called only with the unmodified API result, never with a DuckGram overlay.
    static func observeTelegram(_ rating: TelegramStarRating?) {
        guard let rating else { return }
        self.lock.lock()
        defer { self.lock.unlock() }
        if self.cached.learn(rating) {
            UserDefaults.standard.set(self.cached.starts, forKey: self.cacheKey)
        }
    }

    @discardableResult
    mutating func learn(_ rating: TelegramStarRating) -> Bool {
        let index = Int(rating.level)
        guard (1...self.maximumLevel).contains(index), rating.stars >= rating.currentLevelStars,
              rating.currentLevelStars > self.starts[index - 1],
              index != 1 || rating.currentLevelStars == 1 else { return false }
        var candidate = self.starts
        if let next = rating.nextLevelStars {
            guard index < self.maximumLevel, next > rating.stars,
                  index + 1 == self.maximumLevel || next < self.starts[index + 2] else { return false }
            candidate[index + 1] = next
        } else if index != self.maximumLevel {
            return false
        }
        candidate[index] = rating.currentLevelStars
        guard self.starts != candidate else { return false }
        self.starts = candidate
        return true
    }

    public func minimum(level: Int) -> Int64? {
        if level == -1 { return -1 }
        return self.starts.indices.contains(level) ? self.starts[level] : nil
    }

    public func rating(_ points: Int64) -> TelegramStarRating {
        let stars = max(Int64.min + 1, points)
        guard let index = self.starts.lastIndex(where: { $0 <= stars }) else {
            return TelegramStarRating(level: -1, currentLevelStars: -1, stars: stars, nextLevelStars: 0)
        }
        return TelegramStarRating(level: Int32(index), currentLevelStars: self.starts[index], stars: stars,
            nextLevelStars: index < self.maximumLevel ? self.starts[index + 1] : nil)
    }

    public func plan(stars: Int64, addition: Int64, deadline: Int64?, now: Int64) -> VisualGramRatingPlan? {
        guard stars != Int64.min, addition >= 0, addition <= Int64(Int32.max) else { return nil }
        let initial = self.rating(stars)
        if addition == 0 {
            return VisualGramRatingPlan(initial: initial, pending: nil)
        }
        let (sum, overflow) = stars.addingReportingOverflow(addition)
        guard !overflow, let deadline, deadline > now, let timestamp = Int32(exactly: deadline) else { return nil }
        return VisualGramRatingPlan(initial: initial, pending: TelegramStarPendingRating(rating: self.rating(sum), timestamp: timestamp))
    }
}

public struct VisualGramRatingPlan: Equatable {
    public let initial: TelegramStarRating
    public let pending: TelegramStarPendingRating?

    public func current(at timestamp: Int64) -> TelegramStarRating {
        if let pending, Int64(pending.timestamp) <= timestamp { return pending.rating }
        return self.initial
    }

    public func upcoming(at timestamp: Int64) -> TelegramStarPendingRating? {
        guard let pending, Int64(pending.timestamp) > timestamp else { return nil }
        return pending
    }

    public var transitionId: String? {
        guard let pending, pending.rating.level > self.initial.level else { return nil }
        return "\(pending.timestamp)/\(pending.rating.level)"
    }
}

public extension VisualGramAppearance {
    var ratingPlan: VisualGramRatingPlan? {
        guard let rating = self.starRating else { return nil }
        let scale = VisualGramRatingScale.current
        let initial = scale.rating(rating.stars)
        // Older builds incremented at most one level and dropped the next threshold.
        // The stored total and absolute deadline remain authoritative across devices.
        var pending: TelegramStarPendingRating?
        if let saved = self.pendingStarRating, saved.rating.stars > initial.stars,
           !saved.rating.stars.subtractingReportingOverflow(initial.stars).overflow {
            pending = TelegramStarPendingRating(rating: scale.rating(saved.rating.stars), timestamp: saved.timestamp)
        }
        return VisualGramRatingPlan(initial: initial, pending: pending)
    }
}

public extension VisualGramLocalAppearance {
    /// The deadline invalidates only subscribed menus/profiles. No write or sync round trip.
    func ratingChanges(accountId: EnginePeer.Id, peerId: EnginePeer.Id) -> Signal<Int32, NoError> {
        return self.changes
        |> deliverOnMainQueue
        |> mapToSignal { revision -> Signal<Int32, NoError> in
            let appearance = self.appearance(accountId: accountId, targetPeerId: peerId)
            guard appearance.enabled, let pending = appearance.ratingPlan?.pending,
                  Double(pending.timestamp) > Date().timeIntervalSince1970 else {
                return .single(revision)
            }
            return Signal { subscriber in
                subscriber.putNext(revision)
                let timer = Foundation.Timer(fire: Date(timeIntervalSince1970: Double(pending.timestamp)), interval: 0, repeats: false) { _ in
                    subscriber.putNext(revision)
                    subscriber.putCompletion()
                }
                RunLoop.main.add(timer, forMode: .common)
                return ActionDisposable { Queue.mainQueue().async { timer.invalidate() } }
            }
        }
    }

    func saveRating(accountId: EnginePeer.Id, peerId: EnginePeer.Id, plan: VisualGramRatingPlan?) -> Bool {
        guard self.canEditProfile(accountId: accountId, targetPeerId: peerId) else { return false }
        return self.updateValues(recordOperations: false) { values in
            let key = String(peerId.toInt64())
            var value = values[key] ?? VisualGramAppearance()
            if plan != nil { value.enabled = true }
            value.starRating = plan?.initial
            value.pendingStarRating = plan?.pending
            value.peerOverrides = nil
            values[key] = value
        }
    }
}
