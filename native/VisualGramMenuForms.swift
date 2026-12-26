import UIKit
import AsyncDisplayKit
import Display
import SwiftSignalKit
import AccountContext
import TelegramCore
import TelegramPresentationData

// Numeric keyboards have no return key. Keep dismissal reachable even on a
// compact landscape screen where the submit button would cover the fields.
private func duckGramKeyboardToolbar(for field: UIResponder) -> UIToolbar {
    let toolbar = UIToolbar()
    let hide = UIBarButtonItem(title: "Скрыть", style: .plain, target: field, action: #selector(UIResponder.resignFirstResponder))
    toolbar.items = [UIBarButtonItem(barButtonSystemItem: .flexibleSpace, target: nil, action: nil), hide]
    toolbar.sizeToFit()
    return toolbar
}

final class VisualGramDetailsController: ViewController, UIPickerViewDataSource, UIPickerViewDelegate {
    private let context: AccountContext
    private let fields: [(String, String)]
    private let initialDate: Int32?
    private let showFieldLabels: Bool
    private let seconds: Bool
    private let tonIndex: Int?
    private let phoneMode: Bool
    private let saveValues: ([String], Int32) -> Bool
    private let scroll = UIScrollView()
    private let stack = UIStackView()
    private var inputs: [UITextField] = []
    private let datePicker = UIDatePicker()
    private let secondPicker = UIPickerView()
    private let price = UILabel()

    init(context: AccountContext, title: String, fields: [(String, String)], date: Int32?, seconds: Bool = false, tonIndex: Int? = nil, phoneMode: Bool = false, showFieldLabels: Bool = false, save: @escaping ([String], Int32) -> Bool) {
        self.context = context; self.fields = fields; self.initialDate = date; self.seconds = seconds; self.tonIndex = tonIndex; self.phoneMode = phoneMode; self.saveValues = save
        self.showFieldLabels = showFieldLabels
        super.init(navigationBarPresentationData: NavigationBarPresentationData(presentationData: context.sharedContext.currentPresentationData.with { $0 }))
        self.title = title
        self.navigationItem.rightBarButtonItem = UIBarButtonItem(title: "Сохранить", style: .done, target: self, action: #selector(self.save))
    }
    required init(coder: NSCoder) { preconditionFailure() }
    override func loadDisplayNode() {
        self.displayNode = ASDisplayNode(); self.displayNodeDidLoad()
        let theme = self.context.sharedContext.currentPresentationData.with { $0 }.theme
        let interfaceStyle: UIUserInterfaceStyle = theme.overallDarkAppearance ? .dark : .light
        self.view.overrideUserInterfaceStyle = interfaceStyle
        self.displayNode.backgroundColor = theme.list.blocksBackgroundColor
        self.view.tintColor = theme.list.itemAccentColor
        self.scroll.contentInsetAdjustmentBehavior = .never
        self.scroll.keyboardDismissMode = .interactive; self.view.addSubview(self.scroll)
        self.stack.axis = .vertical; self.stack.spacing = 12; self.scroll.addSubview(self.stack)
        for (index, field) in self.fields.enumerated() {
            let input = UITextField()
            input.text = field.1
            input.keyboardAppearance = theme.overallDarkAppearance ? .dark : .light
            if self.showFieldLabels {
                let label = UILabel()
                label.text = field.0
                label.textColor = theme.list.itemSecondaryTextColor
                label.font = .systemFont(ofSize: 15)
                label.numberOfLines = 0
                self.stack.addArrangedSubview(label)
                self.stack.setCustomSpacing(4, after: label)
                if index == 0 { input.keyboardType = .numbersAndPunctuation }
            } else {
                input.attributedPlaceholder = NSAttributedString(
                    string: field.0,
                    attributes: [.foregroundColor: theme.list.itemPrimaryTextColor.withAlphaComponent(0.62)]
                )
            }
            input.borderStyle = .roundedRect; input.autocorrectionType = .no; input.autocapitalizationType = .none
            input.textColor = theme.list.itemPrimaryTextColor; input.backgroundColor = theme.list.itemBlocksBackgroundColor
            input.font = .systemFont(ofSize: 17); let inputHeight = input.heightAnchor.constraint(equalToConstant: 48); inputHeight.priority = .defaultHigh; inputHeight.isActive = true
            if index == self.tonIndex { input.keyboardType = .decimalPad }
            if input.keyboardType == .decimalPad { input.inputAccessoryView = duckGramKeyboardToolbar(for: input) }
            input.accessibilityLabel = field.0
            input.adjustsFontSizeToFitWidth = true
            input.minimumFontSize = 13
            input.addTarget(self, action: #selector(self.focused), for: .editingDidBegin)
            input.addTarget(input, action: #selector(UIResponder.resignFirstResponder), for: .editingDidEndOnExit)
            input.addTarget(self, action: #selector(self.changed), for: .editingChanged)
            self.inputs.append(input); self.stack.addArrangedSubview(input)
        }
        self.price.font = .systemFont(ofSize: 15); self.price.textColor = theme.list.itemSecondaryTextColor; self.price.numberOfLines = 0
        self.stack.addArrangedSubview(self.price)
        self.datePicker.overrideUserInterfaceStyle = interfaceStyle
        self.datePicker.preferredDatePickerStyle = .wheels
        self.datePicker.minimumDate = Date(timeIntervalSince1970: 0)
        self.datePicker.maximumDate = Date(timeIntervalSince1970: TimeInterval(Int32.max - 60))
        self.datePicker.datePickerMode = self.seconds ? .dateAndTime : .date
        if let initialDate = self.initialDate {
            self.datePicker.date = Date(timeIntervalSince1970: TimeInterval(initialDate))
        }
        let dateHeight = self.datePicker.heightAnchor.constraint(equalToConstant: 216); dateHeight.priority = .defaultHigh; dateHeight.isActive = true
        self.stack.addArrangedSubview(self.datePicker)
        if self.seconds {
            let label = UILabel(); label.text = "Секунды"; label.textColor = theme.list.itemSecondaryTextColor
            self.stack.addArrangedSubview(label)
            self.secondPicker.overrideUserInterfaceStyle = interfaceStyle
            self.secondPicker.dataSource = self; self.secondPicker.delegate = self
            self.secondPicker.heightAnchor.constraint(equalToConstant: 110).isActive = true
            self.stack.addArrangedSubview(self.secondPicker)
            self.secondPicker.selectRow(Calendar.current.component(.second, from: self.datePicker.date), inComponent: 0, animated: false)
        }
        self.changed()
    }
    override func containerLayoutUpdated(_ layout: ContainerViewLayout, transition: ContainedViewLayoutTransition) {
        super.containerLayoutUpdated(layout, transition: transition)
        let top = self.navigationLayout(layout: layout).navigationFrame.maxY
        self.scroll.frame = CGRect(x: 0, y: top, width: layout.size.width, height: max(0, layout.size.height - top))
        self.scroll.contentInset.bottom = max(layout.inputHeight ?? 0, layout.intrinsicInsets.bottom)
        let width = max(0, layout.size.width - layout.safeInsets.left - layout.safeInsets.right - 32)
        let size = self.stack.systemLayoutSizeFitting(CGSize(width: width, height: 0), withHorizontalFittingPriority: .required, verticalFittingPriority: .fittingSizeLevel)
        self.stack.frame = CGRect(x: layout.safeInsets.left + 16, y: 16, width: width, height: size.height)
        self.scroll.contentSize = CGSize(width: layout.size.width, height: size.height + 32)
        if let active = self.inputs.first(where: { $0.isFirstResponder }) {
            self.stack.layoutIfNeeded()
            self.scroll.scrollRectToVisible(active.convert(active.bounds, to: self.scroll).insetBy(dx: 0, dy: -10), animated: false)
        }
    }
    @objc private func focused() { self.requestLayout(transition: .immediate) }
    @objc private func changed() {
        let collectible = !self.phoneMode || (self.inputs.first?.text ?? "").filter { $0.isNumber }.hasPrefix("888")
        self.datePicker.isHidden = self.initialDate == nil || !collectible
        if let index = self.tonIndex, self.inputs.indices.contains(index) {
            self.inputs[index].isHidden = !collectible; self.price.isHidden = !collectible
            let rate = self.context.currentAppConfiguration.with { $0 }.data?["ton_usd_rate"] as? Double
            if let rate, rate.isFinite, rate > 0, let nano = VisualGramLocalAppearance.parseGrams(self.inputs[index].text ?? "") {
                let usd = Double(nano) / 1_000_000_000 * rate
                self.price.text = String(format: "≈ %.2f USDT", usd)
            } else { self.price.text = "Стоимость появится после загрузки курса TON." }
        } else { self.price.isHidden = true }
        self.requestLayout(transition: .immediate)
    }
    func numberOfComponents(in pickerView: UIPickerView) -> Int { 1 }
    func pickerView(_ pickerView: UIPickerView, numberOfRowsInComponent component: Int) -> Int { 60 }
    func pickerView(_ pickerView: UIPickerView, titleForRow row: Int, forComponent component: Int) -> String? { String(format: "%02d", row) }
    @objc private func save() {
        self.view.endEditing(true)
        let values = self.inputs.map { $0.text ?? "" }
        guard self.initialDate != nil else {
            if self.saveValues(values, 0) { self.dismiss() }
            return
        }
        let date: Date
        if self.seconds {
            var components = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: self.datePicker.date)
            components.second = self.secondPicker.selectedRow(inComponent: 0)
            guard let value = Calendar.current.date(from: components) else { return }; date = value
        } else { date = self.datePicker.date }
        guard date.timeIntervalSince1970 >= 0, date.timeIntervalSince1970 <= Double(Int32.max) else {
            self.price.text = "Выбери дату между 1970 и 2038 годом."
            self.price.isHidden = false
            self.requestLayout(transition: .immediate)
            return
        }
        if self.saveValues(values, Int32(date.timeIntervalSince1970)) { self.dismiss() }
    }
}

struct VisualGramListRow {
    let id: String
    let title: String
    let subtitle: String
    let gift: VisualGramGift?
}

private final class VisualGramListCell: UITableViewCell {
    let giftPreview = VisualGramGiftCell(frame: .zero)
    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: .subtitle, reuseIdentifier: reuseIdentifier)
        self.contentView.addSubview(self.giftPreview); self.giftPreview.isUserInteractionEnabled = false
        self.giftPreview.clipsToBounds = true; self.giftPreview.contentView.clipsToBounds = true
    }
    required init?(coder: NSCoder) { preconditionFailure() }
    override func layoutSubviews() {
        super.layoutSubviews()
        self.giftPreview.frame = CGRect(x: 12, y: 5, width: 48, height: 64)
        let x: CGFloat = self.giftPreview.isHidden ? 16 : 72
        let width = max(0, self.contentView.bounds.width - x - 12)
        guard let title = self.textLabel, let subtitle = self.detailTextLabel, width > 0 else { return }
        title.adjustsFontSizeToFitWidth = true
        title.minimumScaleFactor = 0.81
        let titleHeight = ceil(title.font.lineHeight)
        let available = max(0, self.contentView.bounds.height - titleHeight - 8)
        let detailHeight = min(available, ceil(subtitle.sizeThatFits(CGSize(width: width, height: available)).height))
        let y = floor((self.contentView.bounds.height - titleHeight - detailHeight - 2) / 2)
        title.frame = CGRect(x: x, y: y, width: width, height: titleHeight)
        subtitle.frame = CGRect(x: x, y: y + titleHeight + 2, width: width, height: detailHeight)
    }
}

final class VisualGramListController: ViewController, UITableViewDataSource, UITableViewDelegate, UITableViewDragDelegate, UITableViewDropDelegate {
    private let context: AccountContext
    private let target: EnginePeer.Id
    private let browser: DuckGramGiftBrowser?
    private let rows: () -> [VisualGramListRow]
    private var canDrag: Bool { self.reorder != nil && (self.browser?.canReorder ?? true) }
    private var showingHistory: Bool { self.browser?.history == true }
    private func item(at path: IndexPath) -> VisualGramListRow {
        if let browser = self.browser, browser.history {
            return self.items[browser.sections[path.section].1.lowerBound + path.row]
        }
        return self.items[path.row]
    }
    private let reorder: (([String]) -> Bool)?
    private let openRow: (String) -> Void
    private let editRow: (String) -> Void
    private let deleteRow: (String) -> Void
    private let allowsEditing: Bool
    private let deleteTitle: String
    private let deleteConfirmation: String?
    private let table = UITableView(frame: .zero, style: .insetGrouped)
    private var items: [VisualGramListRow] = []
    private var moving = false
    private var disposable: Disposable?
    init(context: AccountContext, target: EnginePeer.Id, title: String, browser: DuckGramGiftBrowser? = nil, rows: @escaping () -> [VisualGramListRow], reorder: (([String]) -> Bool)?, open: @escaping (String) -> Void, edit: @escaping (String) -> Void, delete: @escaping (String) -> Void, allowsEditing: Bool = true, deleteTitle: String = "Удалить", deleteConfirmation: String? = nil) {
        self.browser = browser
        self.context = context; self.target = target; self.rows = rows; self.reorder = reorder; self.openRow = open; self.editRow = edit; self.deleteRow = delete
        self.allowsEditing = allowsEditing; self.deleteTitle = deleteTitle; self.deleteConfirmation = deleteConfirmation
        super.init(navigationBarPresentationData: NavigationBarPresentationData(presentationData: context.sharedContext.currentPresentationData.with { $0 }))
        self.title = title
    }
    required init(coder: NSCoder) { preconditionFailure() }
    deinit { self.disposable?.dispose() }
    override func loadDisplayNode() {
        self.displayNode = ASDisplayNode(); self.displayNodeDidLoad()
        self.displayNode.backgroundColor = self.context.sharedContext.currentPresentationData.with { $0 }.theme.list.blocksBackgroundColor
        self.view.disablesInteractiveTransitionGestureRecognizerNow = { true }
        self.table.disablesInteractiveTransitionGestureRecognizerNow = { true }
        self.table.backgroundColor = .clear; self.table.dataSource = self; self.table.delegate = self
        self.table.dragDelegate = self; self.table.dropDelegate = self; self.table.dragInteractionEnabled = self.reorder != nil
        self.table.rowHeight = 74; self.table.register(VisualGramListCell.self, forCellReuseIdentifier: "item")
        self.view.addSubview(self.table)
        if let browser = self.browser {
            browser.mount(self, theme: self.context.sharedContext.currentPresentationData.with { $0 }.theme)
            self.table.contentInsetAdjustmentBehavior = .never
            self.table.rowHeight = 86
            self.table.separatorInset = UIEdgeInsets(top: 0, left: 76, bottom: 0, right: 0)
        }
        self.disposable = (VisualGramLocalAppearance.shared.changes |> deliverOnMainQueue).start(next: { [weak self] _ in self?.refresh() })
        self.refresh()
    }
    func refresh(reset: Bool = false) {
        guard !self.moving else { return }
        let rows = self.rows()
        self.items = self.browser?.apply(rows) ?? rows
        self.table.dragInteractionEnabled = self.canDrag
        if let browser = self.browser, self.items.isEmpty {
            let empty = UILabel()
            empty.numberOfLines = 0
            empty.text = browser.emptyMessage ?? (browser.filter != .all ? "По этому фильтру ничего нет" : (browser.history ? "Нет операций" : "Нет подарков"))
            empty.textAlignment = .center
            empty.textColor = self.context.sharedContext.currentPresentationData.with { $0 }.theme.list.itemSecondaryTextColor
            self.table.backgroundView = empty
        } else { self.table.backgroundView = nil }
        self.table.reloadData()
        if reset { self.table.setContentOffset(.zero, animated: false) }
        self.requestLayout(transition: .immediate)
    }
    override func containerLayoutUpdated(_ layout: ContainerViewLayout, transition: ContainedViewLayoutTransition) {
        super.containerLayoutUpdated(layout, transition: transition)
        var top = self.navigationLayout(layout: layout).navigationFrame.maxY
        let width = max(0, layout.size.width - layout.safeInsets.left - layout.safeInsets.right)
        let bottom = max(layout.intrinsicInsets.bottom, layout.safeInsets.bottom)
        var footer: CGFloat = 0
        if let browser = self.browser {
            footer = browser.layout(left: layout.safeInsets.left, top: top, width: width, bottom: layout.size.height - bottom)
            top += browser.topHeight
        }
        self.table.frame = CGRect(x: layout.safeInsets.left, y: top, width: width, height: max(0, layout.size.height - top - footer))
        self.table.contentInset.bottom = bottom
    }
    func numberOfSections(in tableView: UITableView) -> Int {
        if let browser = self.browser, browser.history { return browser.sections.count }
        return 1
    }
    func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        self.browser?.originalsNote
    }
    func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        guard let browser = self.browser, browser.history else { return nil }
        return browser.sections[section].0
    }
    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        if let browser = self.browser, browser.history { return browser.sections[section].1.count }
        return self.items.count
    }
    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "item", for: indexPath) as! VisualGramListCell
        let row = self.item(at: indexPath), theme = self.context.sharedContext.currentPresentationData.with { $0 }.theme
        cell.textLabel?.text = row.title; cell.detailTextLabel?.text = row.subtitle
        cell.detailTextLabel?.numberOfLines = self.browser == nil ? 2 : 3
        cell.accessibilityLabel = row.title + ". " + row.subtitle
        cell.textLabel?.textColor = theme.list.itemPrimaryTextColor; cell.detailTextLabel?.textColor = theme.list.itemSecondaryTextColor
        cell.backgroundColor = theme.list.itemBlocksBackgroundColor
        cell.giftPreview.isHidden = row.gift == nil
        if let gift = row.gift { cell.giftPreview.update(context: self.context, gift: gift, target: self.target, selected: false) }
        if let browser = self.browser {
            cell.textLabel?.font = .systemFont(ofSize: 16, weight: .medium)
            cell.detailTextLabel?.font = .systemFont(ofSize: 13)
            if row.isPending { cell.detailTextLabel?.textColor = theme.list.itemAccentColor }
            if browser.selecting {
                let selected = browser.isSelected(row.id)
                let mark = UIImageView(image: UIImage(systemName: selected ? "checkmark.circle.fill" : "circle"))
                mark.tintColor = selected ? theme.list.itemAccentColor : theme.list.itemSecondaryTextColor
                mark.frame = CGRect(x: 0, y: 0, width: 25, height: 25)
                cell.accessoryView = mark
                cell.accessibilityValue = selected ? "Выбрано" : nil
                return cell
            }
        }
        cell.accessibilityValue = nil
        if self.canDrag {
            let handle = UIImageView(image: UIImage(systemName: "line.3.horizontal")); handle.tintColor = theme.list.itemSecondaryTextColor
            handle.contentMode = .center; handle.frame = CGRect(x: 0, y: 0, width: 36, height: 36)
            handle.accessibilityLabel = "Изменить порядок"; cell.accessoryView = handle
        } else { cell.accessoryView = nil }
        return cell
    }
    private func confirmImportUndo(_ row: VisualGramListRow, completion: @escaping (Bool) -> Void) {
        guard let count = row.gift?.operationImportCount else { completion(false); return }
        let alert = UIAlertController(title: "Отменить копирование?", message: "Будут удалены только подарки из этого копирования (\(count)). Остальные подарки останутся в профиле.", preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Оставить", style: .cancel, handler: { _ in completion(false) }))
        alert.addAction(UIAlertAction(title: "Отменить копирование", style: .destructive, handler: { [weak self] _ in
            completion(true)
            self?.deleteRow(row.id)
        }))
        self.present(alert, animated: true)
    }
    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        let row = self.item(at: indexPath)
        if self.browser?.handle(row.id) == true {
            if self.browser?.selecting == true, tableView.indexPathsForVisibleRows?.contains(indexPath) == true {
                tableView.reloadRows(at: [indexPath], with: .none)
            }
            return
        }
        if row.gift?.operationEventKind == "collectionImport" {
            self.confirmImportUndo(row) { _ in }
        } else { self.openRow(row.id) }
    }
    func tableView(_ tableView: UITableView, leadingSwipeActionsConfigurationForRowAt indexPath: IndexPath) -> UISwipeActionsConfiguration? {
        let row = self.item(at: indexPath)
        guard self.allowsEditing, self.browser?.canSwipe != false, row.gift?.operationEventKind != "collectionImport",
              !row.id.hasPrefix("series:"), (row.gift?.operationInputs?.count ?? 0) < 2 || row.gift?.operationKind != .transfer else { return nil }
        let id = row.id
        return UISwipeActionsConfiguration(actions: [UIContextualAction(style: .normal, title: "Изменить", handler: { [weak self] _, _, done in done(true); self?.editRow(id) })])
    }
    func tableView(_ tableView: UITableView, trailingSwipeActionsConfigurationForRowAt indexPath: IndexPath) -> UISwipeActionsConfiguration? {
        guard self.allowsEditing, self.browser?.canSwipe != false else { return nil }
        let row = self.item(at: indexPath)
        if row.id.hasPrefix("series:") {
            return UISwipeActionsConfiguration(actions: [UIContextualAction(style: .destructive, title: "Остановить", handler: { [weak self] _, _, done in
                done(true); self?.openRow(row.id)
            })])
        }
        let title = row.isPending ? "Отменить отправку" : (self.showingHistory ? "Отменить операцию" : self.deleteTitle)
        let confirmation = self.showingHistory && !row.isPending ? "Связанные подарки и списания будут восстановлены в деморежиме." : self.deleteConfirmation
        let id = row.id
        let isImport = row.gift?.operationEventKind == "collectionImport"
        return UISwipeActionsConfiguration(actions: [UIContextualAction(style: .destructive, title: isImport ? "Отменить копирование" : title, handler: { [weak self] _, _, done in
            guard let self else { done(false); return }
            if isImport { self.confirmImportUndo(row, completion: done); return }
            let alert = UIAlertController(title: title + "?", message: confirmation, preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "Отмена", style: .cancel, handler: { _ in done(false) }))
            alert.addAction(UIAlertAction(title: title, style: .destructive, handler: { _ in self.deleteRow(id); done(true) }))
            self.present(alert, animated: true)
        })])
    }
    func tableView(_ tableView: UITableView, itemsForBeginning session: UIDragSession, at indexPath: IndexPath) -> [UIDragItem] {
        guard self.canDrag, !self.moving, let cell = tableView.cellForRow(at: indexPath), session.location(in: cell).x >= cell.bounds.width - 64 else { return [] }
        let id = self.items[indexPath.row].id, item = UIDragItem(itemProvider: NSItemProvider(object: self.items[indexPath.row].id as NSString))
        item.localObject = id; return [item]
    }
    func tableView(_ tableView: UITableView, dropSessionDidUpdate session: UIDropSession, withDestinationIndexPath destinationIndexPath: IndexPath?) -> UITableViewDropProposal {
        guard self.canDrag, session.localDragSession != nil, !self.moving,
              let id = session.items.first?.localObject as? String,
              let source = self.items.firstIndex(where: { $0.id == id }), !self.items.isEmpty else { return UITableViewDropProposal(operation: .forbidden) }
        let destination = min(destinationIndexPath?.row ?? self.items.count - 1, self.items.count - 1)
        guard (self.items[source].gift?.pinnedToTop == true) == (self.items[destination].gift?.pinnedToTop == true) else { return UITableViewDropProposal(operation: .forbidden) }
        return UITableViewDropProposal(operation: .move, intent: .insertAtDestinationIndexPath)
    }
    func tableView(_ tableView: UITableView, performDropWith coordinator: UITableViewDropCoordinator) {
        guard self.canDrag, let reorder = self.reorder, !self.moving, let item = coordinator.items.first, let id = item.dragItem.localObject as? String, let source = self.items.firstIndex(where: { $0.id == id }) else { return }
        let destination = min(coordinator.destinationIndexPath?.row ?? self.items.count - 1, self.items.count - 1)
        guard source != destination else { return }
        self.moving = true
        var tableFinished = false, dropFinished = false, committed = false
        let finish: () -> Void = { [weak self] in
            guard tableFinished, dropFinished, !committed, let self else { return }
            committed = true
            let success = reorder(self.items.map { $0.id }); self.moving = false; self.refresh()
            if !success {
                let alert = UIAlertController(title: "Список изменился", message: "Повтори перемещение для актуального списка.", preferredStyle: .alert)
                alert.addAction(UIAlertAction(title: "OK", style: .default)); self.present(alert, animated: true)
            }
        }
        self.table.performBatchUpdates({
            let moved = self.items.remove(at: source); self.items.insert(moved, at: destination)
            self.table.moveRow(at: IndexPath(row: source, section: 0), to: IndexPath(row: destination, section: 0))
        }, completion: { _ in tableFinished = true; finish() })
        let animation = coordinator.drop(item.dragItem, toRowAt: IndexPath(row: destination, section: 0))
        animation.addCompletion { _ in dropFinished = true; finish() }
    }
}

