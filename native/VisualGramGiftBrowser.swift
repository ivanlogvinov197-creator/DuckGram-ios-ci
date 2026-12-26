import UIKit
import Display
import TelegramCore
import TelegramPresentationData
import AccountContext
import SwiftSignalKit

// The same list is used for both tabs, so a tab change never pushes another controller.
final class DuckGramGiftBrowser: NSObject {
    enum Filter: String {
        case all = "Все подарки", nft = "Только NFT", ordinary = "Обычные подарки"
        case pending = "Отложенные", sent = "Отправка", received = "Получение", copy = "Копирование коллекции"
        case upgrade = "Улучшение", craft = "Крафт", purchase = "Покупка", transfer = "Передача"

        func includes(_ row: VisualGramListRow) -> Bool {
            if self == .all { return true }
            if row.isPending || self == .pending { return self == .pending && row.isPending }
            guard let gift = row.gift else { return false }
            if self == .nft { return row.isNFT }
            if self == .ordinary { return !row.isNFT }
            if gift.operationEventKind == "collectionImport" { return self == .copy }
            switch gift.operationKind {
            case .upgrade: return self == .upgrade
            case .craft: return self == .craft
            case .purchase: return self == .purchase
            case .transfer: return self == .transfer
            default: return gift.direction == .sent ? self == .sent : self == .received
            }
        }
    }

    let tabs = UISegmentedControl()
    private let context: AccountContext
    private let loading = MetaDisposable()
    private let switchVisibility = UIButton(type: .system)
    private(set) var telegram = false
    private var showingHidden = false
    private var originals: [VisualGramCollectionImport.Item] = []
    private var originalsById: [String: VisualGramCollectionImport.Item] = [:]
    private var loadStatus: String?
    private var isLoading = false
    private var loadVersion = 0
    private var hiddenCount = 0
    private var unavailableCount = 0
    private var cachedRows: (hidden: [String: String], showingHidden: Bool, rows: [VisualGramListRow])?
    var originalsNote: String? {
        guard self.telegram && !self.selecting && self.loadStatus == nil else { return nil }
        let info = self.showingHidden ? "Нажми на подарок, чтобы вернуть его в профиль DuckGram." : "Здесь можно скрыть подарок или передать его копию. Оригинал останется у тебя в Telegram."
        guard self.unavailableCount > 0 else { return info }
        return info + " Недоступно без идентификатора или после возврата: \(self.unavailableCount)."
    }
    var topHeight: CGFloat { self.telegram && !self.selecting ? 84 : 46 }
    var emptyMessage: String? {
        guard self.telegram else { return nil }
        if let loadStatus { return loadStatus }
        if self.showingHidden { return "Нет скрытых подарков" }
        if self.unavailableCount > 0 { return "Нет подарков с доступным идентификатором" }
        return self.hiddenCount > 0 ? "Все подарки скрыты" : "В профиле Telegram нет подарков"
    }
    let filterButton = UIButton(type: .system)
    let footer = UIStackView()
    private let send = UIButton(type: .system)
    private let move = UIButton(type: .system)
    private let trash = UIButton(type: .system)
    private let all = UIButton(type: .system)
    private let count = UILabel()
    private var mineFilter: Filter = .all
    private var historyFilter: Filter = .all
    private var selected = Set<String>()
    private var bulkActionIDs = Set<String>()
    private var allRows: [VisualGramListRow] = []
    private var choosingPosition = false
    private(set) var selecting = false
    private(set) var history: Bool
    private(set) var sections: [(String, Range<Int>)] = []
    private weak var host: VisualGramListController?
    private weak var presentedAlert: UIAlertController?
    private var alertGeneration = 0
    private var busy = false
    let target: EnginePeer.Id
    let account: EnginePeer.Id
    var resolve: ((String, @escaping (EnginePeer?) -> Void) -> Void)?
    var names: [Int64: String] = [:]
    var resolving = Set<Int64>()
    var filter: Filter { self.telegram ? .all : (self.history ? self.historyFilter : self.mineFilter) }
    var canReorder: Bool { !self.telegram && !self.history && !self.selecting && self.filter == .all && !self.busy }
    var canSwipe: Bool { !self.telegram && !self.selecting && !self.busy }

