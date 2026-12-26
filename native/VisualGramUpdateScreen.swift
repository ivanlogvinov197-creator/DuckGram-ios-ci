import Foundation
import TelegramCore
import TelegramPresentationData
import UIKit

/// One update decision per installation, irrespective of how many Telegram
/// accounts are currently signed in. The application owns one foreground scene.
final class DuckGramUpdateCoordinator {
    static let shared = DuckGramUpdateCoordinator()

    private let installed = DuckGramInstalledVersion(
        info: Bundle.main.infoDictionary ?? [:],
        os: ProcessInfo.processInfo.operatingSystemVersion
    )
    private static let postponementKey = "DuckGram.update.postponed.v1"
    private var state: DuckGramUpdateState
    private var observers: [NSObjectProtocol] = []
    private var timer: Timer?
    private weak var host: UIWindow?
    private var overlay: UIWindow?
    private var presentation: PresentationData?
    // Link lifetimes and reminders continue while an iPhone is asleep.
    private var now: TimeInterval { Date().timeIntervalSince1970 }

    private init() {
        let reminder = UserDefaults.standard.dictionary(forKey: Self.postponementKey)
        self.state = DuckGramUpdateState(postponedBuild: reminder?["build"] as? Int, postponedAt: reminder?["at"] as? Double)
    }

    func attach(to window: UIWindow?, presentation: PresentationData) {
        guard let window, self.installed != nil else { return }
        if self.host !== window {
            self.removeOverlay()
            self.host = window
        }
        self.presentation = presentation
        if self.timer == nil {
            let center = NotificationCenter.default
            self.observers.append(center.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
                self?.check(.foreground)
            })
            self.observers.append(center.addObserver(forName: VisualGramActivation.changed, object: nil, queue: .main) { [weak self] _ in
                self?.check(.backgroundCheck)
            })
            let timer = Timer(timeInterval: 30, repeats: true) { [weak self] _ in self?.check(.backgroundCheck) }
            timer.tolerance = 4
            RunLoop.main.add(timer, forMode: .common)
            self.timer = timer
        }
        self.check(.backgroundCheck)
    }

    func updateTheme(_ presentation: PresentationData) {
        self.presentation = presentation
        (self.overlay?.rootViewController as? DuckGramUpdateScreen)?.applyTheme(presentation)
    }

    private func check(_ trigger: DuckGramUpdateState.Trigger) {
        guard let installed = self.installed, UIApplication.shared.applicationState == .active else { return }
        self.state.expire(now: self.now)
        let activation = VisualGramActivation.shared
        guard activation.registeredForUpdateChecks, self.state.begin(now: self.now, trigger: trigger) else {
            self.render()
            return
        }
        self.render()
        activation.checkIOSUpdate(body: installed.body) { [weak self] result in
            guard let self else { return }
            do {
                let release = try DuckGramUpdate.decode(result.get(), installed: installed.build)
                self.state.receive(release, now: self.now)
            } catch {
                self.state.failure(now: self.now)
            }
            self.render()
        }
    }

    private func render() {
        guard let offer = self.state.offer, let host = self.host, let presentation = self.presentation else {
            self.removeOverlay()
            return
        }
        guard UIApplication.shared.applicationState == .active, let scene = host.windowScene else { return }
        if let screen = self.overlay?.rootViewController as? DuckGramUpdateScreen, screen.offer.build == offer.build,
           screen.offer.notes == offer.notes, screen.offer.required == offer.required, screen.offer.bot == offer.bot {
            screen.offer = offer
            screen.updateStatus(checking: self.state.checking, failed: self.state.failed)
            return
        }
        self.removeOverlay()
        let screen = DuckGramUpdateScreen(offer: offer, presentation: presentation)
        screen.postpone = { [weak self] in
            guard let self else { return }
            guard let current = self.state.offer, !current.required else { return }
            let now = self.now
            UserDefaults.standard.set(["build": current.build, "at": now] as [String: Any], forKey: Self.postponementKey)
            self.state.postpone(now: now)
            self.render()
        }
        screen.retry = { [weak self] in self?.check(.retry) }
        screen.openLink = { [weak self, weak screen] url in
            guard let self, let screen, self.overlay?.rootViewController === screen else { return }
            self.state.expire(now: self.now)
            guard let current = self.state.offer, current == screen.offer else {
                self.check(.retry)
                return
            }
            // Hand off to the system browser, not Telegram's embedded web view.
            UIApplication.shared.open(url, options: [:]) { [weak screen] opened in
                if !opened { screen?.showLinkError() }
            }
        }
        let overlay = UIWindow(windowScene: scene)
        overlay.windowLevel = UIWindow.Level(rawValue: UIWindow.Level.alert.rawValue + 1)
        overlay.rootViewController = screen
        host.endEditing(true)
        self.overlay = overlay
        overlay.makeKeyAndVisible()
        screen.updateStatus(checking: self.state.checking, failed: self.state.failed)
    }

    private func removeOverlay() {
        guard let overlay = self.overlay else { return }
        let shouldRestoreKey = overlay.isKeyWindow
        overlay.isHidden = true
        overlay.rootViewController = nil
        self.overlay = nil
        if shouldRestoreKey, let host = self.host, !host.isHidden { host.makeKey() }
    }
}

