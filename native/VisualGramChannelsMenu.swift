import AccountContext
import Display
import Foundation
import ItemListUI
import ItemListPeerItem
import OverlayStatusController
import PresentationDataUtils
import SwiftSignalKit
import TelegramCore
import TelegramPresentationData
import UIKit

private enum VisualGramChannelQuery: Equatable {
    case username(String)
    case id(Int64)

    init?(_ input: String) {
        let value = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if let number = Int64(value) {
            let botChannelOffset: Int64 = 1_000_000_000_000
            let id = number < -botChannelOffset ? -(number + botChannelOffset) : number
            guard (1...0x00ff_ffff_ffff_ffff).contains(id) else { return nil }
            self = .id(id)
        } else if let name = VisualGramCollectionImport.username(from: value) {
            self = .username(name)
        } else {
            return nil
        }
    }
}

// A pasted post must not silently edit the same post number on a different channel.
private struct VisualGramChannelLink: Equatable {
    let channel: VisualGramChannelQuery
    let post: Int32?

    init?(_ input: String) {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if let query = VisualGramChannelQuery(text) {
            self.channel = query
            self.post = nil
            return
        }
        let url = text.contains("://") ? text : "https://" + text
        guard let parts = URLComponents(string: url), ["http", "https"].contains(parts.scheme?.lowercased() ?? ""),
              ["t.me", "telegram.me", "www.t.me", "www.telegram.me"].contains(parts.host?.lowercased() ?? ""),
              parts.user == nil, parts.password == nil, parts.port == nil,
              !(parts.queryItems ?? []).contains(where: { ["comment", "thread"].contains($0.name) }) else { return nil }
        var path = parts.path.split(separator: "/").map(String.init)
        if path.first == "s" { path.removeFirst() }
        if path.first == "c" {
            guard path.count == 3, let raw = Int64(path[1]), raw > 0,
                  let query = VisualGramChannelQuery(path[1]) else { return nil }
            self.channel = query
            path.removeFirst(2)
        } else {
            guard let first = path.first, !first.hasPrefix("@"),
                  let username = VisualGramCollectionImport.username(from: first) else { return nil }
            self.channel = .username(username)
            path.removeFirst()
        }
        if path.isEmpty { self.post = nil }
        else {
            guard path.count == 1, let value = Int32(path[0]), value > 0 else { return nil }
            self.post = value
        }
    }

    static func postNumber(_ input: String, channelId: Int64, usernames: [String]) -> Int32? {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if let id = Int32(text), id > 0 { return id }
        guard let link = Self(text), let post = link.post else { return nil }
        switch link.channel {
        case let .id(id):
            guard id == channelId else { return nil }
        case let .username(name):
            guard usernames.contains(where: { $0.lowercased() == name.lowercased() }) else { return nil }
        }
        return post
    }
}

private enum VisualGramMetric: Equatable {
    case subscribers
    case boosts
    case post(Int32)

    var title: String {
        switch self {
        case .subscribers: return "Подписчики"
        case .boosts: return "Бусты и уровень"
        case let .post(id): return "Публикация №\(id)"
        }
    }

    func fields(_ channel: VisualGramChannelRecord?) -> [String] {
        switch self {
        case .subscribers: return [channel?.subscriberCountOverride.map(String.init) ?? ""]
        case .boosts: return [channel?.boosts.map(String.init) ?? "", channel?.level.map(String.init) ?? ""]
        case let .post(id):
            let item = channel?.postMetrics?[String(id)]
            return [item?.views.map(String.init) ?? "", item?.reaction ?? "", item?.count.map(String.init) ?? ""]
        }
    }

