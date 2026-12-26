import Foundation
import Postbox
import SwiftSignalKit

/// Private draft data only. No Telegram setting is modified by these editors.
public struct VisualGramBusinessDrafts: Codable, Equatable {
    /// Store just the exception IDs in the private backup. Resolve names and
    /// avatars from the active account's own peer database when editing.
    public struct PrivacyRule: Codable, Equatable {
        public enum Scope: String, Codable { case everybody, contacts, nobody }
        public let scope: Scope
        public var allowed: [Int64] = []
        public var denied: [Int64] = []
        public var premium = false
        public var bots = false
        public var friends = false

        public init(_ value: SelectivePrivacySettings) {
            switch value {
            case let .enableEveryone(denied):
                self.scope = .everybody
                self.denied = denied.keys.map { $0.toInt64() }.sorted()
            case let .enableContacts(allowed, denied, premium, bots):
                self.scope = .contacts
                self.allowed = allowed.keys.map { $0.toInt64() }.sorted()
                self.denied = denied.keys.map { $0.toInt64() }.sorted()
                self.premium = premium
                self.bots = bots
            case let .disableEveryone(allowed, friends, premium, bots):
                self.scope = .nobody
                self.allowed = allowed.keys.map { $0.toInt64() }.sorted()
                self.friends = friends
                self.premium = premium
                self.bots = bots
            }
        }

        public var setting: SelectivePrivacySettings {
            switch self.scope {
            case .everybody:
                return .enableEveryone(disableFor: [:])
            case .contacts:
                return .enableContacts(enableFor: [:], disableFor: [:], enableForPremium: self.premium, enableForBots: self.bots)
            case .nobody:
                return .disableEveryone(enableFor: [:], enableForCloseFriends: self.friends, enableForPremium: self.premium, enableForBots: self.bots)
            }
        }
    }

    public var voiceRule: PrivacyRule?
    public var giftRule: PrivacyRule?
    public var giftRestrictions: TelegramDisallowedGifts?
    public var showGiftButton: Bool?
    public var archiveIncoming: Bool?
    public var requirePremium: Bool?
    public var hideReadTime: Bool?
    public struct Reply: Codable, Equatable {
        public let id: Int32
        public var shortcut: String
        public var text: String
    }

    public var intro: TelegramBusinessIntro?
    public var greeting: TelegramBusinessGreetingMessage?
    public var away: TelegramBusinessAwayMessage?
    public var bot: TelegramAccountConnectedBot?
    public var replies: [Reply] = []
    public var links: [TelegramBusinessChatLinks.Link] = []

    public mutating func saveReply(shortcut: String, text: String) {
        guard !text.isEmpty && !shortcut.isEmpty else { return }
        if let index = self.replies.firstIndex(where: { $0.shortcut.lowercased() == shortcut.lowercased() }) {
            self.replies[index].text = text
        } else {
            // A local ID must never be valid for a remote shortcut.
            var id: Int32 = -1
            let reserved = Set(self.replies.map(\.id))
            while reserved.contains(id) {
                guard id != Int32.min else { return }
                id -= 1
            }
            self.replies.append(Reply(id: id, shortcut: shortcut, text: text))
        }
    }

    public mutating func deleteReplies(ids: [Int32]) {
        let removed = Set(ids)
        self.replies.removeAll { removed.contains($0.id) }
        if let id = self.greeting?.shortcutId, removed.contains(id) { self.greeting = nil }
        if let id = self.away?.shortcutId, removed.contains(id) { self.away = nil }
    }

    public mutating func reorderReplies(ids: [Int32]) {
        var order: [Int32: Int] = [:]
        for (index, id) in ids.enumerated() { order[id] = index }
        self.replies.sort { order[$0.id, default: Int.max] < order[$1.id, default: Int.max] }
    }