    init(context: AccountContext, target: EnginePeer.Id, history: Bool) {
        self.context = context
        self.account = context.account.peerId
        self.target = target
        self.history = history
        super.init()
        let labels = self.account == target ? ["Подарки", "Telegram", "История"] : ["Мои подарки", "История операций"]
        for (index, label) in labels.enumerated() { self.tabs.insertSegment(withTitle: label, at: index, animated: false) }
    }

    deinit { self.loading.dispose() }

    func mount(_ host: VisualGramListController, theme: PresentationTheme) {
        self.host = host
        host.view.overrideUserInterfaceStyle = theme.overallDarkAppearance ? .dark : .light
        host.view.tintColor = theme.list.itemAccentColor
        self.tabs.selectedSegmentIndex = self.history ? self.tabs.numberOfSegments - 1 : 0
        self.switchVisibility.titleLabel?.font = .systemFont(ofSize: 14, weight: .medium)
        self.switchVisibility.titleLabel?.adjustsFontSizeToFitWidth = true
        self.switchVisibility.addTarget(self, action: #selector(self.toggleVisibility), for: .touchUpInside)
        self.tabs.selectedSegmentTintColor = theme.list.itemBlocksBackgroundColor
        self.tabs.setTitleTextAttributes([.foregroundColor: theme.list.itemPrimaryTextColor], for: .normal)
        self.tabs.addTarget(self, action: #selector(self.changeTab), for: .valueChanged)
        self.filterButton.setImage(UIImage(systemName: "slider.horizontal.3"), for: .normal)
        self.filterButton.addTarget(self, action: #selector(self.pickFilter), for: .touchUpInside)
        self.footer.distribution = .fillEqually
        self.footer.backgroundColor = theme.list.itemBlocksBackgroundColor
        self.footer.layer.cornerRadius = 19
        self.footer.layer.cornerCurve = .continuous
        let actions: [(UIButton, String, Selector)] = [
            (self.send, "Передать", #selector(self.startTransfer)),
            (self.move, "Переместить", #selector(self.startMove)),
            (self.trash, "Удалить", #selector(self.startDelete))
        ]
        for (button, title, selector) in actions {
            button.setTitle(title, for: .normal)
            button.titleLabel?.font = .systemFont(ofSize: 15, weight: .medium)
            button.titleLabel?.adjustsFontSizeToFitWidth = true
            button.titleLabel?.minimumScaleFactor = 0.75
            button.addTarget(self, action: selector, for: .touchUpInside)
            self.footer.addArrangedSubview(button)
        }
        self.send.isHidden = self.target != self.account
        self.trash.tintColor = .systemRed
        self.all.addTarget(self, action: #selector(self.toggleAll), for: .touchUpInside)
        self.count.font = .systemFont(ofSize: 14, weight: .medium)
        self.count.textColor = theme.list.itemSecondaryTextColor
        self.count.textAlignment = .right
        self.count.adjustsFontSizeToFitWidth = true
        for view in [self.tabs, self.filterButton, self.footer, self.all, self.count, self.switchVisibility] as [UIView] {
            host.view.addSubview(view)
        }
        self.updateControls()
    }

    func layout(left: CGFloat, top: CGFloat, width: CGFloat, bottom: CGFloat) -> CGFloat {
        self.tabs.frame = CGRect(x: left + 16, y: top + 6, width: max(0, width - 72), height: 34)
        self.filterButton.frame = CGRect(x: left + width - 54, y: top, width: 44, height: 46)
        self.switchVisibility.frame = CGRect(x: left + 16, y: top + 46, width: max(0, width - 32), height: 38)
        self.all.frame = CGRect(x: left + 8, y: top, width: 110, height: 46)
        let inset: CGFloat = self.choosingPosition ? 16 : 120
        self.count.frame = CGRect(x: left + inset, y: top, width: max(0, width - inset - 18), height: 46)
        self.footer.frame = CGRect(x: left + 12, y: bottom - 58, width: max(0, width - 24), height: 50)
        return self.selecting && !self.choosingPosition ? 64 : 0
    }

    func apply(_ rows: [VisualGramListRow]) -> [VisualGramListRow] {
        self.allRows = rows
        let filter = self.filter
        var visible = rows.filter(filter.includes)
        self.bulkActionIDs = Set(visible.filter { self.telegram || $0.isNFT }.map { $0.id })
        if self.selecting {
            self.selected.formIntersection(visible.map { $0.id })
            if self.selected.isEmpty { self.choosingPosition = false }
            if self.choosingPosition { visible.removeAll { self.selected.contains($0.id) } }
        }
        self.sections = []
        if self.history {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "ru_RU")
            formatter.dateStyle = .long
            formatter.doesRelativeDateFormatting = true
            let calendar = Calendar.current
            var start = 0
            var previous: Date?
            var heading = ""
            for (i, row) in visible.enumerated() {
                let day = row.isPending ? nil : calendar.startOfDay(for: Date(timeIntervalSince1970: TimeInterval(row.gift?.date ?? 0)))
                if i == 0 || day != previous {
                    if i > 0 { self.sections.append((heading, start ..< i)) }
                    heading = day.map { formatter.string(from: $0) } ?? "Отложено"
                    previous = day
                    start = i
                }
            }
            if start < visible.count { self.sections.append((heading, start ..< visible.count)) }
        }
        self.updateControls()
        return visible
    }

    func reload(reset: Bool = false) {
        self.host?.refresh(reset: reset)
    }

    private func updateControls() {
        guard let host = self.host else { return }
        self.tabs.isHidden = self.selecting
        self.filterButton.isHidden = self.selecting
        self.filterButton.accessibilityLabel = self.telegram ? "Обновить подарки Telegram" : "Фильтр"
        self.filterButton.accessibilityValue = self.telegram ? nil : self.filter.rawValue
        let filterIcon = self.filter == .all ? "slider.horizontal.3" : "line.3.horizontal.decrease.circle.fill"
        self.filterButton.setImage(UIImage(systemName: self.telegram ? "arrow.clockwise" : filterIcon), for: .normal)
        self.switchVisibility.isHidden = !self.telegram || self.selecting
        self.switchVisibility.isEnabled = self.loadStatus == nil && !self.busy
        let alternate = self.showingHidden ? "В профиле (\(self.originals.count - self.hiddenCount))" : "Скрытые (\(self.hiddenCount))"
        self.switchVisibility.setTitle(alternate + " ›", for: .normal)
        self.send.isHidden = self.account != self.target || (self.telegram && self.showingHidden)
        self.move.isHidden = self.telegram
        self.send.setTitle(self.telegram ? "Передать копию" : "Передать", for: .normal)
        self.trash.setTitle(self.telegram ? (self.showingHidden ? "Вернуть" : "Скрыть") : "Удалить", for: .normal)
        self.trash.tintColor = self.telegram ? host.view.tintColor : .systemRed
        self.all.isHidden = !self.selecting || self.choosingPosition
        self.count.isHidden = !self.selecting
        self.footer.isHidden = !self.selecting || self.choosingPosition
        self.all.setTitle(!self.selected.isEmpty && self.selected == self.bulkActionIDs ? "Снять выбор" : (self.telegram ? "Все" : "Все NFT"), for: .normal)
        self.all.isEnabled = !self.bulkActionIDs.isEmpty && !self.busy
        self.count.text = self.choosingPosition ? "Перед каким подарком?" : "Выбрано " + String(self.selected.count)
        let enabled = !self.selected.isEmpty && !self.busy
        self.send.isEnabled = enabled && self.selected.isSubset(of: self.bulkActionIDs)
        if self.selecting && enabled && !self.choosingPosition && !self.send.isHidden && !self.send.isEnabled {
            self.count.text = "Передать можно только NFT"
        }
        self.move.isEnabled = enabled
        self.trash.isEnabled = enabled
        self.tabs.isEnabled = !self.busy
        self.filterButton.isEnabled = !self.busy && !(self.telegram && self.isLoading)
        host.title = self.choosingPosition ? "Переместить" : "Подарки"
        if !self.history {
            let item = UIBarButtonItem(title: self.selecting ? "Отмена" : "Выбрать", style: .plain, target: self, action: #selector(self.toggleSelection))
            item.isEnabled = !self.busy && (self.selecting || !self.allRows.isEmpty)
            host.navigationItem.rightBarButtonItem = item
        } else { host.navigationItem.rightBarButtonItem = nil }
    }

    @objc private func changeTab() {
        self.alertGeneration &+= 1
        self.history = self.tabs.selectedSegmentIndex == self.tabs.numberOfSegments - 1
        self.telegram = self.account == self.target && self.tabs.selectedSegmentIndex == 1
        if self.telegram {
            self.showingHidden = false
            self.loadTelegramGifts()
        } else {
            self.loadVersion += 1
            self.loading.set(nil)
            self.isLoading = false
            self.cachedRows = nil
            self.originals.removeAll()
            self.originalsById.removeAll()
            self.reload(reset: true)
        }
    }

    @objc private func toggleVisibility() {
        guard self.telegram, !self.busy, !self.selecting else { return }
        self.showingHidden.toggle()
        self.reload(reset: true)
    }

    private func loadTelegramGifts() {
        guard self.telegram, self.target == self.account, !self.busy, !self.selecting else { return }
        self.loadVersion += 1
        let version = self.loadVersion
        self.cachedRows = nil
        self.unavailableCount = 0
        self.originals = []
        self.originalsById = [:]
        self.isLoading = true
        self.loadStatus = "Загружаем подарки…"
        self.reload(reset: true)
        let request = VisualGramCollectionImport.load(account: self.context.account, peerId: self.account, progress: { [weak self] count in
            DispatchQueue.main.async {
                guard let self, self.loadVersion == version, self.isLoading else { return }
                self.loadStatus = "Загружено · \(count)"
                self.reload()
            }
        })
        self.loading.set((request |> deliverOnMainQueue).start(next: { [weak self] items in
            guard let self, self.loadVersion == version, self.telegram else { return }
            self.isLoading = false
            self.loadStatus = nil
            for item in items {
                guard let key = item.ownedKey, self.originalsById[key] == nil else { continue }
                self.originalsById[key] = item
                self.originals.append(item)
            }
            self.unavailableCount = items.count - self.originals.count
            self.reload(reset: true)
        }, error: { [weak self] error in
            guard let self, self.loadVersion == version, self.telegram else { return }
            self.isLoading = false
            if case .tooLarge = error { self.loadStatus = "В коллекции больше 5000 подарков" }
            else { self.loadStatus = "Ошибка загрузки. Нажми ↻, чтобы повторить." }
            self.reload()
        }))
    }

    // A preview is a fresh local display model, never a live Telegram gift subject.
    func telegramRows() -> [VisualGramListRow] {
        guard self.telegram, self.target == self.account, self.loadStatus == nil else { self.hiddenCount = 0; return [] }
        let hidden = VisualGramLocalAppearance.shared.appearance(accountId: self.account).hiddenTelegramGifts ?? [:]
        if let cached = self.cachedRows, cached.showingHidden == self.showingHidden, cached.hidden == hidden { return cached.rows }
        self.hiddenCount = 0
        let date = DateFormatter()
        date.dateFormat = "dd.MM.yyyy"
        var rows: [VisualGramListRow] = []
        for item in self.originals {
            guard let key = item.ownedKey else { continue }
            let isHidden = hidden[key] != nil
            if isHidden { self.hiddenCount += 1 }
            guard isHidden == self.showingHidden else { continue }
            var copy = VisualGramGift(gift: item.gift, counterpartyId: nil, date: item.date, text: "")
            copy.localIdentifier = key
            let title: String
            switch item.gift {
            case let .unique(gift): title = "\(gift.title) #\(gift.number)"
            case let .generic(gift): title = gift.title ?? "Подарок"
            }
            let detail = (isHidden ? "Скрыт в DuckGram" : "В профиле") + " · " + date.string(from: Date(timeIntervalSince1970: TimeInterval(item.date)))
            rows.append(.init(id: key, title: title, subtitle: detail, gift: copy))
        }
        self.cachedRows = (hidden, self.showingHidden, rows)
        return rows
    }

    private func openOriginal(_ id: String) {
        guard self.originalsById[id] != nil, let row = self.allRows.first(where: { $0.id == id }) else { return }
        let hidden = self.showingHidden
        let alert = UIAlertController(title: row.title, message: "Изменения видны только в DuckGram. Оригинал останется у тебя в Telegram.", preferredStyle: .alert)
        if !hidden {
            alert.addAction(UIAlertAction(title: "Передать копию", style: .default, handler: { [weak self] _ in
                guard let self, self.telegram, !self.showingHidden, !self.busy else { return }
                self.selecting = true
                self.selected = [id]
                self.reload()
                self.startTransfer()
            }))
        }
        alert.addAction(UIAlertAction(title: hidden ? "Вернуть в профиль" : "Скрыть в DuckGram", style: .default, handler: { [weak self] _ in
            guard let self, self.telegram, self.showingHidden == hidden, !self.busy else { return }
            self.selected = [id]
            self.applyOriginals([id], action: hidden ? .restore : .hide)
        }))
        alert.addAction(UIAlertAction(title: "Отмена", style: .cancel))
        self.show(alert)
    }

    private func confirmVisibility() {
        let ids = self.selected, hidden = self.showingHidden
        let title = hidden ? "Вернуть в профиль" : "Скрыть в DuckGram"
        let alert = UIAlertController(title: "\(title) (\(ids.count))?", message: "Профиль в Telegram не изменится.", preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Отмена", style: .cancel))
        alert.addAction(UIAlertAction(title: title, style: .default, handler: { [weak self] _ in
            guard self?.showingHidden == hidden else { return }
            self?.applyOriginals(ids, action: hidden ? .restore : .hide)
        }))
        self.show(alert)
    }

    private func confirmCopy(_ ids: Set<String>, peer: EnginePeer) {
        guard !self.showingHidden else { return }
        let alert = UIAlertController(title: "Передать копии (\(ids.count))?", message: "Получатель · \(peer.compactDisplayTitle)\nОригиналы скроются у тебя в DuckGram. В Telegram подарки останутся на месте. Списаний нет.", preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Отмена", style: .cancel))
        alert.addAction(UIAlertAction(title: "Передать", style: .default, handler: { [weak self] _ in
            self?.applyOriginals(ids, action: .transferCopy(peer.id))
        }))
        self.show(alert)
    }

    private func applyOriginals(_ ids: Set<String>, action: VisualGramLocalAppearance.TelegramGiftAction) {
        guard self.telegram, self.account == self.target, !ids.isEmpty, self.selected == ids else { return }
        let items = self.originals.filter { item in item.ownedKey.map { ids.contains($0) } ?? false }
        guard items.count == ids.count else { self.message("Обнови список и повтори выбор."); return }
        let account = self.account
        self.commit {
            VisualGramLocalAppearance.shared.applyTelegramGifts(accountId: account, items: items, action: action, now: Int32(clamping: Int64(Date().timeIntervalSince1970)))
        }
    }

    private func show(_ alert: UIAlertController, anchor: UIView? = nil) {
        self.alertGeneration &+= 1
        self.presentWhenReady(alert, anchor: anchor, generation: self.alertGeneration, retries: 20)
    }

    private func presentWhenReady(_ alert: UIAlertController, anchor: UIView?, generation: Int, retries: Int) {
        // Display.ViewController forwards UIKit presentations to the window root.
        // Its own presentedViewController stays nil throughout a transfer flow.
        guard generation == self.alertGeneration, let host = self.host, host.isViewLoaded,
              !host.isBeingDismissed, !host.isMovingFromParent, let window = host.view.window,
              let presenter = window.rootViewController, presenter.viewIfLoaded?.window === window else { return }
        if let current = presenter.presentedViewController ?? (self.presentedAlert?.isBeingDismissed == true ? self.presentedAlert : nil) {
            guard current === self.presentedAlert, retries > 0 else { return }
            let retry = { [weak self, weak anchor] in
                guard let self else { return }
                self.presentWhenReady(alert, anchor: anchor, generation: generation, retries: retries - 1)
            }
            if current.isBeingDismissed, let coordinator = current.transitionCoordinator,
               coordinator.animate(alongsideTransition: nil, completion: { _ in DispatchQueue.main.async(execute: retry) }) {
                return
            }
            // The handler can run one turn before UIKit starts the dismissal.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05, execute: retry)
            return
        }
        if let popover = alert.popoverPresentationController {
            if let anchor, anchor.window === window, !anchor.isHidden, !anchor.bounds.isEmpty {
                popover.sourceView = anchor
                popover.sourceRect = anchor.bounds
            } else {
                popover.sourceView = host.view
                popover.sourceRect = CGRect(x: host.view.bounds.midX, y: host.view.bounds.midY, width: 1, height: 1)
                popover.permittedArrowDirections = []
            }
        }
        self.presentedAlert = alert
        presenter.present(alert, animated: true)
    }

    @objc private func pickFilter() {
        if self.telegram { self.loadTelegramGifts(); return }
        let sheet = UIAlertController(title: "Показывать", message: nil, preferredStyle: .actionSheet)
        let options: [Filter] = self.history ? [.all, .pending, .received, .sent, .transfer, .copy, .purchase, .upgrade, .craft] : [.all, .nft, .ordinary]
        for filter in options {
            let label = self.history && filter == .all ? "Все операции" : filter.rawValue
            sheet.addAction(UIAlertAction(title: (filter == self.filter ? "✓  " : "") + label, style: .default, handler: { [weak self] _ in
                guard let self else { return }
                if self.history { self.historyFilter = filter } else { self.mineFilter = filter }
                self.reload(reset: true)
            }))
        }
        sheet.addAction(UIAlertAction(title: "Отмена", style: .cancel))
        self.show(sheet, anchor: self.filterButton)
    }

    @objc private func toggleSelection() {
        self.alertGeneration &+= 1
        if self.choosingPosition { self.choosingPosition = false }
        else { self.selecting.toggle(); self.selected.removeAll() }
        self.reload()
    }

    @objc private func toggleAll() {
        self.selected = self.selected == self.bulkActionIDs ? [] : self.bulkActionIDs
        self.reload()
    }

    func isSelected(_ id: String) -> Bool { self.selected.contains(id) }

    func handle(_ id: String) -> Bool {
        if self.busy { return true }
        if self.telegram && !self.selecting {
            self.openOriginal(id)
            return true
        }
        guard self.selecting else { return false }
        if self.choosingPosition { self.place(before: id) }
        else {
            if !self.selected.insert(id).inserted { self.selected.remove(id) }
            self.updateControls()
        }
        return true
    }

    private func message(_ text: String) {
        let alert = UIAlertController(title: "Подарки", message: text, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK", style: .default))
        self.show(alert)
    }

    private func commit(_ action: @escaping () -> Bool) {
        guard !self.busy, !self.selected.isEmpty, self.host?.view.window != nil else { return }
        self.busy = true
        self.updateControls()
        let account = self.account, target = self.target
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let ok = VisualGramLocalAppearance.shared.canEditProfile(accountId: account, targetPeerId: target) && action()
            DispatchQueue.main.async {
                guard let self else { return }
                self.busy = false
                self.choosingPosition = false
                if ok { self.selecting = false; self.selected.removeAll() }
                self.reload()
                if !ok { self.message(self.telegram ? "Обнови список и проверь получателя. Возможно, такой NFT у него уже есть. Изменения не сохранены." : "Проверь доступ, подарки и баланс. Возможно, у получателя уже есть такой NFT. Изменения не сохранены.") }
            }
        }
    }

    @objc private func startDelete() {
        if self.telegram { self.confirmVisibility(); return }
        let ids = self.selected, target = self.target
        let alert = UIAlertController(title: "Удалить подарки (\(ids.count))?", message: "Выбранные подарки исчезнут из профиля.", preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Отмена", style: .cancel))
        alert.addAction(UIAlertAction(title: "Удалить", style: .destructive, handler: { [weak self] _ in
            guard self?.selected == ids else { return }
            self?.commit { VisualGramLocalAppearance.shared.deleteSelectedGifts(targetPeerId: target, identifiers: ids) }
        }))
        self.show(alert)
    }

    @objc private func startMove() {
        let sheet = UIAlertController(title: "Переместить подарки", message: "Закреплённые останутся в начале.", preferredStyle: .actionSheet)
        sheet.addAction(UIAlertAction(title: "В начало списка", style: .default, handler: { [weak self] _ in self?.place(before: nil, first: true) }))
        sheet.addAction(UIAlertAction(title: "В конец списка", style: .default, handler: { [weak self] _ in self?.place(before: nil) }))
        if self.allRows.contains(where: { !self.selected.contains($0.id) && self.filter.includes($0) }) {
            sheet.addAction(UIAlertAction(title: "Перед подарком…", style: .default, handler: { [weak self] _ in
                self?.choosingPosition = true; self?.reload(reset: true)
            }))
        }
        sheet.addAction(UIAlertAction(title: "Отмена", style: .cancel))
        self.show(sheet, anchor: self.move)
    }

    private func place(before id: String?, first: Bool = false) {
        let account = self.account, target = self.target
        guard let order = Self.reordered(self.allRows.map { $0.id }, selected: self.selected, before: id, first: first) else {
            self.message("Список изменился. Повтори выбор."); return
        }
        self.commit { VisualGramLocalAppearance.shared.saveGiftOrder(accountId: account, targetPeerId: target, identifiers: order) }
    }

    static func reordered(_ ordered: [String], selected: Set<String>, before anchor: String?, first: Bool) -> [String]? {
        let picked = ordered.filter { selected.contains($0) }
        guard !picked.isEmpty, picked.count == selected.count else { return nil }
        var rest = ordered.filter { !selected.contains($0) }
        if let anchor {
            guard let index = rest.firstIndex(of: anchor) else { return nil }
            rest.insert(contentsOf: picked, at: index)
        } else {
            rest.insert(contentsOf: picked, at: first ? 0 : rest.count)
        }
        return rest
    }

    @objc private func startTransfer() {
        let ids = self.selected
        guard self.target == self.account, !ids.isEmpty, ids.isSubset(of: self.bulkActionIDs) else { return }
        let fromTelegram = self.telegram
        let alert = UIAlertController(title: fromTelegram ? "Кому передать копию?" : "Кому передать NFT?", message: fromTelegram ? "Получатель увидит подарок только в DuckGram." : nil, preferredStyle: .alert)
        alert.addTextField { field in
            field.placeholder = "@имя или ID"
            field.autocapitalizationType = .none
            field.autocorrectionType = .no
        }
        alert.addAction(UIAlertAction(title: "Отмена", style: .cancel))
        alert.addAction(UIAlertAction(title: "Далее", style: .default, handler: { [weak self, weak alert] _ in
            guard let self, let input = alert?.textFields?.first?.text?.trimmingCharacters(in: .whitespacesAndNewlines), !input.isEmpty else { return }
            let generation = self.alertGeneration
            self.resolve?(input) { [weak self] peer in
                guard let self, self.alertGeneration == generation, self.telegram == fromTelegram, self.selected == ids, self.selecting, !self.busy else { return }
                guard let peer, peer.id != self.account else { self.message("Укажи другого получателя."); return }
                if fromTelegram { self.confirmCopy(ids, peer: peer) }
                else { self.confirmTransfer(ids, peer: peer) }
            }
        }))
        self.show(alert)
    }

    private func confirmTransfer(_ ids: Set<String>, peer: EnginePeer) {
        let fee = Int64(ids.count) * VisualGramLocalAppearance.localGiftTransferStars
        let account = self.account
        guard (VisualGramLocalAppearance.shared.appearance(accountId: account).stars ?? 0) >= fee else {
            self.message("На демобалансе недостаточно звёзд. Нужно \(fee) ★."); return
        }
        let alert = UIAlertController(title: "Передать NFT (\(ids.count))?", message: "Получатель · \(peer.compactDisplayTitle)\nС демобаланса спишется \(fee) ★.", preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Отмена", style: .cancel))
        alert.addAction(UIAlertAction(title: "Передать", style: .default, handler: { [weak self] _ in
            guard self?.selected == ids else { return }
            self?.commit {
                VisualGramLocalAppearance.shared.transferSelectedNFTs(accountId: account, identifiers: ids, recipient: peer.id, now: Int32(clamping: Int64(Date().timeIntervalSince1970)))
            }
        }))
        self.show(alert)
    }
}

extension VisualGramListRow {
    var isPending: Bool { self.id.hasPrefix("pending:") || self.id.hasPrefix("series:") }
    var isNFT: Bool {
        guard let gift = self.gift, case .unique = gift.gift else { return false }
        return true
    }
}