    func save(_ fields: [String], store: VisualGramLocalAppearance, account: EnginePeer.Id, source: EnginePeer.Id,
              initial: VisualGramChannelProperties) -> Bool {
        guard fields.count == self.fields(nil).count else { return false }
        func number(_ index: Int) -> Int32? {
            let digits = fields[index].filter { !$0.isWhitespace }
            guard !digits.isEmpty else { return nil }
            guard digits.utf8.allSatisfy({ (48...57).contains($0) }) else { return -1 }
            return Int32(digits) ?? -1
        }
        switch self {
        case .subscribers:
            return store.setVisualChannelSubscriberCount(accountId: account, sourcePeerId: source, count: number(0), initial: initial)
        case .boosts:
            return store.setChannelMetrics(accountId: account, sourcePeerId: source, initial: initial, boosts: number(0), level: number(1))
        case let .post(id):
            let emoji = fields[1].trimmingCharacters(in: .whitespacesAndNewlines)
            return store.setChannelMetrics(accountId: account, sourcePeerId: source, initial: initial, post: id,
                views: number(0), reaction: emoji.isEmpty ? nil : emoji, count: number(2))
        }
    }
}

private enum VisualGramChannelsAction: Hashable {
    case choose, find, personal, unlink, preview, subscribers, boosts, posts, profile, usernames, gifts
    case saved(Int64)
    case post(Int32)
    case field(Int)
    case header(Int), note(Int), reset
}

private struct VisualGramChannelsMenuEntry: ItemListNodeEntry {
    enum Style: Equatable {
        case button(String, UIColor)
        case peer(EnginePeer)
        case input(String, Bool)
        case action
        case destructive
        case header
        case note
    }
    let stableId: VisualGramChannelsAction
    let position: Int
    let section: ItemListSectionId
    let title: String
    let label: String
    let style: Style
    let theme: PresentationTheme

    static func < (lhs: Self, rhs: Self) -> Bool {
        lhs.section == rhs.section ? lhs.position < rhs.position : lhs.section < rhs.section
    }

    func item(presentationData: ItemListPresentationData, arguments: Any) -> ListViewItem {
        let actions = arguments as! VisualGramChannelsMenuActions
        let open = { actions.open(self.stableId) }
        switch self.style {
        case let .button(name, color):
            return ItemListDisclosureItem(presentationData: presentationData, systemStyle: .glass,
                icon: duckGramMenuIcon(name, color), title: self.title, label: self.label,
                sectionId: self.section, style: .blocks, action: open)
        case let .peer(peer):
            let data = actions.context.sharedContext.currentPresentationData.with { $0 }
            return ItemListPeerItem(presentationData: presentationData, systemStyle: .glass,
                dateTimeFormat: data.dateTimeFormat, nameDisplayOrder: data.nameDisplayOrder,
                context: actions.context, peer: peer, presence: nil, text: .text(self.label, .secondary),
                label: .none, editing: ItemListPeerItemEditing(editable: false, editing: false, revealed: nil),
                switchValue: nil, enabled: true, selectable: true, sectionId: self.section, action: open,
                setPeerIdWithRevealedOptions: { _, _ in }, removePeer: { _ in })
        case let .input(placeholder, numeric):
            return ItemListSingleLineInputItem(presentationData: presentationData, systemStyle: .glass,
                title: NSAttributedString(string: self.title, attributes: [
                    .font: Font.regular(presentationData.fontSize.itemListBaseFontSize),
                    .foregroundColor: presentationData.theme.list.itemPrimaryTextColor
                ]), text: self.label, placeholder: placeholder,
                type: numeric ? .number : .regular(capitalization: false, autocorrection: false), returnKeyType: .done,
                spacing: self.title.isEmpty ? 0 : 10, clearType: .onFocus, selectAllOnFocus: numeric,
                sectionId: self.section, textUpdated: { actions.update(self.stableId, text: $0) },
                action: { actions.submit() })
        case .action, .destructive:
            return ItemListActionItem(presentationData: presentationData, systemStyle: .glass, title: self.title,
                kind: self.style == .destructive ? .destructive : .generic, alignment: .natural, sectionId: self.section,
                style: .blocks, action: open)
        case .header:
            return ItemListSectionHeaderItem(presentationData: presentationData, text: self.title, multiline: true, sectionId: self.section)
        case .note:
            return ItemListTextItem(presentationData: presentationData, text: .plain(self.title), sectionId: self.section)
        }
    }
}