func duckGramMenuIcon(_ name: String, _ color: UIColor) -> UIImage {
    let rect = CGRect(x: 0, y: 0, width: 29, height: 29)
    return UIGraphicsImageRenderer(size: rect.size).image { _ in
        color.setFill()
        UIBezierPath(roundedRect: rect, cornerRadius: 7).fill()
        let config = UIImage.SymbolConfiguration(pointSize: 16, weight: .semibold)
        if let image = UIImage(systemName: name, withConfiguration: config) ?? UIImage(systemName: "star.fill") {
            let scale = min(1, 20 / max(image.size.width, image.size.height))
            let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
            image.withTintColor(.white, renderingMode: .alwaysOriginal).draw(in: CGRect(x: (29 - size.width) / 2, y: (29 - size.height) / 2, width: size.width, height: size.height))
        }
    }.withRenderingMode(.alwaysOriginal)
}

final class DuckGramGiftComposer: ViewController, UIPickerViewDataSource, UIPickerViewDelegate {
    enum Mode: Int { case ordinary, links, configured }
    let mode: Mode
    let sending: Bool
    let defaultPeer: EnginePeer.Id
    private let peerTitle: String
    private let giftContext: AccountContext
    private let scroll = UIScrollView()
    private let rows = UIStackView()
    private let senderField = UITextField()
    private let recipientField = UITextField()
    private let quantity = UITextField()
    private let ownerField = UITextField()
    private let intervalButton = UIButton(type: .system)
    private let intervalWheel = UIPickerView()
    private let intervalHint = UILabel()
    private let seriesButton = UIButton(type: .system)
    private var intervalRow: UIView?
    private var interval = 0
    private var seriesUpdates: Disposable?
    private var seriesTarget: EnginePeer.Id?
    private var seriesId: String?
    var openHistory: ((EnginePeer.Id, String) -> Void)?
    var giftInterval: Int { self.mode == .ordinary && self.giftCount > 1 ? self.interval : 0 }
    var ownerAddress: String? {
        let text = self.trim(self.ownerField.text)
        return self.mode == .ordinary || text.isEmpty ? nil : text
    }
    private let serial = UITextField()
    private let captionField = UITextField()
    private let links = UITextView()
    private let catalogButton = UIButton(type: .system)
    private let submitButton = UIButton(type: .system)
    private let feedback = UILabel()
    private let dateWheel = UIDatePicker()
    private let timerWheel = UIPickerView()
    private let dateButton = UIButton(type: .system)
    private let delayButton = UIButton(type: .system)
    private var chosenDate: Date?
    private var delay: Int = 0
    private(set) var chosenGift: StarGift?
    private(set) var attributes: [StarGift.UniqueGift.Attribute]?
    var openPicker: ((DuckGramGiftComposer) -> Void)?
    var sendDraft: ((DuckGramGiftComposer) -> Void)?
    var senderName: String { self.trim(self.senderField.text) }
    var recipientName: String { self.trim(self.recipientField.text) }
    var giftCaption: String { self.trim(self.captionField.text) }
    var giftLinks: String { self.trim(self.links.text) }
    var giftNumber: String { self.trim(self.serial.text) }
    var giftCount: Int { self.mode == .ordinary ? (Int(self.trim(self.quantity.text)) ?? 0) : 1 }
    var activeRequest: UUID?
    let loading = MetaDisposable()
    private var notice: DispatchWorkItem?
    private func trim(_ text: String?) -> String { (text ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }

    init(context: AccountContext, mode: Mode, sending: Bool, peer: EnginePeer.Id, title: String) {
        self.giftContext = context
        self.mode = mode
        self.sending = sending
        self.defaultPeer = peer
        self.peerTitle = peer == context.account.peerId ? "Я" : title
        super.init(navigationBarPresentationData: NavigationBarPresentationData(presentationData: context.sharedContext.currentPresentationData.with { $0 }))
        self.title = ["Обычный подарок", "NFT по ссылке", "Создать NFT"][mode.rawValue]
        self.navigationItem.rightBarButtonItem = UIBarButtonItem(title: "Очистить", style: .plain, target: self, action: #selector(self.clearDraft))
    }
    required init(coder: NSCoder) { preconditionFailure() }
    deinit { self.loading.dispose(); self.notice?.cancel(); self.seriesUpdates?.dispose() }

    func deliveryTime() -> (timestamp: Int32, delayed: Bool) {
        // The scheduler uses the local clock. Only immediate sends use Telegram time.
        let now = Date()
        if self.delay > 0 || self.chosenDate != nil {
            let date = self.delay > 0 ? now.addingTimeInterval(Double(self.delay)) : (self.chosenDate ?? now)
            let timestamp = Int32(clamping: Int64(date.timeIntervalSince1970))
            return (timestamp, timestamp > Int32(clamping: Int64(now.timeIntervalSince1970)))
        }
        return (self.giftContext.account.network.getApproximateRemoteTimestamp(), false)
    }

    func peerForDefault(_ input: String) -> EnginePeer.Id? {
        if input == "Я" { return self.giftContext.account.peerId }
        if input == self.peerTitle { return self.defaultPeer }
        return nil
    }

    private func heading(_ text: String) {
        let label = UILabel()
        label.text = "   " + text.uppercased()
        label.font = .systemFont(ofSize: 13)
        label.textColor = self.giftContext.sharedContext.currentPresentationData.with { $0 }.theme.list.itemSecondaryTextColor
        self.rows.addArrangedSubview(label)
        self.rows.setCustomSpacing(6, after: label)
    }

    private func group(_ views: [UIView]) {
        let block = UIStackView(arrangedSubviews: views)
        block.axis = .vertical
        block.backgroundColor = self.giftContext.sharedContext.currentPresentationData.with { $0 }.theme.list.itemBlocksBackgroundColor
        block.layer.cornerRadius = 19
        block.layer.cornerCurve = .continuous
        block.clipsToBounds = true
        self.rows.addArrangedSubview(block)
    }

    private func line(_ title: String, _ symbol: String, _ tint: UIColor, _ control: UIView) -> UIView {
        let label = UILabel()
        label.text = title
        label.font = .systemFont(ofSize: 16)
        label.textColor = self.giftContext.sharedContext.currentPresentationData.with { $0 }.theme.list.itemPrimaryTextColor
        label.setContentCompressionResistancePriority(.required, for: .horizontal)
        let icon = UIImageView(image: duckGramMenuIcon(symbol, tint))
        icon.widthAnchor.constraint(equalToConstant: 29).isActive = true
        icon.heightAnchor.constraint(equalToConstant: 29).isActive = true
        let line = UIStackView(arrangedSubviews: [icon, label, control])
        line.isLayoutMarginsRelativeArrangement = true
        line.layoutMargins = UIEdgeInsets(top: 8, left: 13, bottom: 8, right: 13)
        line.alignment = .center
        line.spacing = 9
        let height = line.heightAnchor.constraint(greaterThanOrEqualToConstant: 51)
        height.priority = .defaultHigh; height.isActive = true
        control.accessibilityLabel = title
        control.setContentHuggingPriority(.defaultLow, for: .horizontal)
        control.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        if let field = control as? UITextField {
            field.textAlignment = .right
            field.font = .systemFont(ofSize: 16)
            field.autocapitalizationType = .none
            field.autocorrectionType = .no
            field.textColor = label.textColor
            field.adjustsFontSizeToFitWidth = true
            field.minimumFontSize = 12
            if field.keyboardType == .numberPad { field.inputAccessoryView = duckGramKeyboardToolbar(for: field) }
            field.addTarget(self, action: #selector(self.focused(_:)), for: .editingDidBegin)
            field.addTarget(field, action: #selector(UIResponder.resignFirstResponder), for: .editingDidEndOnExit)
        } else if let button = control as? UIButton {
            button.contentHorizontalAlignment = .right
            button.titleLabel?.lineBreakMode = .byTruncatingTail
            button.titleLabel?.font = .systemFont(ofSize: 16)
            button.titleLabel?.adjustsFontSizeToFitWidth = true
            button.titleLabel?.minimumScaleFactor = 0.75
            if button === self.catalogButton {
                button.titleLabel?.numberOfLines = 2
                button.titleLabel?.textAlignment = .right
            }
        }
        return line
    }

    override func loadDisplayNode() {
        self.displayNode = ASDisplayNode()
        self.displayNodeDidLoad()
        let theme = self.giftContext.sharedContext.currentPresentationData.with { $0 }.theme
        self.view.overrideUserInterfaceStyle = theme.overallDarkAppearance ? .dark : .light
        self.view.backgroundColor = theme.list.blocksBackgroundColor
        self.view.tintColor = theme.list.itemAccentColor
        self.view.addSubview(self.scroll)
        self.scroll.keyboardDismissMode = .interactive
        self.scroll.contentInsetAdjustmentBehavior = .never
        self.scroll.alwaysBounceVertical = true
        self.rows.axis = .vertical
        self.rows.spacing = 18
        self.scroll.addSubview(self.rows)
        self.senderField.placeholder = self.sending ? "@имя или ID" : "Не указан"
        self.recipientField.placeholder = "@имя или ID"
        self.captionField.placeholder = "Необязательно"
        if self.mode == .links {
            let hint = UILabel()
            hint.text = "Ссылки на NFT · по одной в строке"
            hint.numberOfLines = 0
            hint.font = .systemFont(ofSize: 14)
            hint.textColor = theme.list.itemSecondaryTextColor
            self.rows.addArrangedSubview(hint); self.rows.setCustomSpacing(6, after: hint)
            self.links.accessibilityLabel = "Ссылки на NFT"
            self.links.inputAccessoryView = duckGramKeyboardToolbar(for: self.links)
            NotificationCenter.default.addObserver(self, selector: #selector(self.focusedLinks(_:)), name: UITextView.textDidBeginEditingNotification, object: self.links)
            self.links.autocorrectionType = .no; self.links.autocapitalizationType = .none
            self.links.font = .systemFont(ofSize: 16)
            self.links.textColor = theme.list.itemPrimaryTextColor
            self.links.backgroundColor = .clear
            self.links.textContainerInset = UIEdgeInsets(top: 12, left: 9, bottom: 12, right: 9)
            self.links.heightAnchor.constraint(equalToConstant: 106).isActive = true
            self.group([self.links])
        } else {
            self.catalogButton.addTarget(self, action: #selector(self.pickGift), for: .touchUpInside)
            let giftLine = self.line("Подарок", "gift.fill", .systemPink, self.catalogButton)
            if self.mode == .ordinary {
                self.quantity.keyboardType = .numberPad
                let presets = UIStackView()
                presets.distribution = .fillEqually
                for amount in [1, 10, 50, 100, 500] {
                    let button = UIButton(type: .system)
                    button.tag = amount; button.setTitle(String(amount), for: .normal)
                    button.addTarget(self, action: #selector(self.useQuantity(_:)), for: .touchUpInside)
                    presets.addArrangedSubview(button)
                }
                presets.heightAnchor.constraint(equalToConstant: 44).isActive = true
                self.group([giftLine, self.line("Количество", "square.stack.fill", .systemPurple, self.quantity), presets])
                self.quantity.addTarget(self, action: #selector(self.quantityChanged), for: .editingChanged)
                self.intervalButton.addTarget(self, action: #selector(self.toggleInterval), for: .touchUpInside)
                self.intervalWheel.dataSource = self
                self.intervalWheel.delegate = self
                self.group([self.line("Интервал", "timer", .systemOrange, self.intervalButton), self.intervalWheel])
                self.intervalRow = self.rows.arrangedSubviews.last
                self.intervalHint.textColor = theme.list.itemSecondaryTextColor
                self.intervalHint.font = .systemFont(ofSize: 13)
                self.intervalHint.numberOfLines = 0
                self.rows.addArrangedSubview(self.intervalHint)
                if let row = self.intervalRow { self.rows.setCustomSpacing(6, after: row) }
            } else {
                self.serial.keyboardType = .numberPad; self.serial.placeholder = "Случайный"
                self.group([giftLine, self.line("Номер", "number", .systemGray, self.serial)])
            }
        }
        self.heading("Участники")
        var people = [self.line("От кого", "person.fill", .systemBlue, self.senderField),
                      self.line("Кому", "person.fill", .systemGreen, self.recipientField)]
        if self.mode != .ordinary {
            self.ownerField.placeholder = "Необязательно"
            self.ownerField.keyboardType = .asciiCapable
            self.ownerField.spellCheckingType = .no
            self.ownerField.smartDashesType = .no
            people.append(self.line("Адрес TON", "diamond.fill", .systemTeal, self.ownerField))
        }
        self.group(people)
        self.heading("Подробности")
        let dismissKeyboard = UITapGestureRecognizer(target: self, action: #selector(self.hideKeyboard))
        dismissKeyboard.cancelsTouchesInView = false
        self.scroll.addGestureRecognizer(dismissKeyboard)
        self.dateWheel.datePickerMode = .dateAndTime
        self.dateWheel.preferredDatePickerStyle = .wheels
        self.dateWheel.minimumDate = Date(timeIntervalSince1970: 0)
        self.dateWheel.maximumDate = Date(timeIntervalSince1970: TimeInterval(Int32.max - 60))
        self.dateWheel.addTarget(self, action: #selector(self.dateChanged), for: .valueChanged)
        self.dateButton.addTarget(self, action: #selector(self.toggleDate), for: .touchUpInside)
        let nowButton = UIButton(type: .system)
        nowButton.setTitle("Сбросить дату и таймер", for: .normal)
        nowButton.addTarget(self, action: #selector(self.resetTime), for: .touchUpInside)
        nowButton.heightAnchor.constraint(equalToConstant: 42).isActive = true
        self.delayButton.addTarget(self, action: #selector(self.toggleDelay), for: .touchUpInside)
        self.timerWheel.dataSource = self; self.timerWheel.delegate = self
        self.group([self.line("Подпись", "message.fill", .systemTeal, self.captionField),
            self.line("Дата", "calendar", .systemRed, self.dateButton), self.dateWheel,
            self.line("Отправить через", "timer", .systemOrange, self.delayButton), self.timerWheel, nowButton])
        self.submitButton.layer.cornerRadius = 23
        self.submitButton.titleLabel?.font = .systemFont(ofSize: 17, weight: .semibold)
        self.submitButton.backgroundColor = theme.list.itemCheckColors.fillColor
        self.submitButton.setTitleColor(theme.list.itemCheckColors.foregroundColor, for: .normal)
        self.submitButton.titleLabel?.adjustsFontSizeToFitWidth = true
        self.submitButton.titleLabel?.minimumScaleFactor = 0.8
        self.submitButton.addTarget(self, action: #selector(self.submitDraft), for: .touchUpInside)
        self.view.addSubview(self.submitButton)
        self.feedback.numberOfLines = 0; self.feedback.textAlignment = .center
        self.feedback.font = .systemFont(ofSize: 14, weight: .medium)
        self.feedback.isHidden = true
        self.rows.addArrangedSubview(self.feedback)
        self.seriesButton.setTitle("Открыть историю", for: .normal)
        self.seriesButton.addTarget(self, action: #selector(self.showSeries), for: .touchUpInside)
        self.rows.addArrangedSubview(self.seriesButton)
        self.clearDraft()
    }

    override func containerLayoutUpdated(_ layout: ContainerViewLayout, transition: ContainedViewLayoutTransition) {
        super.containerLayoutUpdated(layout, transition: transition)
        let top = self.navigationLayout(layout: layout).navigationFrame.maxY
        let width = max(0, layout.size.width - layout.safeInsets.left - layout.safeInsets.right - 32)
        let bottom = max(layout.inputHeight ?? 0, layout.intrinsicInsets.bottom)
        let available = max(0, layout.size.height - bottom - top)
        self.submitButton.isHidden = (layout.inputHeight ?? 0) > 0 && available < 138
        self.submitButton.frame = CGRect(x: layout.safeInsets.left + 16, y: layout.size.height - bottom - 58, width: width, height: 48)
        self.scroll.frame = CGRect(x: 0, y: top, width: layout.size.width, height: max(0, available - (self.submitButton.isHidden ? 0 : 66)))
        let size = self.rows.systemLayoutSizeFitting(CGSize(width: width, height: 0), withHorizontalFittingPriority: .required, verticalFittingPriority: .fittingSizeLevel)
        self.rows.frame = CGRect(x: layout.safeInsets.left + 16, y: 12, width: width, height: size.height)
        self.scroll.contentSize = CGSize(width: layout.size.width, height: size.height + 32)
        self.rows.layoutIfNeeded()
        if let focused = ([self.senderField, self.recipientField, self.quantity, self.serial, self.captionField, self.ownerField, self.links] as [UIView]).first(where: { $0.isFirstResponder }) {
            self.scroll.scrollRectToVisible(focused.convert(focused.bounds, to: self.scroll).insetBy(dx: 0, dy: -8), animated: false)
        }
    }

    @objc private func hideKeyboard(_ recognizer: UITapGestureRecognizer) {
        var current = self.scroll.hitTest(recognizer.location(in: self.scroll), with: nil)
        while let element = current {
            if element is UITextField || element is UITextView { return }
            current = element.superview
        }
        self.view.endEditing(true)
    }
    @objc private func focused(_ field: UITextField) {
        field.selectAll(nil)
        self.requestLayout(transition: .immediate)
    }
    @objc private func focusedLinks(_ notification: Notification) { self.requestLayout(transition: .immediate) }
    private func revealWheel(_ wheel: UIView) {
        guard !wheel.isHidden else { return }
        self.rows.layoutIfNeeded()
        self.scroll.scrollRectToVisible(wheel.convert(wheel.bounds, to: self.scroll).insetBy(dx: 0, dy: -8), animated: !UIAccessibility.isReduceMotionEnabled)
    }
    @objc private func useQuantity(_ button: UIButton) {
        self.quantity.text = String(button.tag)
        self.quantityChanged()
    }
    @objc private func quantityChanged() {
        let visible = (2 ... 500).contains(self.giftCount)
        self.intervalRow?.isHidden = !visible
        self.intervalHint.isHidden = !visible
        if !visible { self.intervalWheel.isHidden = true }
        self.updateTime()
    }
    @objc private func toggleInterval() {
        self.view.endEditing(true)
        self.timerWheel.isHidden = true; self.dateWheel.isHidden = true
        self.intervalWheel.isHidden.toggle()
        for (i, n) in [self.interval / 3600, self.interval / 60 % 60, self.interval % 60].enumerated() {
            self.intervalWheel.selectRow(n, inComponent: i, animated: false)
        }
        self.updateTime()
        self.revealWheel(self.intervalWheel)
    }

    func watchSeries(_ id: String, target: EnginePeer.Id, count: Int) {
        self.notice?.cancel()
        self.seriesUpdates?.dispose()
        self.seriesId = id
        self.seriesTarget = target
        self.seriesButton.isHidden = false
        let account = self.giftContext.account.peerId
        self.seriesUpdates = (VisualGramLocalAppearance.shared.changes |> deliverOnMainQueue).start(next: { [weak self] _ in
            guard let self, self.seriesId == id, self.activeRequest == nil else { return }
            let remaining = VisualGramLocalAppearance.shared.appearance(accountId: account).scheduledGifts?.filter { $0.series?.id == id }.count ?? 0
            self.feedback.text = remaining == 0 ? "Серия завершена" : "Отправлено \(max(0, count - remaining)) из \(count)"
            self.feedback.isHidden = false
            self.requestLayout(transition: .immediate)
            if remaining == 0 { self.seriesUpdates?.dispose() }
        })
        self.requestLayout(transition: .immediate)
    }
    @objc private func showSeries() {
        if let target = self.seriesTarget, let series = self.seriesId { self.openHistory?(target, series) }
    }
    private func clearProgress() {
        self.seriesUpdates?.dispose(); self.seriesUpdates = nil
        self.seriesButton.isHidden = true; self.seriesId = nil; self.seriesTarget = nil
    }
    @objc private func pickGift() { self.view.endEditing(true); self.openPicker?(self) }
    @objc private func clearDraft() {
        guard self.activeRequest == nil else { return }
        self.senderField.text = self.sending ? self.peerTitle : ""
        self.recipientField.text = self.sending ? "" : self.peerTitle
        self.clearProgress()
        self.ownerField.text = ""
        self.interval = 0
        self.quantity.text = "1"; self.captionField.text = ""; self.serial.text = ""; self.links.text = ""
        self.chosenGift = nil; self.attributes = nil
        self.catalogButton.setTitle("Выбрать ›", for: .normal)
        self.chosenDate = nil; self.delay = 0
        self.dateWheel.isHidden = true; self.timerWheel.isHidden = true
        self.feedback.isHidden = true
        self.quantityChanged()
    }
    func selected(_ gift: StarGift, attributes: [StarGift.UniqueGift.Attribute]?) {
        self.chosenGift = gift; self.attributes = attributes
        let name: String
        switch gift {
        case let .generic(value): name = value.title ?? "Подарок выбран"
        case let .unique(value): name = value.title
        }
        self.catalogButton.setTitle(name + " ›", for: .normal)
    }
    private func updateTime() {
        let label = self.chosenDate.map { DateFormatter.localizedString(from: $0, dateStyle: .short, timeStyle: .short) } ?? "Сейчас"
        self.dateButton.setTitle(label, for: .normal)
        let gap = self.giftInterval
        self.intervalButton.setTitle(gap == 0 ? "Без интервала" : String(format: "%02d:%02d:%02d", gap / 3600, gap / 60 % 60, gap % 60), for: .normal)
        if (2 ... 500).contains(self.giftCount) {
            let seconds = (self.giftCount - 1) * gap
            let parts = [(seconds / 3600, "ч"), (seconds / 60 % 60, "мин"), (seconds % 60, "с")]
            let duration = parts.filter { $0.0 > 0 }.map { "\($0.0) \($0.1)" }.joined(separator: " ")
            self.intervalHint.text = gap == 0 ? "   Все подарки будут отправлены сразу." : "   Вся серия займёт \(duration)."
        }
        self.delayButton.setTitle(self.delay == 0 ? "Сразу" : String(format: "%02d:%02d:%02d", self.delay / 3600, self.delay / 60 % 60, self.delay % 60), for: .normal)
        let later = self.delay > 0 || (self.chosenDate?.timeIntervalSinceNow ?? 0) > 0
        self.submitButton.setTitle(later ? "Отложить" : (self.sending ? "Отправить подарок" : "Добавить в профиль"), for: .normal)
        self.requestLayout(transition: .immediate)
    }
    @objc private func resetTime() {
        self.interval = 0; self.intervalWheel.isHidden = true
        self.chosenDate = nil; self.delay = 0
        self.dateWheel.isHidden = true; self.timerWheel.isHidden = true
        self.updateTime()
    }
    @objc private func toggleDate() {
        self.intervalWheel.isHidden = true
        self.view.endEditing(true); self.timerWheel.isHidden = true
        self.dateWheel.isHidden = !self.dateWheel.isHidden
        if !self.dateWheel.isHidden { self.dateWheel.date = self.chosenDate ?? Date() }
        self.updateTime()
        self.revealWheel(self.dateWheel)
    }
    @objc private func toggleDelay() {
        self.intervalWheel.isHidden = true
        self.view.endEditing(true); self.dateWheel.isHidden = true
        self.timerWheel.isHidden = !self.timerWheel.isHidden
        if !self.timerWheel.isHidden {
            for (index, n) in [self.delay / 3600, self.delay / 60 % 60, self.delay % 60].enumerated() {
                self.timerWheel.selectRow(n, inComponent: index, animated: false)
            }
        }
        self.updateTime()
        self.revealWheel(self.timerWheel)
    }
    @objc private func dateChanged() { self.chosenDate = self.dateWheel.date; self.delay = 0; self.updateTime() }
    func numberOfComponents(in pickerView: UIPickerView) -> Int { 3 }
    func pickerView(_ pickerView: UIPickerView, numberOfRowsInComponent component: Int) -> Int { component == 0 ? 24 : 60 }
    func pickerView(_ pickerView: UIPickerView, titleForRow row: Int, forComponent component: Int) -> String? {
        return String(row) + [" ч", " мин", " сек"][component]
    }
    func pickerView(_ pickerView: UIPickerView, didSelectRow row: Int, inComponent component: Int) {
        let seconds = pickerView.selectedRow(inComponent: 0) * 3600 + pickerView.selectedRow(inComponent: 1) * 60 + pickerView.selectedRow(inComponent: 2)
        if pickerView === self.intervalWheel { self.interval = seconds }
        else { self.chosenDate = nil; self.delay = seconds }
        self.updateTime()
    }
    @objc private func submitDraft() {
        guard self.activeRequest == nil else { return }
        self.view.endEditing(true)
        self.feedback.isHidden = true
        self.notice?.cancel()
        self.clearProgress()
        self.intervalWheel.isHidden = true
        self.activeRequest = UUID()
        self.rows.isUserInteractionEnabled = false
        self.submitButton.isEnabled = false
        self.navigationItem.rightBarButtonItem?.isEnabled = false
        self.submitButton.setTitle("Сохранение…", for: .normal)
        self.sendDraft?(self)
    }
    func finish(_ text: String, success: Bool = false) {
        self.activeRequest = nil
        self.rows.isUserInteractionEnabled = true
        self.submitButton.isEnabled = true
        self.navigationItem.rightBarButtonItem?.isEnabled = true
        self.feedback.text = text
        self.feedback.textColor = success ? .systemGreen : .systemRed
        self.feedback.isHidden = false
        self.dateWheel.isHidden = true; self.timerWheel.isHidden = true
        self.updateTime()
        UIAccessibility.post(notification: .announcement, argument: text)
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.scroll.scrollRectToVisible(self.feedback.convert(self.feedback.bounds, to: self.scroll), animated: true)
        }
        self.notice?.cancel()
        if success {
            let clear = DispatchWorkItem { [weak self] in self?.feedback.isHidden = true; self?.requestLayout(transition: .immediate) }
            self.notice = clear
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.5, execute: clear)
        }
    }
}