    public func list(accountId: EnginePeer.Id) -> ShortcutMessageList {
        let items = self.replies.compactMap { reply -> ShortcutMessageList.Item? in
            guard reply.id < 0 else { return nil }
            var version: UInt32 = 2166136261
            for byte in reply.text.utf8 { version = (version ^ UInt32(byte)) &* 16777619 }
            let message = Message(
                stableId: UInt32(bitPattern: reply.id), stableVersion: version,
                id: MessageId(peerId: accountId, namespace: Int32.max - 43, id: reply.id),
                globallyUniqueId: nil, groupingKey: nil, groupInfo: nil, threadId: nil, timestamp: 0,
                flags: [], tags: [], globalTags: [], localTags: [], customTags: [], forwardInfo: nil,
                author: nil, text: reply.text, attributes: [], media: [], peers: SimpleDictionary<PeerId, Peer>(),
                associatedMessages: SimpleDictionary<MessageId, Message>(), associatedMessageIds: [],
                associatedMedia: [:], associatedThreadInfo: nil, associatedStories: [:]
            )
            return ShortcutMessageList.Item(id: reply.id, shortcut: reply.shortcut, topMessage: EngineMessage(message), totalCount: 1)
        }
        return ShortcutMessageList(items: items, isLoading: false)
    }
}

public extension VisualGramLocalAppearance {
    func visualPremiumTarget(accountId: EnginePeer.Id, realPremium: Bool) -> EnginePeer.Id? {
        return !realPremium && self.hasVisualPremium(accountId: accountId) ? accountId : nil
    }

    @discardableResult
    func saveVisualProfile(target: EnginePeer.Id, requiresPremium: Bool, _ edit: (inout VisualGramAppearance) -> Void) -> Bool {
        var accepted = false
        let saved = self.updateValues(recordOperations: false) { values in
            let key = String(target.toInt64())
            var profile = values[key] ?? VisualGramAppearance()
            guard !requiresPremium || (profile.enabled && profile.premium) else { return }
            edit(&profile)
            profile.peerOverrides = nil
            values[key] = profile
            accepted = true
        }
        return saved && accepted
    }

    func businessDrafts(accountId: EnginePeer.Id) -> VisualGramBusinessDrafts {
        let profile = self.appearance(accountId: accountId)
        guard profile.enabled && profile.premium, let data = profile.premiumBusinessData,
              let drafts = try? JSONDecoder().decode(VisualGramBusinessDrafts.self, from: data) else {
            return VisualGramBusinessDrafts()
        }
        return drafts
    }

    @discardableResult
    func saveBusinessDrafts(accountId: EnginePeer.Id, _ edit: (inout VisualGramBusinessDrafts) -> Void) -> Bool {
        return self.editPrivateDrafts(accountId: accountId) { _, drafts in edit(&drafts) }
    }

    func saveVisualIncoming(accountId: EnginePeer.Id, value: GlobalPrivacySettings.NonContactChatsPrivacy) -> Bool {
        return self.editPrivateDrafts(accountId: accountId) { profile, drafts in
            if case let .paidMessages(stars) = value {
                profile.demoMessageStars = stars.value
                drafts.requirePremium = nil
            } else {
                profile.demoMessageStars = nil
                drafts.requirePremium = value == .requirePremium
            }
        }
    }

    private func editPrivateDrafts(accountId: EnginePeer.Id, _ edit: (inout VisualGramAppearance, inout VisualGramBusinessDrafts) -> Void) -> Bool {
        var encoded = false
        let saved = self.saveVisualProfile(target: accountId, requiresPremium: true) { profile in
            var drafts = VisualGramBusinessDrafts()
            if let data = profile.premiumBusinessData {
                guard let current = try? JSONDecoder().decode(VisualGramBusinessDrafts.self, from: data) else { return }
                drafts = current
            }
            var updated = profile
            edit(&updated, &drafts)
            guard let data = try? JSONEncoder().encode(drafts) else { return }
            updated.premiumBusinessData = data
            profile = updated
            encoded = true
        }
        return saved && encoded
    }

    func visualShortcutSignal(accountId: EnginePeer.Id) -> Signal<ShortcutMessageList, NoError> {
        return self.changes
        |> map { _ in self.businessDrafts(accountId: accountId).replies }
        |> distinctUntilChanged
        |> map { replies -> ShortcutMessageList in
            var drafts = VisualGramBusinessDrafts()
            drafts.replies = replies
            return drafts.list(accountId: accountId)
        }
    }
}
