import UIKit
import AsyncDisplayKit
import Display
import AccountContext
import TelegramCore
import TelegramPresentationData
import SwiftSignalKit
import ComponentFlow
import GiftItemComponent

final class VisualGramGiftCell: UICollectionViewCell {
    private let component = ComponentView<Empty>()
    private var parameters: (AccountContext, VisualGramGift, EnginePeer.Id, Bool, Bool)?
    private var renderedSize = CGSize.zero
    private var needsComponentUpdate = false
    func update(context: AccountContext, gift: VisualGramGift, target: EnginePeer.Id, selected: Bool, editing: Bool = false) {
        self.parameters = (context, gift, target, selected, editing)
        self.needsComponentUpdate = true
        self.updateComponent()
        self.setNeedsLayout()
    }
    override func layoutSubviews() {
        super.layoutSubviews()
        self.updateComponent()
    }
    private func updateComponent() {
        guard let (context, gift, target, selected, editing) = self.parameters,
              self.contentView.bounds.width > 0, self.contentView.bounds.height > 0,
              self.needsComponentUpdate || self.renderedSize != self.contentView.bounds.size else { return }
        self.needsComponentUpdate = false
        self.renderedSize = self.contentView.bounds.size
        let data = context.sharedContext.currentPresentationData.with { $0 }
        let subject: GiftItemComponent.Subject
        switch gift.displayGift(accountId: target) {
        case let .unique(value): subject = .uniqueGift(gift: value, price: nil)
        case let .generic(value): subject = .starGift(gift: value, price: "")
        }
        let size = self.component.update(transition: .immediate, component: AnyComponent(GiftItemComponent(context: context, theme: data.theme, strings: data.strings, peer: nil, subject: subject, isHidden: gift.savedToProfile == false, isSelected: selected, isPinned: gift.pinnedToTop ?? false, isEditing: editing, mode: .grid)), environment: {}, containerSize: self.contentView.bounds.size)
        if let view = self.component.view {
            if view.superview == nil { self.contentView.addSubview(view) }
            view.frame = CGRect(origin: .zero, size: size)
            view.isUserInteractionEnabled = false
        }
    }
}

final class VisualGramGiftGridController: ViewController, UICollectionViewDataSource, UICollectionViewDelegateFlowLayout {
    private let context: AccountContext
    private let target: EnginePeer.Id
    private let addGift: (() -> Void)?
    private var selecting = false
    private var refreshVersion = 0
    private let openGift: (String) -> Void
    private var items: [VisualGramGift] = []
    private var selected = Set<String>()
    private let grid: UICollectionView
    private let giftActionsBar = UIStackView()
    private var profileGifts: ProfileGiftsContext?
    private let help = UILabel()
    private var disposable: Disposable?

    init(context: AccountContext, target: EnginePeer.Id, addGift: (() -> Void)? = nil, openGift: @escaping (String) -> Void) {
        self.addGift = addGift
        self.context = context; self.target = target; self.openGift = openGift
        let layout = UICollectionViewFlowLayout(); layout.minimumInteritemSpacing = 8; layout.minimumLineSpacing = 8
        self.grid = UICollectionView(frame: .zero, collectionViewLayout: layout)
        super.init(navigationBarPresentationData: NavigationBarPresentationData(presentationData: context.sharedContext.currentPresentationData.with { $0 }))
        self.title = "Подарки"
        self.updateNavigation()
    }
    required init(coder: NSCoder) { preconditionFailure() }
    deinit { self.disposable?.dispose() }