private struct VisualGramChannelTarget {
    let id: EnginePeer.Id
    let peer: EnginePeer?
    let base: VisualGramChannelProperties

    init?(peer: EnginePeer) {
        guard case let .channel(channel) = peer, case let .broadcast(info) = channel.info, !peer.isMonoForum else { return nil }
        self.id = peer.id
        self.peer = peer
        self.base = VisualGramChannelProperties(title: channel.title, username: peer.addressName,
            verified: channel.flags.contains(.isVerified), signaturesEnabled: info.flags.contains(.messagesShouldHaveSignatures),
            showAuthors: info.flags.contains(.messagesShouldHaveProfiles), color: channel.nameColor?.rawValue)
    }

    init(saved: VisualGramChannelRecord) {
        self.id = EnginePeer.Id(saved.sourcePeerId)
        self.peer = nil
        self.base = saved.properties
    }

    var usernames: [String] {
        if let peer, case let .channel(channel) = peer {
            var result = channel.usernames.filter { $0.flags.contains(.isActive) }.map { $0.username }
            if let name = peer.addressName { result.append(name) }
            return result
        }
        return self.base.username.map { [$0] } ?? []
    }
}

private final class VisualGramChannelsMenuActions {
    let context: AccountContext
    private let store = VisualGramLocalAppearance.shared
    private let lookup = MetaDisposable()
    private var lookupToken: UUID?
    weak var controller: ItemListController?
    private let source: EnginePeer.Id?
    private let metric: VisualGramMetric?
    private let original: [String]
    private var fields: [String]
    let input: ValuePromise<[String]>
    var target: VisualGramChannelTarget?
    var peers: [EnginePeer.Id: EnginePeer?] = [:]

    init(context: AccountContext, source: EnginePeer.Id?, target: VisualGramChannelTarget?, metric: VisualGramMetric?) {
        self.context = context
        self.source = source
        self.target = target
        self.metric = metric
        let initial = source.flatMap { VisualGramLocalAppearance.shared.visualChannel(accountId: context.account.peerId, sourcePeerId: $0) }
        let values = metric?.fields(initial) ?? [""]
        self.original = values
        self.fields = values
        self.input = ValuePromise(values, ignoreRepeated: true)
    }

    deinit {
        self.lookup.dispose()
    }

    func update(_ field: VisualGramChannelsAction, text: String) {
        guard case let .field(index) = field, self.fields.indices.contains(index) else { return }
        self.fields[index] = text
        self.input.set(self.fields)
    }

    func submit() {
        if self.metric != nil { self.save(reset: false) }
        else if self.fields[0].trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { self.controller?.view.endEditing(true) }
        else { self.open(.find) }
    }

