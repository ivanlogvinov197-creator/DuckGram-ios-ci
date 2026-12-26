import Foundation
import Postbox

public extension VisualGramLocalAppearance {
    func localFolderOrder(_ filters: [ChatListFilter], accountId: EnginePeer.Id) -> [ChatListFilter] {
        let state = self.appearance(accountId: accountId)
        guard state.enabled && state.premium, let order = state.premiumFolderOrder else { return filters }
        var result: [ChatListFilter] = []
        var remaining = filters
        for id in order {
            if let i = remaining.firstIndex(where: { $0.id == id }) { result.append(remaining.remove(at: i)) }
        }
        return result + remaining
    }

    func setLocalFolderOrder(_ ids: [Int32], accountId: EnginePeer.Id) {
        guard !ids.isEmpty, self.hasVisualPremium(accountId: accountId) else { return }
        self.update(accountId: accountId) { $0.premiumFolderOrder = ids }
    }

    // Only presentation copies receive the override. The real filter, quota and
    // folder membership stay under the control of the Telegram engine.
    func folderWithLocalColor(_ filter: ChatListFilter, accountId: EnginePeer.Id) -> ChatListFilter {
        guard case let .filter(id, title, emoticon, original) = filter else { return filter }
        let state = self.appearance(accountId: accountId)
        guard state.enabled, state.premium, let raw = state.premiumFolderColors?[String(id)] else { return filter }
        var data = original
        data.color = raw < 0 ? nil : PeerNameColor(rawValue: raw)
        return .filter(id: id, title: title, emoticon: emoticon, data: data)
    }

    func setLocalFolderColor(_ color: PeerNameColor?, filterId: Int32, accountId: EnginePeer.Id) {
        guard filterId > 0, self.hasVisualPremium(accountId: accountId) else { return }
        self.update(accountId: accountId) { state in
            var colors = state.premiumFolderColors ?? [:]
            colors[String(filterId)] = color?.rawValue ?? -1
            state.premiumFolderColors = colors
        }
    }

    func localFolderTags(accountId: EnginePeer.Id, fallback: Bool) -> Bool {
        let state = self.appearance(accountId: accountId)
        guard state.enabled && state.premium else { return fallback }
        return state.premiumFolderTags ?? fallback
    }

    func setLocalFolderTags(_ enabled: Bool, accountId: EnginePeer.Id) {
        guard self.hasVisualPremium(accountId: accountId) else { return }
        self.update(accountId: accountId) { $0.premiumFolderTags = enabled }
    }
}