    override func loadDisplayNode() {
        self.displayNode = ASDisplayNode(); self.displayNodeDidLoad()
        let data = self.context.sharedContext.currentPresentationData.with { $0 }
        self.displayNode.backgroundColor = data.theme.list.blocksBackgroundColor
        self.grid.backgroundColor = .clear
        self.grid.register(VisualGramGiftCell.self, forCellWithReuseIdentifier: "gift")
        self.grid.dataSource = self; self.grid.delegate = self
        self.grid.dragInteractionEnabled = false
        self.view.addSubview(self.grid)
        self.help.font = .systemFont(ofSize: 13); self.help.textColor = data.theme.list.itemSecondaryTextColor; self.help.numberOfLines = 2
        self.help.text = "Нажми на подарок, чтобы открыть его. Порядок меняется отдельным списком."
        self.view.addSubview(self.help)
        self.giftActionsBar.axis = .horizontal; self.giftActionsBar.distribution = .fillEqually; self.giftActionsBar.spacing = 8
        for (index, title) in ["Показать", "Скрыть", "Закрепить", "Удалить"].enumerated() {
            let button = UIButton(type: .system); button.setTitle(title, for: .normal); button.tag = index
            button.addTarget(self, action: #selector(self.performAction(_:)), for: .touchUpInside)
            self.giftActionsBar.addArrangedSubview(button)
        }
        self.view.addSubview(self.giftActionsBar)
        self.giftActionsBar.isHidden = true
        if self.target == self.context.account.peerId {
            self.profileGifts = ProfileGiftsContext(account: self.context.account, peerId: self.target)
        }
        self.disposable = (VisualGramLocalAppearance.shared.changes |> deliverOnMainQueue).start(next: { [weak self] _ in self?.refresh() })
    }

    private func refresh() {
        let value = VisualGramLocalAppearance.shared.appearance(accountId: self.context.account.peerId, targetPeerId: self.target)
        self.refreshVersion &+= 1
        let version = self.refreshVersion
        let previous = self.items
        let prepare = { [weak self] in
            let items = VisualGramLocalAppearance.orderedOwnedGifts(in: value)
            guard items != previous else { return }
            let ids = Set(items.map { $0.identifier })
            Queue.mainQueue().async { [weak self] in
                guard let self, self.refreshVersion == version else { return }
                self.items = items
                self.selected.formIntersection(ids)
                self.grid.reloadData()
                self.updateNavigation()
            }
        }
        if value.gifts.count > 100 { Queue.concurrentDefaultQueue().async(prepare) }
        else { prepare() }
    }

    override func containerLayoutUpdated(_ layout: ContainerViewLayout, transition: ContainedViewLayoutTransition) {
        super.containerLayoutUpdated(layout, transition: transition)
        let top = max(layout.safeInsets.top, self.navigationLayout(layout: layout).navigationFrame.maxY)
        let left = layout.safeInsets.left + 12
        let width = max(0, layout.size.width - left - layout.safeInsets.right - 12)
        let bottom = max(layout.safeInsets.bottom, layout.intrinsicInsets.bottom)
        self.help.frame = CGRect(x: left + 4, y: top, width: max(0, width - 8), height: 44)
        self.giftActionsBar.frame = CGRect(x: left, y: layout.size.height - bottom - 60, width: width, height: 48)
        self.grid.frame = CGRect(x: left, y: top + 52, width: width, height: max(0, (self.giftActionsBar.isHidden ? layout.size.height - bottom : self.giftActionsBar.frame.minY) - top - 60))
        self.grid.collectionViewLayout.invalidateLayout()
    }

    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int { self.items.count }
    func collectionView(_ collectionView: UICollectionView, layout collectionViewLayout: UICollectionViewLayout, sizeForItemAt indexPath: IndexPath) -> CGSize {
        let width = max(1, floor((collectionView.bounds.width - 16) / 3))
        return CGSize(width: width, height: width * 1.32)
    }
    func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        let cell = collectionView.dequeueReusableCell(withReuseIdentifier: "gift", for: indexPath)
        if let cell = cell as? VisualGramGiftCell { cell.update(context: self.context, gift: self.items[indexPath.item], target: self.target, selected: self.selected.contains(self.items[indexPath.item].identifier), editing: self.selecting) }
        return cell
    }
    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        let id = self.items[indexPath.item].identifier
        if !self.selecting { self.openGift(id); return }
        if !self.selected.insert(id).inserted { self.selected.remove(id) }
        self.grid.reloadItems(at: [indexPath]); self.updateNavigation()
    }
    private func updateNavigation() {
        var buttons = [UIBarButtonItem(title: self.selecting ? "Готово" : "Выбрать", style: .plain, target: self, action: #selector(self.toggleSelection)), UIBarButtonItem(title: "Порядок", style: .plain, target: self, action: #selector(self.reorder))]
        if self.addGift != nil { buttons.append(UIBarButtonItem(barButtonSystemItem: .add, target: self, action: #selector(self.add))) }
        self.navigationItem.rightBarButtonItems = buttons
    }
    @objc private func toggleSelection() {
        self.selecting.toggle(); self.selected.removeAll()
        self.giftActionsBar.isHidden = !self.selecting
        self.updateNavigation(); self.grid.reloadData(); self.requestLayout(transition: .immediate)
    }
    @objc private func reorder() { self.push(VisualGramGiftOrderController(context: self.context, target: self.target)) }
    @objc private func add() { self.addGift?() }
    @objc private func openSelected() { if let id = self.selected.first, self.selected.count == 1 { self.openGift(id) } }
    @objc private func performAction(_ button: UIButton) {
        guard !self.selected.isEmpty else { return }
        if button.tag == 3 {
            let alert = UIAlertController(title: "Удалить выбранные подарки?", message: nil, preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "Отмена", style: .cancel))
            alert.addAction(UIAlertAction(title: "Удалить", style: .destructive, handler: { [weak self] _ in self?.saveAction(3) }))
            self.present(alert, animated: true); return
        }
        self.saveAction(button.tag)
    }
    private func saveAction(_ action: Int) {
        if action == 3 {
            VisualGramLocalAppearance.shared.removeLocalGifts(accountId: self.context.account.peerId, targetPeerId: self.target, identifiers: self.selected)
            return
        }
        var error: String?
        if action == 2 {
            if let profile = self.profileGifts, let state = profile.currentState, case .ready = state.dataState {
                var refs = state.gifts.filter { $0.pinnedToTop }.compactMap { $0.reference }
                let selected = self.items.filter { self.selected.contains($0.identifier) }
                for gift in selected {
                    let ref = gift.reference(accountId: self.target)
                    if !refs.contains(ref) { refs.append(ref) }
                }
                if selected.count != self.selected.count || selected.isEmpty || !profile.updatePinnedToTopStarGifts(references: refs) {
                    error = "Не удалось закрепить. В профиле можно выбрать, какой NFT заменить."
                }
            } else {
                error = "Открой подарки в профиле и повтори попытку."
            }
        } else {
            VisualGramLocalAppearance.shared.update(accountId: self.context.account.peerId, targetPeerId: self.target) { value in
                let owned = value.gifts.filter { $0.direction == .received && $0.isHistoryOnly != true }
                let selectedOwnedIds = Set(owned.filter { self.selected.contains($0.identifier) }.map { $0.identifier })
                guard !selectedOwnedIds.isEmpty else { error = "Список подарков изменился. Выбери подарок ещё раз."; return }
                for index in value.gifts.indices where selectedOwnedIds.contains(value.gifts[index].identifier) {
                    value.gifts[index].savedToProfile = action != 1
                    if action == 1 { value.gifts[index].pinnedToTop = false }
                }
            }
        }
        if let error {
            let alert = UIAlertController(title: nil, message: error, preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "OK", style: .default))
            self.present(alert, animated: true)
        }
    }
}

private final class VisualGramGiftOrderCell: UITableViewCell {
    let preview = VisualGramGiftCell(frame: .zero)
    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: .subtitle, reuseIdentifier: reuseIdentifier)
        self.contentView.addSubview(self.preview)
        self.preview.isUserInteractionEnabled = false
    }
    required init?(coder: NSCoder) { preconditionFailure() }
    override func layoutSubviews() {
        super.layoutSubviews()
        self.preview.frame = CGRect(x: 8, y: 4, width: 56, height: 72)
        self.textLabel?.frame.origin.x = 76
        self.detailTextLabel?.frame.origin.x = 76
        self.textLabel?.frame.size.width = max(0, self.contentView.bounds.width - 84)
        self.detailTextLabel?.frame.size.width = max(0, self.contentView.bounds.width - 84)
    }
}