    func open(_ action: VisualGramChannelsAction) {
        guard VisualGramActivation.shared.hasAccess, let controller = self.controller, self.lookupToken == nil else { return }
        controller.view.endEditing(true)
        let account = self.context.account.peerId
        switch action {
        case .choose:
            let picker = self.context.sharedContext.makePeerSelectionController(PeerSelectionControllerParams(
                context: self.context, filter: [.onlyChannels, .excludeGroups, .excludeUsers, .excludeBots, .excludeSecretChats,
                    .excludeSavedMessages, .doNotSearchMessages, .displaySearchPeerDetails],
                hasContactSelector: false, hasGlobalSearch: true, title: "Выбери канал"))
            picker.peerSelected = { [weak self, weak picker] peer, _ in
                guard let self, let picker, VisualGramActivation.shared.hasAccess,
                      let selected = VisualGramChannelTarget(peer: peer) else { return }
                picker.peerSelected = nil
                picker.replace(with: self.card(selected))
            }
            controller.push(picker)
        case .find:
            if let target = self.target {
                guard let post = VisualGramChannelLink.postNumber(self.fields[0],
                    channelId: target.id.id._internalGetInt64Value(), usernames: target.usernames) else {
                    self.message("Укажи номер публикации или ссылку на пост этого канала.")
                    return
                }
                self.open(.post(post))
            } else if let link = VisualGramChannelLink(self.fields[0]) {
                self.find(link.channel, post: link.post)
            } else {
                self.message("Укажи @юзернейм, ID канала или ссылку t.me.")
            }
        case let .saved(raw):
            let id = EnginePeer.Id(raw)
            if let peer = self.peers[id] ?? nil, let selected = VisualGramChannelTarget(peer: peer) {
                controller.push(self.card(selected))
            } else if let saved = self.store.visualChannel(accountId: account, sourcePeerId: id) {
                controller.push(self.card(VisualGramChannelTarget(saved: saved)))
            } else {
                self.find(.id(id.id._internalGetInt64Value()), post: nil)
            }
        case .reset:
            self.save(reset: true)
        case .unlink:
            guard self.source == nil || self.source == self.store.profileChannel(accountId: account) else { return }
            self.changeProfile(nil)
        default:
            guard let target = self.target else { self.message("Канал недоступен."); return }
            switch action {
            case .preview:
                guard let peer = target.peer else {
                    self.find(.id(target.id.id._internalGetInt64Value()), post: nil)
                    return
                }
                self.context.sharedContext.pushPeerInfoController(context: self.context, peer: peer, mode: .generic,
                    source: controller, push: { [weak controller] in controller?.push($0) })
            case .personal: self.changeProfile(target)
            case .subscribers: controller.push(self.card(target, metric: .subscribers))
            case .boosts: controller.push(self.card(target, metric: .boosts))
            case .posts: controller.push(self.card(target, posts: true))
            case let .post(id): controller.push(self.card(target, metric: .post(id)))
            case .profile, .usernames, .gifts:
                let section: Int32 = action == .profile ? 0 : (action == .usernames ? 9 : 1)
                controller.push(duckGramSection(context: self.context, section: section, target: target.id,
                    title: target.base.title, groupOnly: action == .profile))
            default: break
            }
        }
    }

    private func card(_ target: VisualGramChannelTarget, posts: Bool = false, metric: VisualGramMetric? = nil) -> ViewController {
        visualGramChannelScreen(context: self.context, source: target.id, initial: target, posts: posts, metric: metric)
    }

    private func find(_ query: VisualGramChannelQuery, post: Int32?) {
        guard self.lookupToken == nil, let controller = self.controller else { return }
        let token = UUID()
        self.lookupToken = token
        let context = self.context
        let theme = context.sharedContext.currentPresentationData.with { $0 }.theme
        let progress = OverlayStatusController(theme: theme, type: .loading(cancelled: { [weak self] in
            guard let self, self.lookupToken == token else { return }
            self.lookupToken = nil
            self.lookup.set(nil)
        }))
        controller.present(progress, in: .window(.root))
        let resolve: Signal<EnginePeer?, NoError>
        switch query {
        case let .username(name):
            resolve = context.engine.peers.resolvePeerByName(name: name, referrer: nil)
            |> filter { if case .result = $0 { return true }; return false }
            |> map { if case let .result(peer) = $0 { return peer }; return nil }
        case let .id(id):
            let sourceId = EnginePeer.Id(namespace: Namespaces.Peer.CloudChannel, id: ._internalFromInt64Value(id))
            resolve = context.engine.data.get(TelegramEngine.EngineData.Item.Peer.Peer(id: sourceId))
            |> mapToSignal { cached in
                if let cached { return .single(cached) }
                return context.engine.peers.findChannelById(channelId: id)
            }
        }
        let signal = resolve
        |> then(.single(nil))
        |> take(1)
        |> timeout(12.0, queue: .mainQueue(), alternate: .single(nil))
        |> deliverOnMainQueue
        self.lookup.set(signal.start(next: { [weak self, weak progress] peer in
            guard let self, self.lookupToken == token else { return }
            self.lookupToken = nil
            progress?.dismiss()
            guard VisualGramActivation.shared.hasAccess, let peer, let target = VisualGramChannelTarget(peer: peer) else {
                self.message("Канал недоступен. Проверь ссылку или укажи @юзернейм канала.")
                return
            }
            self.controller?.push(self.card(target, metric: post.map(VisualGramMetric.post)))
        }))
    }