private final class DuckGramUpdateScreen: UIViewController {
    var offer: DuckGramUpdate
    var postpone: (() -> Void)?
    var retry: (() -> Void)?
    var openLink: ((URL) -> Void)?

    private var presentation: PresentationData
    private let scroll = UIScrollView()
    private let content = UIStackView()
    private let heading = UILabel()
    private let descriptionLabel = UILabel()
    private let notesTitle = UILabel()
    private let notesLabel = UILabel()
    private let badge = UILabel()
    private let logo = UIImageView()
    private let card = UIStackView()
    private let download = UIButton(type: .system)
    private let channel = UIButton(type: .system)
    private let bot = UIButton(type: .system)
    private let close = UIButton(type: .system)
    private let status = UILabel()
    private let retryButton = UIButton(type: .system)
    private let actions = UIStackView()
    private let spacer = UIView()
    private let statusStack = UIStackView()

    init(offer: DuckGramUpdate, presentation: PresentationData) {
        self.offer = offer
        self.presentation = presentation
        super.init(nibName: nil, bundle: nil)
        self.isModalInPresentation = offer.required
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var preferredStatusBarStyle: UIStatusBarStyle {
        self.presentation.theme.overallDarkAppearance ? .lightContent : .darkContent
    }

    private func label(_ label: UILabel, _ text: String, style: UIFont.TextStyle, size: CGFloat, weight: UIFont.Weight, centered: Bool = true) {
        label.text = text
        label.textAlignment = centered ? .center : .natural
        label.font = UIFontMetrics(forTextStyle: style).scaledFont(for: .systemFont(ofSize: size, weight: weight))
        label.adjustsFontForContentSizeCategory = true
        label.numberOfLines = 0
        label.setContentCompressionResistancePriority(.required, for: .vertical)
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        self.view.accessibilityViewIsModal = true
        self.scroll.showsVerticalScrollIndicator = false
        self.scroll.contentInsetAdjustmentBehavior = .never
        self.scroll.translatesAutoresizingMaskIntoConstraints = false
        self.view.addSubview(self.scroll)
        self.content.axis = .vertical
        self.content.alignment = .fill
        self.content.translatesAutoresizingMaskIntoConstraints = false
        self.scroll.addSubview(self.content)
        let safe = self.view.safeAreaLayoutGuide
        let frame = self.scroll.frameLayoutGuide
        let bounds = self.scroll.contentLayoutGuide
        let fullWidth = self.content.widthAnchor.constraint(equalTo: frame.widthAnchor, constant: -40)
        fullWidth.priority = .defaultHigh
        let fit = self.content.heightAnchor.constraint(equalTo: frame.heightAnchor, constant: -24)
        fit.priority = .defaultLow
        NSLayoutConstraint.activate([
            self.scroll.leadingAnchor.constraint(equalTo: safe.leadingAnchor),
            self.scroll.trailingAnchor.constraint(equalTo: safe.trailingAnchor),
            self.scroll.topAnchor.constraint(equalTo: safe.topAnchor),
            self.scroll.bottomAnchor.constraint(equalTo: safe.bottomAnchor),
            bounds.widthAnchor.constraint(equalTo: frame.widthAnchor),
            self.content.centerXAnchor.constraint(equalTo: bounds.centerXAnchor),
            self.content.topAnchor.constraint(equalTo: bounds.topAnchor, constant: 8),
            self.content.bottomAnchor.constraint(equalTo: bounds.bottomAnchor, constant: -16),
            self.content.widthAnchor.constraint(lessThanOrEqualToConstant: 440),
            self.content.widthAnchor.constraint(lessThanOrEqualTo: frame.widthAnchor, constant: -40),
            self.content.heightAnchor.constraint(greaterThanOrEqualTo: frame.heightAnchor, constant: -24),
            fullWidth, fit
        ])

        let top = UIView()
        self.content.addArrangedSubview(top)
        top.heightAnchor.constraint(greaterThanOrEqualToConstant: 48).isActive = true
        if !self.offer.required {
            self.close.accessibilityLabel = "Напомнить позже"
            self.close.addTarget(self, action: #selector(self.dismissOffer), for: .touchUpInside)
            self.close.translatesAutoresizingMaskIntoConstraints = false
            top.addSubview(self.close)
            NSLayoutConstraint.activate([
                self.close.widthAnchor.constraint(equalToConstant: 44),
                self.close.heightAnchor.constraint(equalToConstant: 44),
                self.close.trailingAnchor.constraint(equalTo: top.trailingAnchor),
                self.close.topAnchor.constraint(equalTo: top.topAnchor)
            ])
        }

        self.logo.image = UIImage(named: "DuckGramUpdate") ?? UIImage(systemName: "arrow.down.circle.fill")
        self.logo.contentMode = .scaleAspectFill
        self.logo.clipsToBounds = true
        self.logo.layer.cornerCurve = .continuous
        self.logo.layer.cornerRadius = 25
        self.logo.isAccessibilityElement = false
        self.logo.translatesAutoresizingMaskIntoConstraints = false
        let iconBox = UIView()
        iconBox.addSubview(self.logo)
        NSLayoutConstraint.activate([
            self.logo.centerXAnchor.constraint(equalTo: iconBox.centerXAnchor),
            self.logo.topAnchor.constraint(equalTo: iconBox.topAnchor),
            self.logo.bottomAnchor.constraint(equalTo: iconBox.bottomAnchor),
            self.logo.widthAnchor.constraint(equalToConstant: 106),
            self.logo.heightAnchor.constraint(equalToConstant: 106)
        ])
        self.content.addArrangedSubview(iconBox)
        self.content.setCustomSpacing(20, after: iconBox)

        self.label(self.heading, self.offer.required ? "Обновите DuckGram" : "Доступно обновление", style: .title1, size: 28, weight: .bold)
        self.heading.accessibilityTraits = .header
        self.content.addArrangedSubview(self.heading)
        self.content.setCustomSpacing(8, after: self.heading)
        self.label(self.descriptionLabel, self.offer.required ? "Для продолжения установите новую версию приложения." : "Новая версия DuckGram уже готова к установке.", style: .body, size: 16, weight: .regular)
        self.content.addArrangedSubview(self.descriptionLabel)
        self.content.setCustomSpacing(28, after: self.descriptionLabel)

        self.card.axis = .vertical
        self.card.spacing = 12
        self.card.isLayoutMarginsRelativeArrangement = true
        self.card.directionalLayoutMargins = .init(top: 17, leading: 18, bottom: 18, trailing: 18)
        self.card.layer.cornerCurve = .continuous
        self.card.layer.cornerRadius = 21
        self.label(self.notesTitle, "Что нового", style: .headline, size: 17, weight: .semibold, centered: false)
        self.notesTitle.accessibilityTraits = .header
        self.label(self.badge, "Сборка \(self.offer.build)", style: .subheadline, size: 14, weight: .medium)
        let row = UIStackView(arrangedSubviews: [self.notesTitle, self.badge])
        row.axis = .horizontal
        row.alignment = .center
        row.spacing = 8
        self.badge.setContentHuggingPriority(.required, for: .horizontal)
        self.card.addArrangedSubview(row)
        self.label(self.notesLabel, self.offer.notes.isEmpty ? "Подробности обновления — в нашем канале." : self.offer.notes, style: .body, size: 16, weight: .regular, centered: false)
        self.card.addArrangedSubview(self.notesLabel)
        self.content.addArrangedSubview(self.card)
        self.content.addArrangedSubview(self.spacer)
        self.spacer.heightAnchor.constraint(greaterThanOrEqualToConstant: 20).isActive = true
        top.heightAnchor.constraint(equalTo: self.spacer.heightAnchor, multiplier: 0.55, constant: 38).isActive = true

        self.statusStack.axis = .vertical
        self.statusStack.spacing = 2
        self.label(self.status, "", style: .footnote, size: 14, weight: .regular)
        self.status.setContentCompressionResistancePriority(.defaultHigh, for: .vertical)
        self.statusStack.addArrangedSubview(self.status)
        self.statusStack.addArrangedSubview(self.retryButton)
        self.statusStack.isHidden = true
        self.content.addArrangedSubview(self.statusStack)

        self.actions.axis = .vertical
        self.actions.spacing = 10
        self.content.addArrangedSubview(self.actions)
        for button in [self.download, self.channel, self.bot] {
            self.actions.addArrangedSubview(button)
            let height = button.heightAnchor.constraint(greaterThanOrEqualToConstant: button === self.bot ? 44 : 54)
            height.priority = .defaultHigh
            height.isActive = true
        }
        self.bot.isHidden = self.offer.bot == nil
        self.download.addTarget(self, action: #selector(self.install), for: .touchUpInside)
        self.channel.addTarget(self, action: #selector(self.visitChannel), for: .touchUpInside)
        self.bot.addTarget(self, action: #selector(self.visitBot), for: .touchUpInside)
        self.retryButton.addTarget(self, action: #selector(self.checkAgain), for: .touchUpInside)
        self.applyTheme(self.presentation)
    }

    func applyTheme(_ data: PresentationData) {
        self.presentation = data
        guard self.isViewLoaded else { return }
        self.view.overrideUserInterfaceStyle = data.theme.overallDarkAppearance ? .dark : .light
        let palette = data.theme.list
        self.view.backgroundColor = palette.blocksBackgroundColor
        self.view.tintColor = palette.itemAccentColor
        self.card.backgroundColor = palette.itemBlocksBackgroundColor
        self.heading.textColor = palette.itemPrimaryTextColor
        self.notesTitle.textColor = palette.itemPrimaryTextColor
        self.notesLabel.textColor = palette.itemPrimaryTextColor
        self.badge.textColor = palette.itemAccentColor
        self.descriptionLabel.textColor = palette.itemSecondaryTextColor
        self.status.textColor = palette.itemSecondaryTextColor
        self.setNeedsStatusBarAppearanceUpdate()

        var primary = UIButton.Configuration.filled()
        primary.cornerStyle = .capsule
        primary.title = "Обновить приложение"
        primary.titleAlignment = .center
        primary.baseBackgroundColor = palette.itemCheckColors.fillColor
        primary.baseForegroundColor = palette.itemCheckColors.foregroundColor
        primary.image = UIImage(systemName: "arrow.down.circle.fill")
        primary.imagePadding = 8
        primary.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
            var outgoing = incoming
            outgoing.font = UIFont.preferredFont(forTextStyle: .headline)
            return outgoing
        }
        self.download.configuration = primary
        var secondary = UIButton.Configuration.tinted()
        secondary.cornerStyle = .capsule
        secondary.baseForegroundColor = palette.itemAccentColor
        secondary.image = UIImage(systemName: "paperplane.fill")
        secondary.imagePadding = 8
        secondary.title = "Перейти в канал"
        secondary.titleAlignment = .center
        self.channel.configuration = secondary
        var link = UIButton.Configuration.plain()
        link.baseForegroundColor = palette.itemAccentColor
        link.titleAlignment = .center
        link.title = "Покупали установку? Обновить через бота"
        link.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
            var outgoing = incoming
            outgoing.font = UIFont.preferredFont(forTextStyle: .footnote)
            return outgoing
        }
        self.bot.configuration = link
        link.title = "Проверить снова"
        self.retryButton.configuration = link
        var cancel = UIButton.Configuration.plain()
        cancel.image = UIImage(systemName: "xmark.circle.fill", withConfiguration: UIImage.SymbolConfiguration(pointSize: 27))
        cancel.baseForegroundColor = palette.itemSecondaryTextColor
        self.close.configuration = cancel
        for button in [self.download, self.channel, self.bot, self.retryButton] {
            button.titleLabel?.numberOfLines = 0
            button.titleLabel?.lineBreakMode = .byWordWrapping
            button.titleLabel?.textAlignment = .center
        }
    }

    func showLinkError() {
        self.status.text = "Не удалось открыть ссылку. Проверьте обновление ещё раз."
        self.statusStack.isHidden = false
        UIAccessibility.post(notification: .announcement, argument: self.status.text)
    }

    func updateStatus(checking: Bool, failed: Bool) {
        guard self.isViewLoaded else { return }
        self.retryButton.isEnabled = !checking
        if failed {
            self.status.text = checking ? "Проверяем обновление…" : "Сервер временно недоступен. Можно повторить проверку."
            self.statusStack.isHidden = false
        } else if !checking {
            self.statusStack.isHidden = true
        }
    }

    override func accessibilityPerformEscape() -> Bool {
        guard !self.offer.required else { return false }
        self.dismissOffer()
        return true
    }

    @objc private func dismissOffer() { self.postpone?() }
    @objc private func install() { self.openLink?(self.offer.url) }
    @objc private func visitChannel() { self.openLink?(self.offer.channel) }
    @objc private func visitBot() { if let bot = self.offer.bot { self.openLink?(bot) } }
    @objc private func checkAgain() { self.retry?() }
}