private final class VisualGramGiftOrderController: ViewController, UITableViewDataSource, UITableViewDelegate {
    private let context: AccountContext
    private let target: EnginePeer.Id
    private var items: [VisualGramGift]
    private let table = UITableView(frame: .zero, style: .insetGrouped)
    init(context: AccountContext, target: EnginePeer.Id) {
        self.context = context; self.target = target
        self.items = VisualGramLocalAppearance.orderedOwnedGifts(in: VisualGramLocalAppearance.shared.appearance(accountId: context.account.peerId, targetPeerId: target))
        super.init(navigationBarPresentationData: NavigationBarPresentationData(presentationData: context.sharedContext.currentPresentationData.with { $0 }))
        self.title = "Порядок подарков"
        self.navigationItem.leftBarButtonItem = UIBarButtonItem(title: "Отмена", style: .plain, target: self, action: #selector(self.cancel))
        self.navigationItem.rightBarButtonItem = UIBarButtonItem(title: "Сохранить", style: .done, target: self, action: #selector(self.save))
    }
    required init(coder: NSCoder) { preconditionFailure() }
    override func loadDisplayNode() {
        self.displayNode = ASDisplayNode(); self.displayNodeDidLoad()
        let theme = self.context.sharedContext.currentPresentationData.with { $0 }.theme
        self.displayNode.backgroundColor = theme.list.blocksBackgroundColor
        self.table.backgroundColor = .clear; self.table.dataSource = self; self.table.delegate = self
        self.table.rowHeight = 80; self.table.allowsSelection = false
        self.table.register(VisualGramGiftOrderCell.self, forCellReuseIdentifier: "order")
        self.view.addSubview(self.table); self.table.setEditing(true, animated: false)
    }
    override func containerLayoutUpdated(_ layout: ContainerViewLayout, transition: ContainedViewLayoutTransition) {
        super.containerLayoutUpdated(layout, transition: transition)
        let top = self.navigationLayout(layout: layout).navigationFrame.maxY
        self.table.frame = CGRect(x: layout.safeInsets.left, y: top, width: max(0, layout.size.width - layout.safeInsets.left - layout.safeInsets.right), height: max(0, layout.size.height - top))
        self.table.contentInset.bottom = max(layout.intrinsicInsets.bottom, layout.safeInsets.bottom)
    }
    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { self.items.count }
    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "order", for: indexPath) as! VisualGramGiftOrderCell
        let gift = self.items[indexPath.row]
        let theme = self.context.sharedContext.currentPresentationData.with { $0 }.theme
        cell.backgroundColor = theme.list.itemBlocksBackgroundColor
        cell.textLabel?.textColor = theme.list.itemPrimaryTextColor
        cell.detailTextLabel?.textColor = theme.list.itemSecondaryTextColor
        switch gift.gift {
        case let .unique(value): cell.textLabel?.text = value.title; cell.detailTextLabel?.text = "#\(value.number)" + (gift.pinnedToTop == true ? " · Закреплён" : "")
        case let .generic(value): cell.textLabel?.text = value.title ?? "Подарок"; cell.detailTextLabel?.text = gift.pinnedToTop == true ? "Закреплён" : nil
        }
        cell.preview.update(context: self.context, gift: gift, target: self.target, selected: false)
        cell.showsReorderControl = true
        return cell
    }
    func tableView(_ tableView: UITableView, canMoveRowAt indexPath: IndexPath) -> Bool { true }
    func tableView(_ tableView: UITableView, editingStyleForRowAt indexPath: IndexPath) -> UITableViewCell.EditingStyle { .none }
    func tableView(_ tableView: UITableView, shouldIndentWhileEditingRowAt indexPath: IndexPath) -> Bool { false }
    func tableView(_ tableView: UITableView, targetIndexPathForMoveFromRowAt source: IndexPath, toProposedIndexPath proposed: IndexPath) -> IndexPath {
        let pinnedCount = self.items.filter { $0.pinnedToTop == true }.count
        let pinned = self.items[source.row].pinnedToTop == true
        return IndexPath(row: pinned ? min(proposed.row, max(0, pinnedCount - 1)) : max(proposed.row, pinnedCount), section: 0)
    }
    func tableView(_ tableView: UITableView, moveRowAt source: IndexPath, to destination: IndexPath) {
        let item = self.items.remove(at: source.row); self.items.insert(item, at: destination.row)
    }
    @objc private func cancel() { self.dismiss() }
    @objc private func save() {
        if VisualGramLocalAppearance.shared.saveGiftOrder(accountId: self.context.account.peerId, targetPeerId: self.target, identifiers: self.items.map { $0.identifier }) { self.dismiss(); return }
        let alert = UIAlertController(title: "Список изменился", message: "Подарок был добавлен или передан. Открой порядок заново, чтобы сохранить актуальный список.", preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK", style: .default))
        self.present(alert, animated: true)
    }
}