    private func changeProfile(_ target: VisualGramChannelTarget?) {
        let account = self.context.account.peerId
        let previous = self.store.profileChannel(accountId: account)
        guard previous != target?.id else { return }
        let text: String
        if let target {
            text = "Показывать «\(target.base.title)» в твоём профиле?"
        } else {
            text = "Вернутся настройки Telegram."
        }
        let alert = textAlertController(context: self.context,
            title: target == nil ? "Убрать канал из профиля?" : (previous == nil ? "Добавить в профиль?" : "Заменить канал в профиле?"),
            text: text, actions: [
                TextAlertAction(type: .genericAction, title: "Отмена", action: {}),
                TextAlertAction(type: .defaultAction, title: target == nil ? "Убрать" : "Показать", action: { [weak self] in
                    guard let self else { return }
                    if !VisualGramActivation.shared.hasAccess || !self.store.setProfileChannel(accountId: account, channelId: target?.id, replacing: previous) {
                        self.message("Не удалось сохранить. Проверь текущий канал в профиле.")
                    }
                })
            ])
        self.controller?.present(alert, in: .window(.root))
    }

    func save(reset: Bool) {
        guard VisualGramActivation.shared.hasAccess, let target = self.target, let metric = self.metric else { return }
        let account = self.context.account.peerId
        guard metric.fields(self.store.visualChannel(accountId: account, sourcePeerId: target.id)) == self.original else {
            self.message("Настройки изменились. Открой этот экран заново.")
            return
        }
        let updated = reset ? metric.fields(nil) : self.fields
        guard updated != self.original else {
            self.controller?.view.endEditing(true)
            return
        }
        guard metric.save(updated, store: self.store, account: account, source: target.id, initial: target.base) else {
            if case .post = metric {
                self.message("Проверь просмотры. Для реакции укажи один эмодзи и количество до 1 000 000 000.")
            } else {
                self.message("Не удалось сохранить. Проверь целые числа и доступ.")
            }
            return
        }
        self.controller?.dismiss()
    }

    private func message(_ text: String) {
        self.controller?.present(textAlertController(context: self.context, title: nil, text: text,
            actions: [TextAlertAction(type: .defaultAction, title: "ОК", action: {})]), in: .window(.root))
    }
}

private struct VisualGramChannelRows {
    let theme: PresentationTheme
    var entries: [VisualGramChannelsMenuEntry] = []

    mutating func add(_ id: VisualGramChannelsAction, _ section: ItemListSectionId, _ title: String, _ label: String,
                      _ style: VisualGramChannelsMenuEntry.Style) {
        self.entries.append(.init(stableId: id, position: self.entries.count, section: section, title: title,
            label: label, style: style, theme: self.theme))
    }

