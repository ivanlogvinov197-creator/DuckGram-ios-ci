// Installed beside TelegramRootController so the tutorial follows the real Chats tab.
private final class DuckGramMenuTutorial: UIView {
    let readyAt = CACurrentMediaTime() + 3.0
    private let shade = CAShapeLayer()
    private let ring = CAShapeLayer()
    private let card = UIView()
    private let title = UILabel()
    private let instruction = UILabel()
    private let owner = UILabel()
    private let pointer = UIImageView()
    private let target = UIButton(type: .custom)
    private var dots: [UILabel] = []
    private var accent = UIColor.systemBlue
    private var accentText = UIColor.white
    private var inactive = UIColor.gray
    private var count = 0
    private var caption = ""
    var tabFrame: (() -> CGRect?)?
    var tapped: (() -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        self.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        self.accessibilityViewIsModal = true
        self.shade.fillRule = .evenOdd
        self.shade.fillColor = UIColor.black.withAlphaComponent(0.76).cgColor
        self.layer.addSublayer(self.shade)
        self.ring.fillColor = UIColor.clear.cgColor
        self.ring.lineWidth = 3.0
        self.ring.strokeColor = UIColor.white.cgColor
        self.layer.addSublayer(self.ring)
        self.card.layer.cornerRadius = 24.0
        self.card.isUserInteractionEnabled = false
        self.addSubview(self.card)
        for label in [self.title, self.instruction, self.owner] {
            label.textAlignment = .center
            label.adjustsFontSizeToFitWidth = true
            label.minimumScaleFactor = 0.7
            self.card.addSubview(label)
        }
        self.title.text = "Меню DuckGram"
        self.title.font = .systemFont(ofSize: 22, weight: .bold)
        self.instruction.numberOfLines = 3
        self.instruction.font = .systemFont(ofSize: 18, weight: .semibold)
        self.owner.font = .systemFont(ofSize: 14)
        self.owner.text = "Владелец — @litlduck"
        for i in 1...3 {
            let dot = UILabel()
            dot.text = String(i)
            dot.textAlignment = .center
            dot.font = .systemFont(ofSize: 17, weight: .bold)
            dot.clipsToBounds = true
            self.dots.append(dot)
            self.card.addSubview(dot)
        }
        if #available(iOS 13.0, *) {
            self.pointer.image = UIImage(systemName: "arrow.down", withConfiguration: UIImage.SymbolConfiguration(pointSize: 24, weight: .bold))
        }
        self.pointer.tintColor = .white
        self.pointer.contentMode = .scaleAspectFit
        self.addSubview(self.pointer)
        self.target.addTarget(self, action: #selector(self.handleTap), for: .touchUpInside)
        self.addSubview(self.target)
        self.accessibilityElements = [self.target]
    }

    required init?(coder: NSCoder) { return nil }

    func update(_ data: PresentationData) {
        let colors = data.theme.list
        self.card.backgroundColor = colors.itemBlocksBackgroundColor
        self.title.textColor = colors.itemPrimaryTextColor
        self.owner.textColor = colors.itemSecondaryTextColor
        self.accent = colors.itemCheckColors.fillColor
        self.accentText = colors.itemCheckColors.foregroundColor
        self.inactive = colors.itemPrimaryTextColor
        let name = data.strings.DialogList_Title
        self.caption = "Нажми «\(name)»\n3 раза подряд"
        self.target.accessibilityLabel = "Меню DuckGram. Нажми вкладку «\(name)» 3 раза подряд. Владелец @litlduck"
        self.showProgress(self.count)
    }

    func showProgress(_ count: Int) {
        self.count = count
        self.target.accessibilityValue = "\(count) из 3"
        self.instruction.textColor = self.inactive
        self.instruction.text = count == 3 ? "Готово! Открываем меню" : self.caption
        for (i, dot) in self.dots.enumerated() {
            dot.backgroundColor = i < count ? self.accent : self.inactive.withAlphaComponent(0.10)
            dot.textColor = i < count ? self.accentText : self.inactive
            dot.text = i < count ? "✓" : String(i + 1)
        }
    }

