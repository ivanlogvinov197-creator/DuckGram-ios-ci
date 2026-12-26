import Foundation
import UIKit
import TelegramCore
import SwiftSignalKit
import Display
import AccountContext

/// Drives Telegram's own ProfileLevelRatingBarComponent, including its level wrap.
final class DuckGramRatingPlayback {
    private let plan: VisualGramRatingPlan
    private let accountId: EnginePeer.Id
    private let peerId: EnginePeer.Id
    private let subscription = MetaDisposable()
    private var timer: Foundation.Timer?
    private(set) var applied = false
    private var seenKey: String { return Self.key(self.accountId) }

    private static func key(_ accountId: EnginePeer.Id) -> String {
        return "DuckGram.rating.seen.v1.\(accountId.toInt64())"
    }

    fileprivate static func unseen(_ plan: VisualGramRatingPlan, accountId: EnginePeer.Id) -> Bool {
        guard let id = plan.transitionId else { return false }
        return UserDefaults.standard.string(forKey: self.key(accountId)) != id
    }

    var rating: TelegramStarRating {
        if self.applied, let pending = self.plan.pending { return pending.rating }
        return self.plan.initial
    }

    var pending: TelegramStarPendingRating? {
        return self.applied ? nil : self.plan.pending
    }

    init?(context: AccountContext, peerId: EnginePeer.Id, rating: TelegramStarRating,
          pending: TelegramStarPendingRating?, invalidate: @escaping () -> Void, refresh: @escaping (Bool) -> Void) {
        self.accountId = context.account.peerId
        self.peerId = peerId
        let store = VisualGramLocalAppearance.shared
        let source = store.appearance(accountId: self.accountId, targetPeerId: peerId)
        guard source.enabled, let plan = source.ratingPlan, let scheduled = plan.pending,
              (rating == plan.initial && pending == scheduled) ||
              (rating == scheduled.rating && pending == nil && Double(scheduled.timestamp) <= Date().timeIntervalSince1970)
        else { return nil }
        self.plan = plan
        let due = Date(timeIntervalSince1970: Double(scheduled.timestamp))
        let replay = peerId == self.accountId && Self.unseen(plan, accountId: self.accountId)
        if due <= Date() && (!replay || UIAccessibility.isReduceMotionEnabled) {
            self.applied = true
            self.markSeen()
            return
        }
        // Dismissing immediately during the entrance must not reopen the sheet.
        if due <= Date() { self.markSeen() }
        // Allow the initial bar to lay out before playing a transition missed in background.
        let fire = max(due, Date().addingTimeInterval(0.42))
        let timer = Foundation.Timer(fire: fire, interval: 0, repeats: false) { [weak self] _ in
            guard let self else { return }
            let latest = store.appearance(accountId: self.accountId, targetPeerId: self.peerId)
            guard latest.enabled, latest.ratingPlan == self.plan else { return }
            self.applied = true
            self.markSeen()
            refresh(!UIAccessibility.isReduceMotionEnabled)
        }
        self.timer = timer
        RunLoop.main.add(timer, forMode: .common)
        self.subscription.set((store.changes |> deliverOnMainQueue).start(next: { [weak self] _ in
            guard let self, !self.applied else { return }
            let latest = store.appearance(accountId: self.accountId, targetPeerId: self.peerId)
            if !latest.enabled || latest.ratingPlan != self.plan {
                self.timer?.invalidate()
                self.timer = nil
                invalidate()
            }
        }))
    }

    private func markSeen() {
        if self.peerId == self.accountId, let id = self.plan.transitionId {
            UserDefaults.standard.set(id, forKey: self.seenKey)
        }
    }

    deinit {
        self.subscription.dispose()
        self.timer?.invalidate()
    }
}

public extension ProfileLevelInfoScreen {
    // Only the visible, own profile may present a new sheet. A chat or another
    // person's profile is never interrupted, including on return from background.
    static func duckGramShowLevelUp(from host: ViewController?, context: AccountContext, peer: EnginePeer?) {
        guard let host, let peer, peer.id == context.account.peerId else { return }
        DispatchQueue.main.async { [weak host] in
            guard let host, host.isViewLoaded, host.view.window != nil, !host.isBeingDismissed,
                  host.presentedViewController == nil, host.navigationController?.topViewController === host,
                  UIApplication.shared.applicationState == .active else { return }
            let state = VisualGramLocalAppearance.shared.appearance(accountId: peer.id)
            guard state.enabled, let plan = state.ratingPlan, let pending = plan.pending,
                  Double(pending.timestamp) <= Date().timeIntervalSince1970,
                  DuckGramRatingPlayback.unseen(plan, accountId: peer.id) else { return }
            host.push(ProfileLevelInfoScreen(context: context, peer: peer, starRating: pending.rating,
                pendingStarRating: nil, customTheme: context.sharedContext.currentPresentationData.with { $0 }.theme))
        }
    }
}