    mutating func selection(text: String, selected: EnginePeer.Id?, records: [VisualGramChannelRecord], peers: [EnginePeer.Id: EnginePeer?]) {
        self.add(.choose, 0, "Выбрать канал", "", .button("megaphone.fill", .systemBlue))
        self.add(.field(0), 0, "", text, .input("@юзернейм, ссылка или ID", false))
        if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            self.add(.find, 0, "Открыть", "", .action)
        }
        if let selected {
            self.add(.header(1), 1, "Канал в профиле", "", .header)
            let fallback = records.first { $0.sourcePeerId == selected.toInt64() }?.properties.title
            let peer = peers[selected] ?? nil
            self.add(.saved(selected.toInt64()), 1, fallback ?? "Канал", peer?.addressName.map { "@" + $0 } ?? "Настроить",
                peer.map(VisualGramChannelsMenuEntry.Style.peer) ?? .button("person.crop.circle.fill", .systemGreen))
            self.add(.unlink, 1, "Убрать из профиля", "", .destructive)
        }
        let others = records.filter { $0.sourcePeerId != selected?.toInt64() }
        if !others.isEmpty {
            self.add(.header(2), 2, "Настроенные каналы", "", .header)
            for channel in others {
                let peer = peers[EnginePeer.Id(channel.sourcePeerId)] ?? nil
                let label = peer?.addressName.map { "@" + $0 } ?? channel.properties.username.map { "@" + $0 } ?? "Настроить"
                self.add(.saved(channel.sourcePeerId), 2, channel.properties.title, label,
                    peer.map(VisualGramChannelsMenuEntry.Style.peer) ?? .button("megaphone.fill", .systemTeal))
            }
        }
    }

    mutating func card(target: VisualGramChannelTarget, record: VisualGramChannelRecord?, selected: EnginePeer.Id?, account: EnginePeer.Id) {
        let name = target.base.username.map { " · @" + $0 } ?? ""
        self.add(.preview, 0, target.base.title, "Открыть профиль" + name,
            target.peer.map(VisualGramChannelsMenuEntry.Style.peer) ?? .button("megaphone.fill", .systemBlue))
        if selected == target.id {
            self.add(.unlink, 0, "Убрать из профиля", "", .destructive)
        } else {
            self.add(.personal, 0, selected == nil ? "Добавить в профиль" : "Заменить канал в профиле", "", .action)
        }
        let subscribers = record?.subscriberCountOverride.map(String.init) ?? ""
        let boosts = record?.boosts.map(String.init)
        let level = record?.level.map { "Ур. " + String($0) }
        self.add(.subscribers, 1, "Подписчики", subscribers, .button("person.2.fill", .systemBlue))
        self.add(.boosts, 1, "Бусты и уровень", [boosts, level].compactMap { $0 }.joined(separator: " · "), .button("bolt.fill", .systemPurple))
        self.add(.posts, 1, "Просмотры и реакции", record?.postMetrics.map { String($0.count) } ?? "", .button("eye.fill", .systemOrange))
        self.add(.note(1), 1, "Для быстрого доступа удерживай пост в канале и выбери «Статистика DuckGram».", "", .note)
        let appearance = VisualGramLocalAppearance.shared.appearance(accountId: account, targetPeerId: target.id)
        self.add(.profile, 2, "Верификация", appearance.visualGramVerificationOrganization ?? "", .button("checkmark.seal.fill", .systemBlue))
        self.add(.usernames, 2, "NFT-юзернеймы", appearance.usernames.isEmpty ? "" : String(appearance.usernames.count), .button("at", .systemTeal))
        self.add(.gifts, 2, "Подарки и NFT", "", .button("gift.fill", .systemPink))
    }

    mutating func publications(text: String, record: VisualGramChannelRecord?) {
        self.add(.field(0), 0, "", text, .input("Ссылка или № поста", false))
        if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { self.add(.find, 0, "Открыть", "", .action) }
        self.add(.note(0), 0, "Можно также удержать пост в канале и выбрать «Статистика DuckGram».", "", .note)
        if let items = record?.postMetrics, !items.isEmpty {
            self.add(.header(1), 1, "Настроенные публикации", "", .header)
            for post in items.keys.compactMap({ Int32($0) }).sorted(by: >) {
                guard let item = items[String(post)] else { continue }
                var labels: [String] = []
                if let views = item.views { labels.append("👁 " + String(views)) }
                if let emoji = item.reaction, let count = item.count { labels.append(emoji + " " + String(count)) }
                self.add(.post(post), 1, "Пост №\(post)", labels.joined(separator: "   "), .button("doc.text.fill", .systemBlue))
            }
        }
    }

    mutating func editor(metric: VisualGramMetric, title: String, fields: [String], hasValues: Bool) {
        self.add(.header(0), 0, title, "", .header)
        switch metric {
        case .subscribers:
            self.add(.field(0), 0, "Подписчики", fields[0], .input("Количество", true))
        case .boosts:
            self.add(.field(0), 0, "Бусты", fields[0], .input("Количество", true))
            self.add(.field(1), 0, "Уровень", fields[1], .input("0–100", true))
        case .post:
            self.add(.field(0), 0, "Просмотры", fields[0], .input("Количество", true))
            self.add(.header(1), 1, "Реакция", "", .header)
            self.add(.field(1), 1, "Эмодзи", fields[1], .input("Например, 🔥", false))
            self.add(.field(2), 1, "Количество", fields[2], .input("0–1 млрд", true))
        }
        self.add(.note(2), 2, "Оставь поле пустым, чтобы видеть значение Telegram. Изменения действуют только в DuckGram.", "", .note)
        if hasValues { self.add(.reset, 3, "Сбросить изменения", "", .destructive) }
    }
}

