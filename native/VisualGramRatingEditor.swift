import UIKit
import AsyncDisplayKit
import Display
import SwiftSignalKit
import AccountContext
import TelegramCore
import TelegramPresentationData
import PresentationDataUtils
import ProfileLevelInfoScreen

final class VisualGramRatingEditor: ViewController, UIPickerViewDataSource, UIPickerViewDelegate {
    private let accountContext: AccountContext
    private let peerId: EnginePeer.Id
    private let palette: PresentationTheme
    private let scale: VisualGramRatingScale
    private let original: VisualGramRatingPlan?
    private let lookup = MetaDisposable()
    private let scroll = UIScrollView()
    private let rows = UIStackView()
    private let level = UITextField()
    private let points = UITextField()
    private let addition = UITextField()
    private let delay = UIButton(type: .system)
    private let wheel = UIPickerView()
    private let progress = UIProgressView(progressViewStyle: .default)
    private let boundaries = UILabel()
    private let forecast = UILabel()
    private let preview = UIButton(type: .system)
    private var retainedDeadline: Int64?
    private var timer: Foundation.Timer?
    private var saving = false

    init(context: AccountContext, peerId: EnginePeer.Id) {
        self.accountContext = context
        self.peerId = peerId
        self.scale = .current
        let source = VisualGramLocalAppearance.shared.appearance(accountId: context.account.peerId, targetPeerId: peerId)
        self.original = source.ratingPlan
        let presentation = context.sharedContext.currentPresentationData.with { $0 }
        self.palette = presentation.theme
        super.init(navigationBarPresentationData: NavigationBarPresentationData(presentationData: presentation))
        self.title = "Рейтинг"
        self.navigationItem.rightBarButtonItem = UIBarButtonItem(title: "Готово", style: .done, target: self, action: #selector(self.save))
    }

    required init(coder: NSCoder) { preconditionFailure() }
    deinit {
        self.lookup.dispose()
        self.timer?.invalidate()
    }

    private func block(_ views: [UIView], padding: CGFloat = 0) -> UIStackView {
        let stack = UIStackView(arrangedSubviews: views)
        stack.axis = .vertical
        stack.spacing = padding > 0 ? 10 : 0
        stack.isLayoutMarginsRelativeArrangement = true
        stack.layoutMargins = UIEdgeInsets(top: padding, left: 14, bottom: padding, right: 14)
        stack.backgroundColor = self.palette.list.itemBlocksBackgroundColor
        stack.layer.cornerRadius = 19
        stack.layer.cornerCurve = .continuous
        stack.clipsToBounds = true
        self.rows.addArrangedSubview(stack)
        return stack
    }

    private func row(_ text: String, symbol: String, color: UIColor, value: UIView) -> UIStackView {
        let icon = UIImageView(image: duckGramMenuIcon(symbol, color))
        let label = UILabel()
        label.font = .systemFont(ofSize: 16)
        label.text = text
        label.textColor = self.palette.list.itemPrimaryTextColor
        label.setContentCompressionResistancePriority(.required, for: .horizontal)
        let stack = UIStackView(arrangedSubviews: [icon, label, value])
        stack.spacing = 9
        stack.alignment = .center
        stack.heightAnchor.constraint(greaterThanOrEqualToConstant: 52).isActive = true
        icon.widthAnchor.constraint(equalToConstant: 29).isActive = true
        icon.heightAnchor.constraint(equalToConstant: 29).isActive = true
        value.setContentHuggingPriority(.defaultLow, for: .horizontal)
        value.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        value.accessibilityLabel = text
        return stack
    }

    private func rule() -> UIView {
        let line = UIView()
        line.backgroundColor = self.palette.list.itemSecondaryTextColor.withAlphaComponent(0.22)
        line.heightAnchor.constraint(equalToConstant: 0.5).isActive = true
        return line
    }

    override func loadDisplayNode() {
        self.displayNode = ASDisplayNode()
        self.displayNodeDidLoad()
        let list = self.palette.list
        self.view.overrideUserInterfaceStyle = self.palette.overallDarkAppearance ? .dark : .light
        self.view.backgroundColor = list.blocksBackgroundColor
        self.view.tintColor = list.itemAccentColor
        self.view.addSubview(self.scroll)
        self.scroll.keyboardDismissMode = .interactive
        self.scroll.alwaysBounceVertical = true
        self.scroll.contentInsetAdjustmentBehavior = .never
        self.rows.axis = .vertical
        self.rows.spacing = 16
        self.rows.translatesAutoresizingMaskIntoConstraints = false
        self.scroll.addSubview(self.rows)
        let guide = self.scroll.contentLayoutGuide
        NSLayoutConstraint.activate([
            self.rows.topAnchor.constraint(equalTo: guide.topAnchor, constant: 16),
            self.rows.bottomAnchor.constraint(equalTo: guide.bottomAnchor, constant: -24),
            self.rows.leadingAnchor.constraint(equalTo: guide.leadingAnchor, constant: 16),
            self.rows.trailingAnchor.constraint(equalTo: guide.trailingAnchor, constant: -16),
            self.rows.widthAnchor.constraint(equalTo: self.scroll.frameLayoutGuide.widthAnchor, constant: -32)
        ])

        for field in [self.level, self.points, self.addition] {
            field.textAlignment = .right
            field.textColor = list.itemPrimaryTextColor
            field.font = .monospacedDigitSystemFont(ofSize: 17, weight: .regular)
            field.adjustsFontSizeToFitWidth = true
            field.minimumFontSize = 11
            field.heightAnchor.constraint(equalToConstant: 44).isActive = true
            field.keyboardType = .numberPad
            field.addTarget(self, action: #selector(self.focus(_:)), for: .editingDidBegin)
            field.addTarget(self, action: #selector(self.edited(_:)), for: .editingChanged)
            field.addTarget(self, action: #selector(self.formatFields), for: .editingDidEnd)
            let toolbar = UIToolbar()
            var buttons: [UIBarButtonItem] = []
            if field != self.addition {
                buttons.append(UIBarButtonItem(title: "±", style: .plain, target: self, action: #selector(self.changeSign)))
            }
            buttons.append(UIBarButtonItem(barButtonSystemItem: .flexibleSpace, target: nil, action: nil))
            buttons.append(UIBarButtonItem(title: field == self.addition ? "Скрыть" : "Далее", style: .done, target: self, action: #selector(self.nextField)))
            toolbar.items = buttons
            toolbar.sizeToFit()
            field.inputAccessoryView = toolbar
        }
        self.level.font = .monospacedDigitSystemFont(ofSize: 24, weight: .semibold)
        self.level.textColor = list.itemAccentColor
        self.level.placeholder = "−1…\(self.scale.maximumLevel)"
        self.points.placeholder = "0"
        self.addition.placeholder = "Без прибавки"
        self.progress.progressTintColor = list.itemAccentColor
        self.progress.trackTintColor = list.itemAccentColor.withAlphaComponent(0.14)
        self.progress.heightAnchor.constraint(equalToConstant: 6).isActive = true
        for label in [self.boundaries, self.forecast] {
            label.font = .systemFont(ofSize: 14)
            label.textColor = list.itemSecondaryTextColor
            label.numberOfLines = 0
            label.textAlignment = .center
        }
        _ = self.block([
            self.row("Уровень", symbol: "chart.bar.fill", color: .systemOrange, value: self.level),
            self.progress, self.boundaries
        ], padding: 12)
        self.delay.contentHorizontalAlignment = .right
        self.delay.titleLabel?.font = .systemFont(ofSize: 16)
        self.delay.titleLabel?.adjustsFontSizeToFitWidth = true
        self.delay.titleLabel?.minimumScaleFactor = 0.75
        self.delay.heightAnchor.constraint(equalToConstant: 44).isActive = true
        self.delay.addTarget(self, action: #selector(self.toggleWheel), for: .touchUpInside)
        self.wheel.dataSource = self
        self.wheel.delegate = self
        self.wheel.isHidden = true
        _ = self.block([
            self.row("Сейчас", symbol: "star.fill", color: .systemBlue, value: self.points),
            self.rule(),
            self.row("Добавить", symbol: "plus", color: .systemGreen, value: self.addition),
            self.rule(),
            self.row("Через", symbol: "clock.fill", color: .systemPurple, value: self.delay),
            self.wheel
        ])
        self.rows.addArrangedSubview(self.forecast)
        self.preview.setTitle("Как в профиле", for: .normal)
        self.preview.titleLabel?.font = .systemFont(ofSize: 17, weight: .medium)
        self.preview.titleLabel?.adjustsFontSizeToFitWidth = true
        self.preview.heightAnchor.constraint(equalToConstant: 50).isActive = true
        self.preview.addTarget(self, action: #selector(self.showPreview), for: .touchUpInside)
        _ = self.block([self.preview])
        if self.original != nil {
            let reset = UIButton(type: .system)
            reset.setTitle("Вернуть рейтинг Telegram", for: .normal)
            reset.titleLabel?.adjustsFontSizeToFitWidth = true
            reset.setTitleColor(list.itemDestructiveColor, for: .normal)
            reset.heightAnchor.constraint(equalToConstant: 44).isActive = true
            reset.addTarget(self, action: #selector(self.resetRating), for: .touchUpInside)
            self.rows.addArrangedSubview(reset)
        }
        self.populate()
    }

    override func containerLayoutUpdated(_ layout: ContainerViewLayout, transition: ContainedViewLayoutTransition) {
        super.containerLayoutUpdated(layout, transition: transition)
        let top = self.navigationLayout(layout: layout).navigationFrame.maxY
        let bottom = max(layout.inputHeight ?? 0, layout.intrinsicInsets.bottom)
        self.scroll.frame = CGRect(x: layout.safeInsets.left, y: top, width: max(0, layout.size.width - layout.safeInsets.left - layout.safeInsets.right), height: max(0, layout.size.height - top - bottom))
        self.scroll.layoutIfNeeded()
        if let field = [self.points, self.level, self.addition].first(where: { $0.isFirstResponder }) {
            self.scroll.scrollRectToVisible(field.convert(field.bounds, to: self.scroll).insetBy(dx: 0, dy: -12), animated: false)
        }
    }

    private static func formatted(_ number: Int64) -> String {
        let digits = String(number.magnitude)
        return (number < 0 ? "−" : "") + digits.enumerated().map { index, digit in
            (index > 0 && (digits.count - index) % 3 == 0 ? " " : "") + String(digit)
        }.joined()
    }

    private func number(_ field: UITextField) -> Int64? {
        let value = (field.text ?? "").filter { !$0.isWhitespace }.replacingOccurrences(of: "−", with: "-")
        return Int64(value)
    }

    private var now: Int64 { Int64(Date().timeIntervalSince1970) }

    private func populate() {
        let now = self.now
        let rating = self.original?.current(at: now)
        let pending = self.original?.upcoming(at: now)
        self.points.text = rating.map { Self.formatted($0.stars) }
        self.level.text = rating.map { String($0.level) }
        self.addition.text = nil
        if let pending, let rating {
            self.addition.text = Self.formatted(pending.rating.stars - rating.stars)
        }
        self.retainedDeadline = pending.map { Int64($0.timestamp) }
        let secondsLeft: Int64 = self.retainedDeadline.map { $0 - now } ?? 86_400
        let minutes: Int64 = min(525_600, (secondsLeft + 59) / 60)
        for (index, row) in [minutes / 1440, minutes / 60 % 24, minutes % 60].enumerated() {
            self.wheel.selectRow(Int(row), inComponent: index, animated: false)
        }
        if let deadline = self.retainedDeadline {
            let timer = Foundation.Timer(fire: Date(timeIntervalSince1970: Double(deadline)), interval: 0, repeats: false) { [weak self] _ in
                guard let self, self.retainedDeadline == deadline else { return }
                if let original = self.original, let pending = original.pending,
                   self.number(self.points) == original.initial.stars,
                   self.number(self.addition) == pending.rating.stars - original.initial.stars {
                    self.populate()
                } else {
                    self.updatePreview()
                }
            }
            self.timer = timer
            RunLoop.main.add(timer, forMode: .common)
        }
        self.updatePreview()
    }

    @objc private func nextField() {
        if self.level.isFirstResponder { self.points.becomeFirstResponder() }
        else if self.points.isFirstResponder { self.addition.becomeFirstResponder() }
        else { self.view.endEditing(true) }
    }

    @objc private func focus(_ field: UITextField) {
        self.wheel.isHidden = true
        if let number = self.number(field) { field.text = String(number) }
        field.selectAll(nil)
        self.requestLayout(transition: .immediate)
    }

    @objc private func changeSign() {
        let field = self.level.isFirstResponder ? self.level : self.points
        let text = field.text ?? ""
        field.text = text.hasPrefix("-") ? String(text.dropFirst()) : "-" + text
        self.edited(field)
    }

    @objc private func edited(_ field: UITextField) {
        if field == self.level {
            if let raw = self.number(field), let selected = Int(exactly: raw), let minimum = self.scale.minimum(level: selected) {
                if self.number(self.points).map({ Int(self.scale.rating($0).level) }) != selected {
                    self.points.text = Self.formatted(minimum)
                }
            } else {
                self.points.text = nil
            }
        } else if field == self.points {
            self.level.text = self.number(field).map { String(self.scale.rating($0).level) }
        }
        self.updatePreview()
    }

    @objc private func formatFields() {
        for field in [self.points, self.addition] where !field.isFirstResponder {
            if let number = self.number(field) { field.text = Self.formatted(number) }
        }
    }

    private var interval: Int64 {
        let days = self.wheel.selectedRow(inComponent: 0)
        let hours = self.wheel.selectedRow(inComponent: 1)
        let minutes = self.wheel.selectedRow(inComponent: 2)
        return Int64(days * 86400 + hours * 3600 + minutes * 60)
    }

    private func draft() -> VisualGramRatingPlan? {
        guard let points = self.number(self.points), let add = (self.addition.text ?? "").isEmpty ? Int64(0) : self.number(self.addition) else { return nil }
        let now = self.now
        if let deadline = self.retainedDeadline, deadline <= now { return nil }
        return self.scale.plan(stars: points, addition: add, deadline: self.retainedDeadline ?? (now + self.interval), now: now)
    }

    private func updatePreview() {
        let seconds = max(0, self.retainedDeadline.map { $0 - self.now } ?? self.interval)
        var parts: [String] = []
        if seconds >= 86400 { parts.append("\(seconds / 86400) дн.") }
        if seconds / 3600 % 24 != 0 { parts.append("\(seconds / 3600 % 24) ч") }
        if seconds / 60 % 60 != 0 { parts.append("\(seconds / 60 % 60) мин") }
        self.delay.setTitle(parts.isEmpty ? (seconds == 0 ? "Выбрать" : "< 1 мин") : parts.joined(separator: " "), for: .normal)
        let plan = self.draft()
        self.navigationItem.rightBarButtonItem?.isEnabled = plan != nil
        self.preview.isEnabled = plan != nil
        let current = self.number(self.points).map { self.scale.rating($0) }
        if let current, current.level >= 0, let next = current.nextLevelStars {
            self.progress.progress = Float(current.stars - current.currentLevelStars) / Float(next - current.currentLevelStars)
            self.boundaries.text = "\(Self.formatted(current.currentLevelStars)) – \(Self.formatted(next)) баллов"
        } else {
            self.progress.progress = current?.nextLevelStars == nil && current != nil ? 1 : 0
            self.boundaries.text = current == nil ? "Укажи уровень или текущие баллы" : (current?.level == -1 ? "Отрицательный рейтинг" : "Максимальный уровень")
        }
        self.forecast.textColor = self.palette.list.itemSecondaryTextColor
        if let plan {
            if let pending = plan.pending {
                self.forecast.text = "Будет \(Self.formatted(pending.rating.stars)) баллов  ·  Уровень \(pending.rating.level)"
            } else {
                self.forecast.text = "Чтобы запланировать начисление, укажи прибавку и срок."
            }
        } else if current == nil && (self.level.text ?? "").isEmpty && (self.points.text ?? "").isEmpty {
            self.forecast.text = "Уровень и границы определяются автоматически."
        } else {
            self.forecast.textColor = self.palette.list.itemDestructiveColor
            if current == nil {
                self.forecast.text = "Проверь баллы или укажи уровень от −1 до \(self.scale.maximumLevel)."
            } else if seconds == 0 {
                self.forecast.text = self.retainedDeadline == nil ? "Выбери срок от одной минуты." : "Начисление уже прошло. Открой рейтинг заново."
            } else {
                self.forecast.text = "Проверь баллы и прибавку. Для отмены оставь прибавку пустой."
            }
        }
    }

    @objc private func toggleWheel() {
        self.view.endEditing(true)
        self.wheel.isHidden.toggle()
        if !self.wheel.isHidden {
            self.scroll.layoutIfNeeded()
            self.scroll.scrollRectToVisible(self.wheel.convert(self.wheel.bounds, to: self.scroll), animated: true)
        }
    }

    func numberOfComponents(in pickerView: UIPickerView) -> Int { return 3 }
    func pickerView(_ pickerView: UIPickerView, numberOfRowsInComponent component: Int) -> Int { return [366, 24, 60][component] }
    func pickerView(_ pickerView: UIPickerView, titleForRow row: Int, forComponent component: Int) -> String? {
        return "\(row) " + ["дн.", "ч", "мин"][component]
    }
    func pickerView(_ pickerView: UIPickerView, didSelectRow row: Int, inComponent component: Int) {
        if pickerView.selectedRow(inComponent: 0) == 365 {
            pickerView.selectRow(0, inComponent: 1, animated: false)
            pickerView.selectRow(0, inComponent: 2, animated: false)
        }
        self.retainedDeadline = nil
        self.timer?.invalidate()
        self.updatePreview()
    }

    @objc private func showPreview() {
        self.view.endEditing(true)
        guard let plan = self.draft() else { return }
        self.lookup.set((self.accountContext.engine.data.get(TelegramEngine.EngineData.Item.Peer.Peer(id: self.peerId))
        |> deliverOnMainQueue).start(next: { [weak self] peer in
            guard let self, self.view.window != nil else { return }
            guard let peer else { self.forecast.text = "Не удалось открыть профиль."; return }
            self.push(ProfileLevelInfoScreen(context: self.accountContext, peer: peer, starRating: plan.initial, pendingStarRating: plan.pending, customTheme: self.palette))
        }))
    }

    @objc private func save() {
        self.view.endEditing(true)
        guard let plan = self.draft() else { self.updatePreview(); return }
        self.commit(plan)
    }

    @objc private func resetRating() {
        self.view.endEditing(true)
        let alert = textAlertController(context: self.accountContext, title: "Вернуть рейтинг Telegram?",
            text: "Настроенные баллы и отложенное начисление будут удалены.", actions: [
                TextAlertAction(type: .genericAction, title: "Отмена", action: {}),
                TextAlertAction(type: .destructiveAction, title: "Вернуть", action: { [weak self] in self?.commit(nil) })
            ])
        self.present(alert, in: .window(.root))
    }

    private func commit(_ plan: VisualGramRatingPlan?) {
        guard !self.saving else { return }
        let account = self.accountContext.account.peerId
        let store = VisualGramLocalAppearance.shared
        guard store.appearance(accountId: account, targetPeerId: self.peerId).ratingPlan == self.original,
              store.saveRating(accountId: account, peerId: self.peerId, plan: plan) else {
            self.forecast.textColor = self.palette.list.itemDestructiveColor
            self.forecast.text = "Не удалось сохранить. Открой рейтинг заново и проверь доступ."
            return
        }
        self.saving = true
        self.dismiss()
    }
}