    @objc private func handleTap() {
        if self.count < 3 { self.tapped?() }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard let tab = self.tabFrame?(), !tab.isEmpty, self.bounds.intersects(tab) else {
            self.isUserInteractionEnabled = false
            self.alpha = 0.0
            return
        }
        self.isUserInteractionEnabled = true
        self.alpha = 1.0
        let inset = self.safeAreaInsets
        let safe = self.bounds.inset(by: inset)
        let focus = tab.insetBy(dx: min(-2.0, (tab.width - 48.0) / 2), dy: min(-2.0, (tab.height - 48.0) / 2))
        self.target.frame = focus
        let cutout = UIBezierPath(roundedRect: focus, cornerRadius: min(focus.width, focus.height) / 2)
        let path = UIBezierPath(rect: self.bounds)
        path.append(cutout)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        self.shade.frame = self.bounds
        self.shade.path = path.cgPath
        self.ring.frame = self.bounds
        self.ring.path = cutout.cgPath
        CATransaction.commit()

        let above = focus.minY - safe.minY >= safe.maxY - focus.maxY
        let room = above ? focus.minY - safe.minY : safe.maxY - focus.maxY
        let width = min(336.0, max(1.0, safe.width - 24.0))
        let height = min(192.0, max(96.0, room - 56.0))
        let x = min(max(safe.minX + 12.0, focus.midX - width / 2), safe.maxX - width - 12.0)
        let y = above ? focus.minY - 48.0 - height : focus.maxY + 48.0
        self.card.frame = CGRect(x: x, y: y, width: width, height: height)
        let scale = height / 192.0
        self.title.font = .systemFont(ofSize: 22 * scale, weight: .bold)
        self.instruction.font = .systemFont(ofSize: max(10, 18 * scale), weight: .semibold)
        self.owner.font = .systemFont(ofSize: max(9, 14 * scale))
        self.title.frame = CGRect(x: 8, y: 14 * scale, width: width - 16, height: 28 * scale)
        self.instruction.frame = CGRect(x: 10, y: 46 * scale, width: width - 20, height: 54 * scale)
        self.owner.frame = CGRect(x: 8, y: 154 * scale, width: width - 16, height: 24 * scale)
        let size = 36.0 * scale
        for (i, dot) in self.dots.enumerated() {
            dot.font = .systemFont(ofSize: max(10, 17 * scale), weight: .bold)
            dot.frame = CGRect(x: width / 2 + CGFloat(i - 1) * 52.0 - size / 2, y: 108 * scale, width: size, height: size)
            dot.layer.cornerRadius = size / 2
        }
        self.pointer.bounds = CGRect(x: 0, y: 0, width: 32, height: 32)
        self.pointer.center = CGPoint(x: focus.midX, y: above ? focus.minY - 24.0 : focus.maxY + 24.0)
        self.pointer.transform = above ? .identity : CGAffineTransform(rotationAngle: .pi)
        if !UIAccessibility.isReduceMotionEnabled && self.pointer.layer.animation(forKey: "point") == nil {
            let bounce = CABasicAnimation(keyPath: "position.y")
            bounce.fromValue = -4.0
            bounce.toValue = 4.0
            bounce.isAdditive = true
            bounce.duration = 0.5
            bounce.autoreverses = true
            bounce.repeatCount = .infinity
            self.pointer.layer.add(bounce, forKey: "point")
        }
    }
}

private extension TelegramRootController {
    func presentDuckGramMenuTip() {
        guard !UserDefaults.standard.bool(forKey: Self.duckGramMenuTipSeenKey),
              let tabs = self.rootTabController, self.topViewController === tabs,
              let chats = self.chatListController, UIApplication.shared.applicationState == .active else { return }
        guard self.presentedViewController == nil, let host = tabs.viewIfLoaded, host.window != nil,
              let frame = tabs.frameForControllerTab(controller: chats), !frame.isEmpty, host.bounds.intersects(frame) else {
            if !self.duckGramRetryPending {
                self.duckGramRetryPending = true
                Queue.mainQueue().after(0.4) { [weak self] in
                    self?.duckGramRetryPending = false
                    self?.presentDuckGramMenuTip()
                }
            }
            return
        }
        if let guide = self.duckGramMenuTip, guide.superview === host {
            host.bringSubviewToFront(guide)
            if !self.duckGramOpeningMenu && self.visualGramChatsTaps.count == 0 { guide.showProgress(0) }
            guide.update(self.presentationData)
            guide.setNeedsLayout()
            return
        }
        self.duckGramMenuTip?.removeFromSuperview()
        self.visualGramChatsTaps.reset()
        let guide = DuckGramMenuTutorial(frame: host.bounds)
        guide.tabFrame = { [weak self] in
            guard let self, let chats = self.chatListController else { return nil }
            return self.rootTabController?.frameForControllerTab(controller: chats)
        }
        // Use the very same handler as the tab, without triggering scroll-to-top on taps 1 and 2.
        guide.tapped = { [weak self] in _ = self?.chatListController?.tabBarItemTapAction?() }
        guide.update(self.presentationData)
        self.duckGramMenuTip = guide
        host.addSubview(guide)
        guide.layoutIfNeeded()
        UIAccessibility.post(notification: .screenChanged, argument: guide.accessibilityElements?.first)
    }

    func duckGramChatsTapped() -> Bool {
        let guide = self.duckGramMenuTip
        guard !self.duckGramOpeningMenu else { return true }
        let accessible = guide != nil && (UIAccessibility.isVoiceOverRunning || UIAccessibility.isSwitchControlRunning)
        let now = ProcessInfo.processInfo.systemUptime
        let complete = self.visualGramChatsTaps.tap(now: now, accessible: accessible)
        let progress = complete ? 3 : self.visualGramChatsTaps.count
        guide?.showProgress(progress)
        if let guide {
            UISelectionFeedbackGenerator().selectionChanged()
            if accessible { UIAccessibility.post(notification: .announcement, argument: "\(progress) из 3") }
            if !accessible && !complete {
                Queue.mainQueue().after(1.05) { [weak self, weak guide] in
                    guard let self, let guide, self.duckGramMenuTip === guide,
                          self.visualGramChatsTaps.expire(lastTap: now) else { return }
                    guide.showProgress(0)
                }
            }
        }
        guard complete else { return guide != nil }
        self.duckGramOpeningMenu = true
        let open = { [weak self] in
            guard let self else { return }
            self.duckGramOpeningMenu = false
            guard let tabs = self.rootTabController, self.topViewController === tabs,
                  UIApplication.shared.applicationState == .active, self.presentedViewController == nil else {
                self.duckGramMenuTip?.showProgress(0)
                return
            }
            let menu = visualGramAppearanceController(context: self.context, onOpen: { [weak self] in
                UserDefaults.standard.set(true, forKey: Self.duckGramMenuTipSeenKey)
                self?.duckGramTutorialDisposable?.dispose()
                self?.duckGramMenuTip?.removeFromSuperview()
                self?.duckGramMenuTip = nil
            })
            self.pushViewController(menu)
        }
        if let guide, guide.readyAt > CACurrentMediaTime() {
            Queue.mainQueue().after(max(0, guide.readyAt - CACurrentMediaTime())) { open() }
        } else {
            open()
        }
        return true
    }
}