private func visualGramChannelScreen(context: AccountContext, source: EnginePeer.Id?, initial: VisualGramChannelTarget?,
                                     posts: Bool = false, metric: VisualGramMetric? = nil) -> ViewController {
    let store = VisualGramLocalAppearance.shared
    let account = context.account.peerId
    let actions = VisualGramChannelsMenuActions(context: context, source: source, target: initial, metric: metric)
    let ids = store.changes
    |> map { _ -> [EnginePeer.Id] in
        if let source { return [source] }
        var result = store.visualChannels(accountId: account).map { EnginePeer.Id($0.sourcePeerId) }
        if let selected = store.profileChannel(accountId: account), !result.contains(selected) { result.append(selected) }
        return result
    }
    |> distinctUntilChanged
    let peers = ids
    |> mapToSignal { ids -> Signal<[EnginePeer.Id: EnginePeer?], NoError> in
        guard !ids.isEmpty else { return .single([:]) }
        return context.engine.data.subscribe(EngineDataMap(ids.map { TelegramEngine.EngineData.Item.Peer.Peer(id: $0) }))
    }
    let signal = combineLatest(context.sharedContext.presentationData, store.changes, actions.input.get(), peers)
    |> deliverOnMainQueue
    |> map { presentationData, _, fields, peers -> (ItemListControllerState, (ItemListNodeState, Any)) in
        actions.peers = peers
        let selected = store.profileChannel(accountId: account)
        let presentation = ItemListPresentationData(presentationData)
        var rows = VisualGramChannelRows(theme: presentationData.theme)
        var title = "Каналы"
        var save: ItemListNavigationButton?
        if let source {
            let record = store.visualChannel(accountId: account, sourcePeerId: source)
            let peer = peers[source] ?? nil
            let current = peer.flatMap { VisualGramChannelTarget(peer: $0) } ?? initial ?? record.map { VisualGramChannelTarget(saved: $0) }
            actions.target = current
            if let current {
                if let metric {
                    title = metric.title
                    let previous = metric.fields(record)
                    rows.editor(metric: metric, title: current.base.title, fields: fields, hasValues: previous != metric.fields(nil))
                    save = ItemListNavigationButton(content: .text("Готово"), style: .bold, enabled: fields != previous, action: { actions.submit() })
                } else if posts {
                    title = "Публикации"
                    rows.publications(text: fields[0], record: record)
                } else {
                    title = current.base.title
                    rows.card(target: current, record: record, selected: selected, account: account)
                }
            } else {
                rows.add(.note(0), 0, "Канал недоступен.", "", .note)
            }
        } else {
            rows.selection(text: fields[0], selected: selected, records: store.visualChannels(accountId: account), peers: peers)
        }
        let state = ItemListControllerState(presentationData: presentation, title: .text(title),
            leftNavigationButton: nil, rightNavigationButton: save,
            backNavigationButton: ItemListBackButton(title: presentationData.strings.Common_Back))
        let list = ItemListNodeState(presentationData: presentation, entries: rows.entries, style: .blocks, animateChanges: false)
        return (state, (list, actions))
    }
    let controller = ItemListController(context: context, state: signal)
    actions.controller = controller
    return controller
}

func visualGramChannelsMenuController(context: AccountContext, source: EnginePeer.Id? = nil) -> ViewController {
    visualGramChannelScreen(context: context, source: source, initial: nil)
}

public func duckGramPostMetricsController(context: AccountContext, peer: EnginePeer, post: Int32) -> ViewController? {
    guard VisualGramActivation.shared.hasAccess, post > 0, let selected = VisualGramChannelTarget(peer: peer) else { return nil }
    return visualGramChannelScreen(context: context, source: peer.id, initial: selected, metric: .post(post))
}
