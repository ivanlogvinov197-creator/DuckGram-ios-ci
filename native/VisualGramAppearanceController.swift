import Foundation
import UIKit
import Display
import SwiftSignalKit
import TelegramCore
import TelegramPresentationData
import PresentationDataUtils
import ItemListUI
import ItemListPeerItem
import AccountContext
import GiftOptionsScreen
import GiftViewScreen
import GiftCraftScreen
import EntityKeyboard
import EmojiStatusSelectionComponent
import ChatScheduleTimeController
import ConfettiEffect
import PeerNameColorScreen
import BusinessHoursSetupScreen
import BusinessLocationSetupScreen

private enum VisualGramGuide {
    static let topics: [(title: String, text: String)] = [
        ("Начало работы и выбор профиля", """
        Как открыть меню
        Три раза подряд нажми на вкладку «Чаты». Выбери «Мой профиль», «Подарки и NFT», «Деньги» или «Каналы». Руководство и сброс оформления находятся в разделе DuckGram.

        «Каналы»
        Выбери канал из списка чатов или укажи @юзернейм, ссылку или ID. В карточке канала можно настроить подписчиков, бусты, публикации и оформление, а также добавить канал в профиль.

        DuckGram → Активация
        Проверь срок доступа или введи код. Пока доступ не куплен, кнопки пробного дня и покупки находятся внизу меню.

        DuckGram → Синхронизация
        Каждый аккаунт хранит своё оформление отдельно. Баланс и история остаются в личной резервной копии.

        Мой профиль → Другие профили
        Введи @юзернейм или ID. Изменения применяются только внутри открытого профиля. Вернись назад для работы со своим аккаунтом.
        """),
        ("Добавление и отправка подарков", """
        Подарки и NFT → Добавить себе или Отправить подарок
        Выбери обычный подарок, NFT по ссылке или создание NFT. Заполни «От кого» и «Кому». Для себя можно указать «Я». При добавлении без отправителя оставь поле пустым.

        Для обычных подарков можно указать количество и интервал между ними до секунды. Для NFT можно указать адрес TON или домен .ton. Для NFT по ссылке вставь до 100 ссылок через пробел или с новой строки. При создании NFT выбери подарок в каталоге и настрой модель, фон и узор. Пустой номер выбирается случайно при каждой отправке.

        «Дата» задаёт точное время. «Отправить через» отсчитывает интервал с момента нажатия. После отправки форма остаётся заполненной. Чтобы начать заново, нажми «Очистить».
        """),
        ("NFT и копирование подарков", """
        «NFT по ссылке»
        Вставь ссылки или slug вида PlushPepe-1. Если хотя бы одна ссылка не загрузится, весь набор останется без изменений.

        «Скопировать коллекцию»
        Введи @юзернейм владельца публичной коллекции, нажми «Загрузить», дождись количества найденных подарков и подтверди «Добавить». Копируются доступные публичные обычные и NFT-подарки в выбранный визуальный профиль. Текущие подарки сохраняются, уже скопированные экземпляры пропускаются. Номер, юзернеймы, имя, фото и баланс владельца не копируются. Отмена загрузки ничего не добавляет. После копирования открой «История операций», нажми на запись «Копирование коллекции» и выбери «Отменить копирование».

        Для загрузки NFT и коллекций нужен интернет. Скрытые подарки чужого профиля недоступны. Копирование коллекции не создаёт сообщения о покупке или передаче подарков и не является настоящим переходом владения.
        """),
        ("Отправка и отложенные подарки", """
        «Отправить подарок»
        Введи получателя и при необходимости измени отправителя. Проверь подарок, подпись и время. Повторное нажатие после сохранения создаёт новую отправку.

        Дата и время
        Будущая дата в форме создаёт отложенное действие. Прошедшая дата используется как дата немедленной записи. Перед подтверждением проверь выбранный профиль, получателя и время.

        «История операций» → «Отложено»
        У отложенной строки можно изменить отправителя или получателя, подпись и будущую дату через смахивание вправо → «Изменить». Смахивание влево → «Удалить» отменяет запись в очереди. Удалённый из очереди подарок не будет доставлен.

        Приложение не обещает доставку при полностью закрытом клиенте: просроченные действия обрабатываются после его запуска. Эти действия относятся к демонстрационным подаркам, а не к серверной отправке Telegram.
        """),
        ("Мои подарки, история и редакторы", """
        «Мои подарки»
        Показывает полученные подарки выбранного профиля. Нажатие открывает подарок. Смахивание вправо → «Изменить» открывает отправителя, подпись, дату и время. Смахивание влево → «Удалить» убирает подарок после подтверждения. Для порядка удерживай и перетаскивай значок с полосками справа в строке. Нажми «Выбрать», чтобы переместить или удалить сразу несколько подарков. Свои NFT можно передать одному получателю за звёзды с демобаланса. Чтобы остановить серию, открой её в истории.

        «Мои подарки» → «Telegram»
        Здесь показаны твои подарки из профиля Telegram. Нажми на подарок или выбери сразу несколько. Скрытие меняет только твой вид профиля в DuckGram. При передаче получатель получает копию в DuckGram. Оригиналы остаются у тебя. Чтобы вернуть подарок, открой «Скрытые» и выбери «Вернуть».

        Управление в профиле
        В меню самого подарка доступны подходящие для него действия: показать или скрыть в профиле, закрепить, передать и другие. Состав зависит от типа и состояния подарка. Улучшение доступно только подходящим обычным подаркам; управление коллекциями и оформление NFT — коллекционным подаркам. Если действие требует звёзды, сначала проверь визуальный баланс.

        «История операций»
        Нажатие открывает участников, дату, использованные подарки и результат операции. Смахивание вправо редактирует доступные поля. Смахивание влево → «Отменить операцию» отменяет связанное действие с восстановлением его подарков и списаний. Если после него были другие действия с тем же подарком, сначала отмени их. У старых записей может не быть данных для безопасной отмены.

        Важно различать
        Удаление подарка из «Мои подарки» и отмена действия в «История операций» выполняют разные задачи. Перед подтверждением прочитай текст окна.
        """),
        ("Все кнопки раздела «Профиль»", """
        «Telegram Premium» — включает или выключает визуальное оформление Premium выбранного профиля. Настоящую подписку не оформляет.

        «Галочка Telegram» — управляет визуальной галочкой.

        «Верификация» — настройка дополнительного значка: доступные варианты и источник выбираются в открывшемся окне. Можно выключить его.

        «Добавить NFT-юзернейм» — добавляет визуальную запись юзернейма с ценой и датой. Не регистрирует и не передаёт настоящий юзернейм. «Юзернеймы» открывает список для изменения, удаления и порядка.

        «Скопировать юзернеймы» — загружает публичные активные юзернеймы указанного пользователя в выбранный визуальный профиль. Совпадения пропускаются. Цены и даты покупки Telegram не сообщает, дату добавления можно изменить через список юзернеймов.

        «Номер профиля» — настройка отображаемого номера. Для коллекционного +888 можно задать цену и дату. Пустое поле убирает настройку. Номер для входа в Telegram не меняется.

        «Уровень» → укажи текущие баллы или нажми на номер уровня. Границы заполнятся автоматически. Для начисления укажи, сколько баллов добавить и через какое время. «Как в профиле» открывает предпросмотр, «Вернуть рейтинг Telegram» отменяет начисление и убирает оформление.

        «Цвета и фон профиля» — оформление выбранного профиля. «Часы работы» — расписание. «Адрес» — отображаемое местоположение.

        «Назад» возвращает в главное меню визуала; системная стрелка возвращает с открытой формы. Изменения формы подтверждаются кнопкой «Сохранить», а «Отмена» закрывает её без применения.
        """),
        ("Балансы звёзд и GRAM", """
        «Баланс звёзд»
        Введи целое число от нуля. Изменение суммы записывается как пополнение или списание. Пустое поле возвращает отображение настоящего баланса.

        «Добавить операцию»
        Укажи сумму со знаком, например +100 или -25, и дату. Эта кнопка меняет и визуальный баланс звёзд, и его историю; отрицательная сумма не должна увести баланс ниже нуля.

        «Мои операции звёзд» / «Мои операции GRAM»
        Списки истории соответствующего баланса. Нажатие или смахивание вправо → «Изменить» открывает сумму, комментарий и дату. Знак суммы сохраняется. Для порядка перетаскивай полоски справа. Удаление записи скрывает её из истории, но не возвращает и не списывает сумму на балансе.

        «Баланс GRAM»
        Можно указать дробное число с точкой или запятой, до девяти знаков после разделителя. Изменение создаёт запись в истории GRAM. Пустое поле убирает заданный баланс.

        Визуальные балансы не пополняют настоящий кошелёк, не оплачивают реальные покупки Telegram и не дают средства для вывода.
        """),
        ("Карточка GRAM и меню «Деньги»", """
        Наклейки и фон
        Открой «Деньги» в настройках Telegram и выбери NFT под карточкой. Перетащи подарок на карточку или открой его и нажми кнопку добавления на карточку. Там же можно применить или убрать цвета подарка. Изменения сохраняются автоматически.

        «Деньги»
        В «Деньги» → GRAM → «Адрес TON» можно задать адрес кошелька без домена .ton. Его покажут карточка и QR-код. Чтобы вернуть исходный адрес, очисти поле. Никому не передавай секретные слова кошелька. Кнопка «Купить» на этом QR-экране отключена.

        «Отправить»
        Открывает выбор получателя. Можно выбрать человека, вставить адрес или использовать QR-сканер. Введи сумму, при необходимости комментарий и подтверди. Сканеру нужен доступ к камере. Перевод использует визуальный баланс, а не блокчейн.

        Операции
        Нажми строку операции для подробностей. Смахивание влево или вправо в просмотре переключает операции. Сведения об адресе и комиссии относятся к отображаемой операции. Это не подтверждение настоящего перевода.
        """),
        ("Очистка и частые вопросы", """
        «Очистить всё оформление»
        Красная кнопка в главном меню сбрасывает подарки, балансы, историю и настройки выбранного профиля; его отложенные подарки отменяются. Перед очисткой появляется отдельный вопрос. Проверь название профиля в нём. Настоящие данные Telegram не удаляются.

        Подарок не появился
        Проверь «От кого», «Кому» и дату. Открой «История операций» и посмотри отложенные записи. Если подарок скрыт, проверь его показ в профиле.

        Не находится человек или NFT
        Проверь @юзернейм, ссылку и интернет. Для неизвестного ID сначала открой чат с человеком. Скрытую коллекцию чужого профиля загрузить нельзя. При ошибке загрузки набора NFT или коллекции частичное добавление не выполняется.

        Другой человек не видит подарок
        Визуальные изменения отображаются только в этом клиенте. Для настоящего подарка нужна обычная покупка или передача через Telegram.

        Доступ закончился
        Открой «Активация» и проверь соединение или введи код. Сохранённое оформление остаётся на устройстве.
        """)
    ]
}

private struct VisualGramAppearanceEntry: ItemListNodeEntry {
    enum Kind: Equatable { case toggle(Bool), button(String), destructive, info, profile(EnginePeer) }
    let stableId: Int32
    let section: ItemListSectionId
    let title: String
    let kind: Kind
    let theme: PresentationTheme

    static func ==(lhs: Self, rhs: Self) -> Bool {
        return lhs.stableId == rhs.stableId && lhs.section == rhs.section && lhs.title == rhs.title && lhs.kind == rhs.kind && lhs.theme === rhs.theme
    }

    static func <(lhs: Self, rhs: Self) -> Bool {
        func rank(_ id: Int32) -> Int32 {
            switch id {
            case 27: return 25
            case 38: return 34
            case 904: return 909
            case 9914: return 9918
            case 1000: return 9999
            case 9918: return 9911
            default: return id
            }
        }
        return lhs.section == rhs.section ? rank(lhs.stableId) < rank(rhs.stableId) : lhs.section < rhs.section
    }

    private var menuIcon: UIImage? {
        let symbol: String
        let color: UIColor
        switch self.stableId {
        case 900: (symbol, color) = ("person.fill", .systemBlue)
        case 901, 27, 810, 820: (symbol, color) = ("gift.fill", .systemPink)
        case 902: (symbol, color) = ("creditcard.fill", .systemGreen)
        case 907: (symbol, color) = ("megaphone.fill", .systemPurple)
        case 9910: (symbol, color) = ("gear", .systemGray)
        case 20, 10: (symbol, color) = ("plus", .systemGreen)
        case 22: (symbol, color) = ("paperplane.fill", .systemBlue)
        case 25, 17: (symbol, color) = ("doc.on.doc.fill", .systemPurple)
        case 26, 34, 35, 15: (symbol, color) = ("clock.fill", .systemOrange)
        case 811, 821: (symbol, color) = ("link", .systemBlue)
        case 812, 822, 908: (symbol, color) = ("sparkles", .systemPurple)
        case 1, 30, 801: (symbol, color) = ("star.fill", .systemOrange)
        case 2, 3: (symbol, color) = ("checkmark.seal.fill", .systemBlue)
        case 4, 5: (symbol, color) = ("face.smiling", .systemOrange)
        case 18: (symbol, color) = ("message.fill", .systemPink)
        case 9919: (symbol, color) = ("questionmark.circle.fill", .systemTeal)
        case 11: (symbol, color) = ("phone.fill", .systemGreen)
        case 12: (symbol, color) = ("chart.bar.fill", .systemOrange)
        case 804, 13: (symbol, color) = ("at", .systemBlue)
        case 803, 14: (symbol, color) = ("paintbrush.fill", .systemPurple)
        case 7: (symbol, color) = ("person.2.fill", .systemBlue)
        case 16: (symbol, color) = ("mappin", .systemRed)
        case 9911: (symbol, color) = ("eye.slash.fill", .systemPurple)
        case 9917, 9914: (symbol, color) = ("arrow.triangle.2.circlepath", .systemGreen)
        case 905: (symbol, color) = ("book.fill", .systemBlue)
        case 1000, 9918: (symbol, color) = ("key.fill", .systemOrange)
        case 32, 802: (symbol, color) = ("diamond.fill", .systemTeal)
        case 36: (symbol, color) = ("eye.fill", .systemGreen)
        case 33: (symbol, color) = ("wallet.pass.fill", .systemBlue)
        case 37: (symbol, color) = ("chart.bar.fill", .systemPurple)
        case 38: (symbol, color) = ("plus.circle.fill", .systemGreen)
        case 28: (symbol, color) = ("pin.slash.fill", .systemGray)
        case 31, 9912: (symbol, color) = ("plus.circle.fill", .systemGreen)
        default: (symbol, color) = ("circle.fill", .systemBlue)
        }
        return duckGramMenuIcon(symbol, color)
    }

    func item(presentationData: ItemListPresentationData, arguments: Any) -> ListViewItem {
        let actions = arguments as! VisualGramAppearanceActions
        switch self.kind {
        case let .profile(peer):
            let data = actions.context.sharedContext.currentPresentationData.with { $0 }
            return ItemListPeerItem(presentationData: presentationData, systemStyle: .glass,
                dateTimeFormat: data.dateTimeFormat, nameDisplayOrder: data.nameDisplayOrder,
                context: actions.context, peer: peer, presence: nil, text: .text(self.title, .secondary),
                label: .none, editing: ItemListPeerItemEditing(editable: false, editing: false, revealed: nil),
                switchValue: nil, enabled: true, selectable: true, sectionId: self.section, action: {
                    DispatchQueue.main.async { [weak actions] in
                        guard let actions, let source = actions.controller else { return }
                        actions.context.sharedContext.pushPeerInfoController(context: actions.context, peer: peer,
                            mode: peer.id == actions.context.account.peerId ? .myProfile : .generic, source: source, push: { [weak source] in source?.push($0) })
                    }
                }, setPeerIdWithRevealedOptions: { _, _ in }, removePeer: { _ in })
        case let .toggle(value):
            return ItemListSwitchItem(presentationData: presentationData, icon: self.menuIcon, title: self.title, value: value, sectionId: self.section, style: .blocks, updated: { actions.toggle(self.stableId, value: $0) })
        case let .button(label):
            return ItemListDisclosureItem(presentationData: presentationData, icon: self.menuIcon, title: self.title, label: label, sectionId: self.section, style: .blocks, action: { actions.open(self.stableId) })
        case .destructive:
            return ItemListActionItem(presentationData: presentationData, title: self.title, kind: .destructive, alignment: .natural, sectionId: self.section, style: .blocks, action: { actions.open(self.stableId) })
        case .info:
            return ItemListTextItem(presentationData: presentationData, text: .plain(self.title), sectionId: self.section)
        }
    }
}

private final class VisualGramAppearanceActions {
    let context: AccountContext
    weak var controller: ItemListController?
    let disposables = DisposableSet()
    let activeSection = ValuePromise<Int32>(-1, ignoreRepeated: true)
    let expandedLists = ValuePromise<Int32>(-1, ignoreRepeated: true)
    let settingsRevision = ValuePromise<Int32>(0, ignoreRepeated: false)
    private var expandedListBits: Int32 = 0
    var targetPeerId: EnginePeer.Id
    var targetTitle = "Мой профиль"
    private let collectionImportDisposable = MetaDisposable()
    private let variantsLoad = MetaDisposable()
    private var collectionImportToken: UUID?

    init(context: AccountContext) {
        self.context = context
        self.targetPeerId = context.account.peerId
    }
    deinit { self.variantsLoad.dispose(); self.collectionImportDisposable.dispose(); self.disposables.dispose() }

    var appearance: VisualGramAppearance { return VisualGramLocalAppearance.shared.appearance(accountId: self.context.account.peerId, targetPeerId: self.targetPeerId) }
    private var scheduledGifts: [VisualGramScheduledGift] {
        return (VisualGramLocalAppearance.shared.appearance(accountId: self.context.account.peerId).scheduledGifts ?? []).filter { $0.targetPeerId == self.targetPeerId.toInt64() }.sorted { $0.deliveryDate < $1.deliveryDate }
    }

    private func presentNative(_ alert: UIAlertController) {
        let theme = self.context.sharedContext.currentPresentationData.with { $0 }.theme
        alert.overrideUserInterfaceStyle = theme.overallDarkAppearance ? .dark : .light
        for field in alert.textFields ?? [] {
            field.keyboardAppearance = theme.overallDarkAppearance ? .dark : .light
        }
        var presenter: UIViewController? = self.controller?.navigationController?.view.window?.rootViewController ?? self.controller
        while let presented = presenter?.presentedViewController { presenter = presented }
        presenter?.present(alert, animated: true)
    }

    func update(_ f: (inout VisualGramAppearance) -> Void) {
        guard self.canEditSelectedProfile() else { return }
        VisualGramLocalAppearance.shared.update(accountId: self.context.account.peerId, targetPeerId: self.targetPeerId, f)
    }

    private func canEditSelectedProfile() -> Bool {
        guard VisualGramLocalAppearance.shared.canEditProfile(accountId: self.context.account.peerId, targetPeerId: self.targetPeerId) else {
            self.message("Оформление этого профиля управляется владельцем или ещё проверяется сервером.")
            return false
        }
        return true
    }

    func toggle(_ id: Int32, value: Bool) {
        if id == 9917 { VisualGramCloudSync.shared.enabled = value; self.settingsRevision.set(0); return }
        guard VisualGramActivation.shared.hasAccess else { self.openActivation(); return }
        if id == 9911 {

            VisualGramLocalAppearance.shared.update(accountId: self.context.account.peerId) { $0.ghostMode = value }
            return
        }
        if id == 908 {
            VisualGramLocalAppearance.shared.update(accountId: self.context.account.peerId) { $0.profileV2Enabled = value }
            return
        }
        guard self.canEditSelectedProfile() else { return }
        if id == 3 {
            if value { self.configureVerification() } else { self.update { $0.verification = nil } }
            return
        }
        self.update {
            switch id {
            case 0: $0.enabled = value
            case 1: $0.premium = value; $0.enabled = true
            case 36: $0.hideProfileGramCard = !value; $0.enabled = true
            case 2: $0.verified = value; $0.enabled = true
            default: break
            }
        }
    }

    func toggleList(_ bit: Int32) {
        self.expandedListBits ^= bit
        self.expandedLists.set(self.expandedListBits)
    }

    func message(_ text: String) {
        let alert = UIAlertController(title: "DuckGram", message: text, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK", style: .default))
        self.presentNative(alert)
    }

    func openCloudSync() {
        let sync = VisualGramCloudSync.shared
        let alert = UIAlertController(title: "Синхронизация", message: sync.statusText + "\n\nОформление каждого Telegram-аккаунта сохраняется отдельно. Другие пользователи DuckGram видят опубликованное оформление и получают отправленные им подарки. Балансы и история сохраняются только в личной резервной копии.", preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Закрыть", style: .cancel))
        if sync.enabled {
            alert.addAction(UIAlertAction(title: "Синхронизировать", style: .default, handler: { _ in sync.synchronize(force: true) }))
        }
        self.presentNative(alert)
    }

    func openOfficialBots() {
        let alert = UIAlertController(title: "Официальные боты DuckGram", message: "Покупай доступ только в наших ботах.", preferredStyle: .actionSheet)
        for (title, username) in [("Звёзды · @duckkgrambot", "duckkgrambot"), ("СБП / крипта · @duckgrampaybot", "duckgrampaybot")] {
            alert.addAction(UIAlertAction(title: title, style: .default, handler: { [weak self] _ in
                guard let self, let controller = self.controller else { return }
                self.context.sharedContext.openExternalUrl(context: self.context, urlContext: .generic, url: "https://t.me/" + username, forceExternal: false, presentationData: self.context.sharedContext.currentPresentationData.with { $0 }, navigationController: controller.navigationController as? NavigationController, dismissInput: {})
            }))
        }
        alert.addAction(UIAlertAction(title: "Отмена", style: .cancel))
        self.presentNative(alert)
    }

    func openActivation() {
        let activation = VisualGramActivation.shared
        let alert = UIAlertController(title: "Активация", message: activation.statusText, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Закрыть", style: .cancel))
        if !activation.isPaidAccess {
            let enterCode = UIAlertAction(title: "Ввести код", style: .default, handler: { [weak self] _ in
                guard let self = self else { return }
                let input = UIAlertController(title: "Код активации", message: nil, preferredStyle: .alert)
                input.addTextField { field in
                    field.placeholder = "Вставьте код"
                    field.autocapitalizationType = .allCharacters
                    field.autocorrectionType = .no
                    field.spellCheckingType = .no
                }
                input.addAction(UIAlertAction(title: "Отмена", style: .cancel))
                input.addAction(UIAlertAction(title: "Активировать", style: .default, handler: { [weak self, weak input] _ in
                    guard let code = input?.textFields?.first?.text, !code.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { self?.message("Введите код активации."); return }
                    activation.refresh(code: code) { [weak self] error in self?.message(error ?? activation.statusText) }
                }))
                self.presentNative(input)
            })
            alert.addAction(enterCode)
            if !activation.hasAccess { alert.preferredAction = enterCode }
        }
        alert.addAction(UIAlertAction(title: "Проверить", style: .default, handler: { [weak self] _ in
            activation.refresh { [weak self] error in self?.message(error ?? activation.statusText) }
        }))
        if !activation.isPaidAccess {
            alert.addAction(UIAlertAction(title: "Получить пробный доступ", style: .default, handler: { [weak self] _ in
                guard let self, let controller = self.controller else { return }
                self.context.sharedContext.openExternalUrl(context: self.context, urlContext: .generic, url: "https://t.me/duckkgrambot", forceExternal: false, presentationData: self.context.sharedContext.currentPresentationData.with { $0 }, navigationController: controller.navigationController as? NavigationController, dismissInput: {})
            }))
        }
        self.presentNative(alert)
    }

    func form(title: String, fields: [(String, String)], actionTitle: String = "Сохранить", save: @escaping ([String]) -> Void) {
        let alert = UIAlertController(title: title, message: nil, preferredStyle: .alert)
        for (placeholder, value) in fields {
            alert.addTextField { field in
                field.placeholder = placeholder
                field.text = value
                field.autocapitalizationType = .none
                field.autocorrectionType = .no
            }
        }
        alert.addAction(UIAlertAction(title: "Отмена", style: .cancel))
        alert.addAction(UIAlertAction(title: actionTitle, style: .default, handler: { [weak alert] _ in
            save(alert?.textFields?.map { $0.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "" } ?? [])
        }))
        self.presentNative(alert)
    }

    private var dateFormatter: DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        return formatter
    }

    private func minorAmount(_ text: String, scale: Decimal) -> Int64? {
        guard let value = Decimal(string: text.replacingOccurrences(of: ",", with: "."), locale: Locale(identifier: "en_US_POSIX")), value >= 0 else { return nil }
        let result = value * scale
        guard result <= Decimal(Int64.max) else { return nil }
        return NSDecimalNumber(decimal: result).int64Value
    }

    func open(_ id: Int32) {
        if id == 905 { self.showGuide(); return }
        if (910..<(910 + Int32(VisualGramGuide.topics.count))).contains(id) { self.showGuide(topic: Int(id - 910)); return }
        if id == 9914 { self.openCloudSync(); return }
        if id == 1000 { self.openActivation(); return }
        if id == 9912 { self.openOfficialBots(); return }
        if id == 9919, let controller = self.controller {
            self.context.sharedContext.openExternalUrl(context: self.context, urlContext: .generic, url: "https://t.me/litlduck", forceExternal: false, presentationData: self.context.sharedContext.currentPresentationData.with { $0 }, navigationController: controller.navigationController as? NavigationController, dismissInput: {})
            return
        }
        if id == 9918, let controller = self.controller {
            self.context.sharedContext.openExternalUrl(context: self.context, urlContext: .generic, url: "https://t.me/duckkgrambot", forceExternal: false, presentationData: self.context.sharedContext.currentPresentationData.with { $0 }, navigationController: controller.navigationController as? NavigationController, dismissInput: {})
            return
        }
        guard VisualGramActivation.shared.hasAccess else { self.openActivation(); return }
        let destinations: [Int32: Int32] = [900: 0, 901: 1, 902: 2, 9910: 3, 20: 4, 22: 5, 801: 6, 802: 7, 803: 8, 804: 9]
        if let section = destinations[id] {
            self.controller?.push(duckGramSection(context: self.context, section: section, target: self.targetPeerId, title: self.targetTitle))
            return
        }

        if ![7, 903, 907, 26, 27].contains(id) {
            guard self.canEditSelectedProfile() else { return }
        }

        switch id {
        case 907: self.controller?.push(visualGramChannelsMenuController(context: self.context))
        case 810, 811, 812, 820, 821, 822:
            self.composeGift(kind: Int(id % 10), sending: id >= 820)
        case 3: self.configureVerification()
        case 4: self.selectEmoji()
        case 5:
            self.update { $0.overridesEmojiStatus = true; $0.emojiStatus = nil }
        case 7: self.selectTarget()
        case 8: self.configureVerification(forceSetup: true)
        case 10: self.editUsername(index: nil)
        case 11: self.editPhone()
        case 12: self.editRating()
        case 13: self.openUsernames()
        case 17: self.copyPublicUsernames()
        case 18:
            guard self.targetPeerId == self.context.account.peerId else { return }
            self.form(title: "Платные сообщения", fields: [("Звёзд за сообщение, 0 — выключить", self.appearance.demoMessageStars.map(String.init) ?? "0")]) { [weak self] fields in
                guard let price = fields.first.flatMap({ Int64($0) }), (0 ... 1_000_000).contains(price) else {
                    self?.message("Укажи от 0 до 1 000 000 звёзд."); return
                }
                self?.update { value in
                    if price > 0 { value.enabled = true }
                    value.demoMessageStars = price > 0 ? price : nil
                }
            }
        case 26: self.openGiftList(history: true)
        case 25: self.copyPublicCollection()
        case 14:
            self.controller?.push(UserAppearanceScreen(context: self.context, visualGramTarget: self.targetPeerId))
        case 15:
            self.controller?.push(BusinessHoursSetupScreen(context: self.context, initialValue: self.appearance.businessHours, completion: { _ in }, visualGramTarget: self.targetPeerId))
        case 16:
            self.controller?.push(BusinessLocationSetupScreen(context: self.context, initialValue: self.appearance.businessLocation, completion: { _ in }, visualGramTarget: self.targetPeerId))
        case 27: self.openGiftList(history: false)
        case 28:
            self.update { value in
                value.giftPinOrder = nil
                for i in value.gifts.indices where value.gifts[i].direction == .received && value.gifts[i].isHistoryOnly != true {
                    value.gifts[i].pinnedToTop = false
                }
            }
        case 32:
            self.form(title: "Баланс GRAM", fields: [("GRAM", self.appearance.grams.map { VisualGramLocalAppearance.formatGrams($0) } ?? "")]) { [weak self] values in
                guard let self, values.count == 1 else { return }
                if values[0].isEmpty { self.update { $0.grams = nil }; return }
                guard let balance = VisualGramLocalAppearance.parseGrams(values[0]) else { self.message("Введите баланс: до 9 знаков после запятой."); return }
                self.update {
                    let delta = balance - ($0.grams ?? 0)
                    var history = $0.gramHistory ?? []
                    if delta != 0 { history.append(.init(id: UUID().uuidString, date: Int32(clamping: Int64(Date().timeIntervalSince1970)), amount: delta, kind: delta > 0 ? .topUp : .adjustment, title: nil, peerId: nil, gift: nil)) }
                    $0.grams = balance; $0.gramHistory = history; $0.enabled = true
                }
            }
        case 33:
            let target = self.targetPeerId
            self.form(title: "Адрес TON", fields: [("Адрес кошелька без .ton", self.appearance.gramDisplayAddress ?? "")]) { [weak self] fields in
                guard let self, let address = fields.first, self.targetPeerId == target, self.canEditSelectedProfile() else { return }
                guard address.isEmpty || VisualGramLocalAppearance.validGramAddress(address) else {
                    self.message("Укажи адрес кошелька TON без домена .ton. Оставь поле пустым для сброса."); return
                }
                if !VisualGramLocalAppearance.shared.setGramAddress(target: target, input: address) { self.message("Не удалось сохранить адрес.") }
            }
        case 37:
            let account = self.context.account
            guard self.targetPeerId == account.peerId else { return }
            let stats = StarsRevenueStatsContext(account: account, peerId: account.peerId, ton: false)
            self.controller?.push(self.context.sharedContext.makeStarsStatisticsScreen(context: self.context, peerId: account.peerId, revenueContext: stats))
        case 38:
            self.form(title: "Операция GRAM", fields: [("GRAM, например +1,5 или -2", ""), ("Комментарий", ""), ("Дата", self.dateFormatter.string(from: Date()))]) { [weak self] fields in
                guard let self, fields.count == 3, let date = self.dateFormatter.date(from: fields[2]),
                      let magnitude = VisualGramLocalAppearance.parseGrams(fields[0].hasPrefix("-") || fields[0].hasPrefix("+") ? String(fields[0].dropFirst()) : fields[0]),
                      magnitude > 0 else { self?.message("Проверь сумму и дату."); return }
                let delta = fields[0].hasPrefix("-") ? -magnitude : magnitude
                guard VisualGramLocalAppearance.shared.addGramEntry(target: self.targetPeerId, amount: delta, comment: fields[1], date: Int32(clamping: Int64(date.timeIntervalSince1970))) else {
                    self.message("Проверь баланс и доступ."); return
                }
            }
        case 34: self.openBalanceHistory(.stars)
        case 35: self.openBalanceHistory(.grams)
        case 30:
            self.form(title: "Баланс звёзд", fields: [("Баланс", self.appearance.stars.map(String.init) ?? "")]) { [weak self] values in
                guard let self, values.count == 1 else { return }
                if values[0].isEmpty { self.update { $0.stars = nil }; return }
                guard let stars = Int64(values[0]), stars >= 0 else { self.message("Введите целое число от 0 до \(Int64.max)"); return }
                self.update {
                    let previous = $0.stars ?? 0
                    let delta = stars - previous
                    VisualGramLocalAppearance.recordStarsTransaction(value: &$0, amount: delta, kind: delta > 0 ? .topUp : .adjustment, peerId: nil, gift: nil, now: Int32(clamping: Int64(Date().timeIntervalSince1970)))
                    $0.stars = stars; $0.enabled = true
                }
            }
        case 31:
            self.form(title: "Добавить операцию", fields: [("Звёзды: +100 или -25", ""), ("Дата: ГГГГ-ММ-ДД ЧЧ:ММ", self.dateFormatter.string(from: Date()))]) { [weak self] values in
                guard let self, values.count == 2, let amount = Int64(values[0]), amount != 0, let date = self.dateFormatter.date(from: values[1]) else { self?.message("Проверь сумму и дату"); return }
                let current = self.appearance.stars ?? 0
                let (balance, overflow) = current.addingReportingOverflow(amount)
                guard !overflow, balance >= 0 else { self.message("Недостаточно звёзд"); return }
                self.update {
                    $0.enabled = true; $0.stars = balance
                    VisualGramLocalAppearance.recordStarsTransaction(value: &$0, amount: amount, kind: amount > 0 ? .topUp : .adjustment, peerId: nil, gift: nil, now: Int32(clamping: Int64(date.timeIntervalSince1970)))
                }
            }
        case 40:
            let accountId = self.context.account.peerId
            let targetPeerId = self.targetPeerId
            let alert = textAlertController(
                context: self.context,
                title: "Очистить всё оформление?",
                text: "Профиль «\(self.targetTitle)». Будут удалены локальные настройки, подарки, балансы и история. Отложенные подарки этого профиля будут отменены.",
                actions: [
                    TextAlertAction(type: .genericAction, title: "Отмена", action: {}),
                    TextAlertAction(type: .destructiveAction, title: "Очистить", action: {
                        VisualGramLocalAppearance.shared.reset(accountId: accountId, targetPeerId: targetPeerId)
                    })
                ],
                dismissOnOutsideTap: false
            )
            self.controller?.present(alert, in: .window(.root))
        case 1000..<2000: self.editUsername(index: Int(id - 1000))
        case 2000..<3000: self.openGift(index: Int(id - 2000))
        case 3000..<4000: self.openScheduledGift(index: Int(id - 3000))
        default: break
        }
    }

    private func showGuide(topic: Int? = nil) {
        if let topic, !VisualGramGuide.topics.indices.contains(topic) { return }
        let signal = self.context.sharedContext.presentationData
        |> deliverOnMainQueue
        |> map { [self] presentationData -> (ItemListControllerState, (ItemListNodeState, Any)) in
            var entries: [VisualGramAppearanceEntry] = []
            if let topic {
                entries.append(VisualGramAppearanceEntry(stableId: 0, section: 0, title: VisualGramGuide.topics[topic].text, kind: .info, theme: presentationData.theme))
            } else {
                entries.append(VisualGramAppearanceEntry(stableId: 0, section: 0, title: "Выбери раздел. Здесь описаны кнопки меню визуала и порядок действий для подарков. Все изменения из этого меню относятся к демонстрационному оформлению.", kind: .info, theme: presentationData.theme))
                for (index, item) in VisualGramGuide.topics.enumerated() {
                    entries.append(VisualGramAppearanceEntry(stableId: 910 + Int32(index), section: 1, title: item.title, kind: .button(""), theme: presentationData.theme))
                }
            }
            let state = ItemListControllerState(presentationData: ItemListPresentationData(presentationData), title: .text(topic.map { VisualGramGuide.topics[$0].title } ?? "Гайд"), leftNavigationButton: nil, rightNavigationButton: nil, backNavigationButton: ItemListBackButton(title: "Назад"))
            let list = ItemListNodeState(presentationData: ItemListPresentationData(presentationData), entries: entries, style: .blocks, animateChanges: false)
            return (state, (list, self))
        }
        self.controller?.push(ItemListController(context: self.context, state: signal))
    }

    private func usdAmount(ton: Int64) -> Int64? {
        guard let rate = self.context.currentAppConfiguration.with({ $0 }).data?["ton_usd_rate"] as? Double, rate.isFinite, rate > 0 else { return nil }
        var amount = Decimal(ton) / 1_000_000_000 * Decimal(rate) * 100
        var rounded = Decimal(); NSDecimalRound(&rounded, &amount, 0, .plain)
        guard rounded >= 0, rounded <= Decimal(Int64.max) else { return nil }
        return NSDecimalNumber(decimal: rounded).int64Value
    }

    private func resolvePerson(_ input: String, profile: Bool = false, completion: @escaping (EnginePeer?) -> Void) {
        func finish(_ peer: EnginePeer?) {
            if case let .user(user) = peer {
                if profile, let bot = user.botInfo, !bot.flags.contains(.canEdit) { completion(nil); return }
                completion(peer)
            } else if profile, case .channel = peer {
                completion(peer)
            } else if profile, case .legacyGroup = peer {
                completion(peer)
            } else { completion(nil) }
        }
        let value = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if let raw = Int64(value) {
            let id: EnginePeer.Id
            if raw > 0, let packed = VisualGramCloudIdentity.localPeerId(accountId: raw) {
                id = EnginePeer.Id(packed)
            } else if profile, raw < 0 {
                let offset: Int64 = 1_000_000_000_000
                let number = raw < -offset ? -(raw + offset) : -raw
                guard raw != -offset, (1...0x00ff_ffff_ffff_ffff).contains(number) else { completion(nil); return }
                id = EnginePeer.Id(namespace: raw < -offset ? Namespaces.Peer.CloudChannel : Namespaces.Peer.CloudGroup, id: ._internalFromInt64Value(number))
            } else { completion(nil); return }
            self.disposables.add((self.context.engine.data.get(TelegramEngine.EngineData.Item.Peer.Peer(id: id)) |> deliverOnMainQueue).start(next: { peer in
                finish(peer)
            }))
        } else {
            let name = value.trimmingCharacters(in: CharacterSet(charactersIn: "@"))
            self.disposables.add((self.context.engine.peers.resolvePeerByName(name: name, referrer: nil) |> deliverOnMainQueue).start(next: { result in
                guard case let .result(peer) = result else { return }
                finish(peer)
            }))
        }
    }

    private func editUsername(index: Int?) {
        let item = index.flatMap { self.appearance.usernames.indices.contains($0) ? self.appearance.usernames[$0] : nil }
        let originalName = item?.name
        self.controller?.push(VisualGramDetailsController(context: self.context, title: "NFT-юзернейм", fields: [("Юзернейм без @", item?.name ?? ""), ("Цена TON", item.map { VisualGramLocalAppearance.formatGrams($0.tonAmount) } ?? "")], date: item?.purchaseDate ?? Int32(clamping: Int64(Date().timeIntervalSince1970)), tonIndex: 1, save: { [weak self] texts, date in
            guard let self, texts.count == 2 else { return false }
            let name = texts[0].trimmingCharacters(in: CharacterSet(charactersIn: "@ "))
            guard name.range(of: "^[A-Za-z][A-Za-z0-9_]{3,31}$", options: .regularExpression) != nil, let ton = VisualGramLocalAppearance.parseGrams(texts[1]), let usd = self.usdAmount(ton: ton) else { self.message("Проверь юзернейм и цену. Для расчёта USDT нужен загруженный курс TON."); return false }
            guard !self.appearance.usernames.contains(where: { $0.name.lowercased() == name.lowercased() && $0.name.lowercased() != originalName?.lowercased() }) else { self.message("Этот юзернейм уже добавлен."); return false }
            if let originalName, !self.appearance.usernames.contains(where: { $0.name == originalName }) { self.message("Этот юзернейм уже удалён."); return false }
            let username = VisualGramUsername(name: name, purchaseDate: date, tonAmount: ton, usdAmount: usd)
            self.update { value in
                value.enabled = true
                if let originalName, let position = value.usernames.firstIndex(where: { $0.name == originalName }) { value.usernames[position] = username }
                else { value.usernames.append(username) }
            }
            return true
        }))
    }

    private func selectTarget() {
        self.form(title: "Другие профили", fields: [("@юзернейм или ID", "")]) { [weak self] texts in
            guard let self, let input = texts.first, !input.isEmpty else { return }
            self.resolvePerson(input, profile: true) { [weak self] peer in
                guard let self, let peer else { self?.message("Укажи @юзернейм аккаунта, группы, канала или своего бота. Для поиска по ID сначала открой чат."); return }
                let groupOnly: Bool
                switch peer {
                case .legacyGroup: groupOnly = true
                case let .channel(channel):
                    if case .broadcast = channel.info, !peer.isMonoForum {
                        self.controller?.push(visualGramChannelsMenuController(context: self.context, source: peer.id))
                        return
                    }
                    groupOnly = true
                default: groupOnly = false
                }
                self.controller?.push(duckGramSection(context: self.context, section: 0, target: peer.id, title: peer.compactDisplayTitle, groupOnly: groupOnly))
            }
        }
    }

    private func editPhone() {
        let item = self.appearance.phoneNumber
        self.controller?.push(VisualGramDetailsController(context: self.context, title: "Номер профиля", fields: [("Номер: +7… или +888…", item.map { "+" + $0.name } ?? ""), ("Цена TON", item.map { VisualGramLocalAppearance.formatGrams($0.tonAmount) } ?? "")], date: item?.purchaseDate ?? Int32(clamping: Int64(Date().timeIntervalSince1970)), tonIndex: 1, phoneMode: true, save: { [weak self] texts, date in
            guard let self, texts.count == 2 else { return false }
            if texts[0].isEmpty { self.update { $0.phoneNumber = nil }; return true }
            let number = texts[0].filter { $0.isNumber }
            guard number.range(of: "^[0-9]{5,15}$", options: .regularExpression) != nil else { self.message("Проверь номер."); return false }
            var ton: Int64 = 0, usd: Int64 = 0
            if number.hasPrefix("888") {
                guard let price = VisualGramLocalAppearance.parseGrams(texts[1]), let dollar = self.usdAmount(ton: price) else { self.message("Проверь цену и подключение для загрузки курса TON."); return false }
                ton = price; usd = dollar
            }
            self.update { $0.enabled = true; $0.phoneNumber = VisualGramUsername(name: number, purchaseDate: date, tonAmount: ton, usdAmount: usd) }
            return true
        }))
    }

    private func editRating() {
        self.controller?.push(VisualGramRatingEditor(context: self.context, peerId: self.targetPeerId))
    }

    private func configureVerification(forceSetup: Bool = false) {
        let target = self.targetPeerId
        let alert = UIAlertController(title: "Верификация", message: nil, preferredStyle: .alert)
        for (title, source) in [("Major", "starsov"), ("Hold", "hold")] {
            alert.addAction(UIAlertAction(title: title, style: .default, handler: { [weak self] _ in
                guard let self else { return }
                self.resolvePerson(source) { [weak self] peer in
                    guard let self, let peer else { self?.message("Не удалось загрузить @" + source); return }
                    self.disposables.add((self.context.engine.peers.fetchAndUpdateCachedPeerData(peerId: peer.id)
                    |> mapToSignal { _ in self.context.engine.data.get(TelegramEngine.EngineData.Item.Peer.CachedData(id: peer.id)) }
                    |> deliverOnMainQueue).start(next: { [weak self] cached in
                        guard let self else { return }
                        let template: PeerVerification
                        if let existing = (cached as? CachedUserData)?.verification { template = existing }
                        else if let settings = (cached as? CachedUserData)?.botInfo?.verifierSettings { template = PeerVerification(botId: peer.id, iconFileId: settings.iconFileId, description: settings.customDescription ?? settings.companyName, descriptionEntities: settings.customDescriptionEntities ?? []) }
                        else { self.message("Исходный значок @" + source + " сейчас недоступен."); return }
                        VisualGramLocalAppearance.shared.update(accountId: self.context.account.peerId, targetPeerId: target) { $0.enabled = true; $0.verification = template; $0.verificationSource = source }
                    }))
                }
            }))
        }
        alert.addAction(UIAlertAction(title: "Выключить", style: .destructive, handler: { [weak self] _ in
            guard let self else { return }
            VisualGramLocalAppearance.shared.update(accountId: self.context.account.peerId, targetPeerId: target) { $0.verification = nil; $0.verificationSource = nil }
        }))
        alert.addAction(UIAlertAction(title: "Отмена", style: .cancel)); self.presentNative(alert)
    }

    private func selectEmoji() {
        guard let controller = self.controller else { return }
        let current = self.appearance.emojiStatus?.fileId
        let picker = EmojiStatusSelectionController(context: self.context, mode: .customStatusSelection(completion: { [weak self] file, expiration in
            guard let self else { return }
            _ = VisualGramLocalAppearance.shared.setLocalEmojiStatus(accountId: self.context.account.peerId, targetPeerId: self.targetPeerId, status: file.map { PeerEmojiStatus(content: .emoji(fileId: $0.fileId.id), expirationDate: expiration) })
        }), sourceView: controller.view, emojiContent: EmojiPagerContentComponent.emojiInputData(context: self.context, animationCache: self.context.animationCache, animationRenderer: self.context.animationRenderer, isStandalone: false, subject: .status, hasTrending: false, topReactionItems: [], areUnicodeEmojiEnabled: false, areCustomEmojiEnabled: true, chatPeerId: self.context.account.peerId, selectedItems: [], topStatusTitle: nil, forceHasPremium: true), currentSelection: current, destinationItemView: { nil })
        picker.pushController = { [weak controller] in controller?.push($0) }
        controller.present(picker, in: .window(.root))
    }

    private func composeGift(kind: Int, sending: Bool) {
        guard let mode = DuckGramGiftComposer.Mode(rawValue: kind) else { return }
        let form = DuckGramGiftComposer(context: self.context, mode: mode, sending: sending, peer: self.targetPeerId, title: self.targetTitle)
        form.openPicker = { [weak self] form in self?.openGiftPicker(form) }
        form.sendDraft = { [weak self] form in self?.submitGift(form) }
        form.openHistory = { [weak self] target, series in
            guard let self else { return }
            if target == self.targetPeerId { self.openGiftList(history: true) }
            else { self.showPendingSeries(target: target, id: series) }
        }
        self.controller?.push(form)
    }

    private func openGiftPicker(_ form: DuckGramGiftComposer) {
        guard let stars = self.context.starsContext else { form.finish("Каталог пока недоступен."); return }
        let target = self.targetPeerId
        let catalog = GiftOptionsScreen(context: self.context, starsContext: stars, peerId: target, premiumOptions: [], hasBirthday: false)
        catalog.visualGramGiftSelected = { [weak self, weak catalog, weak form] gift in
            guard let self, let catalog, let form, self.targetPeerId == target, VisualGramActivation.shared.hasAccess else { return }
            if form.mode == .ordinary {
                guard case .generic = gift else { self.message("Выбери обычный подарок."); return }
                form.selected(gift, attributes: nil)
                catalog.dismiss()
                return
            }
            let familyId: Int64
            let original: [StarGift.UniqueGift.Attribute]?
            switch gift {
            case let .generic(value):
                familyId = value.id
                original = nil
            case let .unique(value):
                familyId = value.giftId
                original = value.attributes
            }
            self.variantsLoad.set((duckGramUpgradeAttributes(account: self.context.account, giftId: familyId)
            |> deliverOnMainQueue).start(next: { [weak actions = self, weak picker = catalog, weak form] variants in
                guard let actions, let picker, let form, picker.view.window != nil, actions.targetPeerId == target, VisualGramActivation.shared.hasAccess else { return }
                guard let variants, variants.contains(where: { $0.attributeType == .model }),
                      variants.contains(where: { $0.attributeType == .pattern }),
                      variants.contains(where: { $0.attributeType == .backdrop }) else {
                    actions.message("У этого подарка сейчас нет доступных вариантов.")
                    return
                }
                let editor = GiftUpgradeVariantsScreen(context: actions.context, gift: gift, attributes: variants, selectedAttributes: original, focusedAttribute: nil)
                editor.visualGramSelectAttributes = { [weak picker, weak form] attributes in
                    guard let form, let picker else { return }
                    form.selected(gift, attributes: attributes)
                    picker.dismiss()
                }
                picker.push(editor)
            }))
        }
        form.push(catalog)
    }

    private func resolveDraftPeer(_ text: String, form: DuckGramGiftComposer, completion: @escaping (EnginePeer.Id?) -> Void) {
        if text.isEmpty { completion(nil); return }
        if let id = form.peerForDefault(text) { completion(id); return }
        self.resolvePerson(text) { completion($0?.id) }
    }

    private func submitGift(_ form: DuckGramGiftComposer) {
        guard let token = form.activeRequest else { return }
        guard VisualGramActivation.shared.hasAccess else { form.finish("Проверь доступ DuckGram."); return }
        guard !form.recipientName.isEmpty else { form.finish("Укажи получателя."); return }
        guard !form.sending || !form.senderName.isEmpty else { form.finish("Укажи отправителя."); return }
        guard form.mode == .links || form.chosenGift != nil else { form.finish("Сначала выбери подарок."); return }
        if let address = form.ownerAddress, !VisualGramGift.validTonOwnerAddress(address) {
            form.finish("Проверь адрес TON или домен .ton."); return
        }
        guard (1 ... 500).contains(form.giftCount) else { form.finish("За один раз можно добавить от 1 до 500 подарков."); return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 120) { [weak form] in
            guard let form, form.activeRequest == token else { return }
            form.loading.set(nil)
            form.finish("Время ожидания истекло. Повтори попытку.")
        }
        self.resolveDraftPeer(form.recipientName, form: form) { [weak self, weak form] recipient in
            guard let self, let form, form.activeRequest == token else { return }
            guard let recipient else { form.finish("Получатель не найден."); return }
            self.resolveDraftPeer(form.senderName, form: form) { [weak self, weak form] sender in
                guard let self, let form, form.activeRequest == token else { return }
                guard sender != nil || form.senderName.isEmpty else { form.finish("Отправитель не найден."); return }
                self.prepareDraft(form, token: token, sender: sender, recipient: recipient)
            }
        }
    }

    private func prepareDraft(_ form: DuckGramGiftComposer, token: UUID, sender: EnginePeer.Id?, recipient: EnginePeer.Id) {
        let accountId = self.context.account.peerId
        let outgoing = sender != nil && sender != recipient && (sender == accountId || (form.sending && recipient != accountId))
        let target = outgoing ? (sender ?? recipient) : recipient
        let other: Int64? = outgoing ? recipient.toInt64() : sender?.toInt64()
        let direction: VisualGramGift.Direction = outgoing ? .sent : .received
        let save: ([StarGift]) -> Void = { [weak form, weak self] gifts in
            guard let form, let self, form.activeRequest == token else { return }
            guard form.view.window != nil, VisualGramActivation.shared.hasAccess,
                  VisualGramLocalAppearance.shared.canEditProfile(accountId: accountId, targetPeerId: target) else {
                form.finish("Нельзя изменить этот профиль. Проверь доступ и синхронизацию."); return
            }
            let (time, delayed) = form.deliveryTime()
            let caption = form.giftCaption
            let address = form.ownerAddress
            let interval = form.giftInterval
            let now = Int32(clamping: Int64(Date().timeIntervalSince1970))
            if interval > 0 && Int64(delayed ? time : now) + Int64(interval * max(0, gifts.count - 1)) >= Int64(Int32.max) {
                form.finish("Последний подарок выходит за допустимую дату. Уменьши интервал."); return
            }
            let serialLabel = gifts.first.flatMap { gift -> String? in
                if case let .unique(nft) = gift, form.mode == .configured { return " #\(nft.number)" }
                return nil
            } ?? ""
            guard !gifts.isEmpty, time > 0, time < Int32.max else { form.finish("Проверь подарки и дату."); return }
            // Claim the request before leaving the main queue. A timeout must never
            // re-enable submission while a protected write is still running.
            let writing = UUID()
            form.activeRequest = writing
            DispatchQueue.global(qos: .userInitiated).async { [weak form, weak self] in
                let batch = gifts.map { gift -> VisualGramGift in
                    var item = VisualGramGift(gift: gift, counterpartyId: other, direction: direction, date: time, text: caption)
                    if case .unique = gift { item.tonOwnerAddress = address }
                    return item
                }
                let store = VisualGramLocalAppearance.shared
                let saved: Bool
                let seriesId: String?
                if interval > 0 {
                    seriesId = store.startOrdinarySeries(accountId: accountId, targetPeerId: target, gifts: batch, firstDelivery: delayed ? time : nil, interval: interval, now: now)
                } else { seriesId = nil }
                if interval > 0 { saved = seriesId != nil }
                else if delayed {
                    saved = store.scheduleGifts(accountId: accountId, targetPeerId: target, gifts: batch, deliveryDate: time)
                } else {
                    saved = store.addGifts(accountId: accountId, targetPeerId: target, gifts: batch)
                }
                DispatchQueue.main.async {
                    guard let form, form.activeRequest == writing else { return }
                    guard saved else { form.finish("Не удалось сохранить подарки."); return }
                    let label = delayed ? "Отложено" : (outgoing ? "Отправлено" : "Добавлено")
                    form.finish(label + (batch.count > 1 ? ": \(batch.count)" : serialLabel), success: true)
                    if let seriesId { form.watchSeries(seriesId, target: target, count: batch.count) }
                    if !delayed && form.view.window != nil { self?.animateGiftDelivery() }
                }
            }
        }
        switch form.mode {
        case .ordinary:
            guard let gift = form.chosenGift, case .generic = gift else { form.finish("Выбери обычный подарок."); return }
            save(Array(repeating: gift, count: form.giftCount))
        case .links:
            guard let slugs = VisualGramLocalAppearance.nftSlugs(from: form.giftLinks) else {
                form.finish("Вставь до 100 ссылок t.me/nft/… через пробел или с новой строки."); return
            }
            var signal: Signal<[StarGift.UniqueGift], GetUniqueStarGiftError> = .single([])
            for slug in slugs {
                signal = signal |> mapToSignal { [context = self.context] gifts in
                    context.engine.payments.getUniqueStarGift(slug: slug) |> map { gifts + [$0] }
                }
            }
            form.loading.set((signal |> deliverOnMainQueue).start(next: { gifts in
                save(gifts.map { StarGift.unique($0) })
            }, error: { [weak form] _ in
                guard let form, form.activeRequest == token else { return }
                form.finish("Проверь ссылки. Ни один подарок не добавлен.")
            }))
        case .configured:
            guard let gift = form.chosenGift, let attributes = form.attributes else { form.finish("Выбери модель, фон и узор."); return }
            let text = form.giftNumber
            let familyId: Int64
            let title: String
            let availability: StarGift.UniqueGift.Availability
            let releasedBy: EnginePeer.Id?
            switch gift {
            case let .generic(value):
                familyId = value.id
                title = value.title ?? "Подарок"
                availability = .init(issued: 0, total: value.availability?.total ?? 0)
                releasedBy = value.releasedBy
            case let .unique(value):
                familyId = value.giftId
                title = value.title
                availability = value.availability
                releasedBy = value.releasedBy
            }
            let serial: Int32
            if text.isEmpty {
                serial = Int32.random(in: 1 ... (availability.total > 0 ? availability.total : 99999))
            } else if let number = Int32(text), number > 0 {
                serial = number
            } else { form.finish("Номер должен быть положительным целым числом."); return }
            let unique = StarGift.UniqueGift(id: Int64.random(in: Int64.min + 1 ..< 0), giftId: familyId, title: title, number: serial, slug: "custom-" + UUID().uuidString, owner: .peerId(recipient), attributes: attributes, availability: availability, giftAddress: nil, resellAmounts: nil, resellForTonOnly: false, releasedBy: releasedBy, valueAmount: nil, valueCurrency: nil, valueUsdAmount: nil, flags: [], themePeerId: nil, peerColor: nil, hostPeerId: nil, minOfferStars: nil, minOfferNanotons: nil, feeBps: nil, craftChancePermille: nil)
            form.loading.set((duckGramConfiguredGiftMetadata(account: self.context.account, gift: unique)
            |> deliverOnMainQueue).start(next: { result in save([.unique(result ?? unique)]) }))
        }
    }

    private func copyPublicUsernames() {
        self.form(title: "Скопировать юзернеймы", fields: [("@юзернейм владельца", "")], actionTitle: "Загрузить") { [weak self] values in
            guard let self, let input = values.first, let name = VisualGramCollectionImport.username(from: input) else {
                self?.message("Введи корректный @юзернейм.")
                return
            }
            let target = self.targetPeerId
            let resolve = self.context.engine.peers.resolvePeerByName(name: name, referrer: nil)
            |> filter { if case .result = $0 { return true }; return false }
            |> map { result -> EnginePeer? in
                guard case let .result(peer) = result, let peer, case .user = peer else { return nil }
                return peer
            }
            |> take(1)
            |> timeout(20.0, queue: .mainQueue(), alternate: .single(nil))
            |> deliverOnMainQueue
            self.disposables.add(resolve.start(next: { [weak self] source in
                guard let self, self.targetPeerId == target else { return }
                guard case let .user(user) = source else {
                    self.message("Пользователь не найден. Проверь юзернейм и подключение.")
                    return
                }
                var names = user.usernames.filter { $0.flags.contains(.isActive) }.map { $0.username }
                if let primary = user.username, !primary.isEmpty,
                   !names.contains(where: { $0.lowercased() == primary.lowercased() }) {
                    names.insert(primary, at: 0)
                }
                guard !names.isEmpty else { self.message("У пользователя нет публичных юзернеймов."); return }
                let sourceNames = names
                let confirm = UIAlertController(title: "Скопировать юзернеймы?",
                    message: sourceNames.map { "@" + $0 }.joined(separator: "\n") + "\n\nБудут добавлены в «\(self.targetTitle)». Уже добавленные юзернеймы пропускаются.",
                    preferredStyle: .alert)
                confirm.addAction(UIAlertAction(title: "Отмена", style: .cancel))
                confirm.addAction(UIAlertAction(title: "Добавить", style: .default, handler: { [weak self] _ in
                    guard let self, self.targetPeerId == target else { return }
                    let lookups: [Signal<VisualGramUsername?, NoError>] = sourceNames.map { name in
                        self.context.engine.peers.getCollectibleUsernameInfo(username: name)
                        |> map { info -> VisualGramUsername? in
                            guard let info, info.purchaseDate > 0, info.currency == "USD", info.cryptoCurrency == "TON" else { return nil }
                            return VisualGramUsername(name: name, purchaseDate: info.purchaseDate, tonAmount: info.cryptoCurrencyAmount, usdAmount: info.currencyAmount)
                        }
                        |> take(1)
                        |> timeout(15.0, queue: .mainQueue(), alternate: .single(nil))
                    }
                    let _ = (combineLatest(self.context.engine.data.get(TelegramEngine.EngineData.Item.Peer.Peer(id: target)), combineLatest(lookups))
                    |> deliverOnMainQueue).startStandalone(next: { [weak self] targetUser, items in
                        guard let self, self.targetPeerId == target, VisualGramActivation.shared.hasAccess else { return }
                        var existing: [String] = []
                        if case let .user(user) = targetUser {
                            existing = user.usernames.map { $0.username }
                            if let primary = user.username { existing.append(primary) }
                        }
                        guard let added = VisualGramLocalAppearance.shared.importPublicUsernames(
                            accountId: self.context.account.peerId, targetPeerId: target, names: sourceNames,
                            existingNames: existing, now: Int32(clamping: Int64(Date().timeIntervalSince1970)),
                            purchases: Dictionary(items.compactMap { $0 }.map { ($0.name.lowercased(), $0) }, uniquingKeysWith: { first, _ in first })) else {
                            self.message("Не удалось сохранить юзернеймы. Проверь доступ и попробуй снова.")
                            return
                        }
                        self.message(added == 0 ? "Юзернеймы проверены." : "Добавлено юзернеймов: \(added).")
                    })
                }))
                self.presentNative(confirm)
            }))
        }
    }

    private func copyPublicCollection() {
        guard self.collectionImportToken == nil else { self.message("Коллекция уже загружается."); return }
        self.form(title: "Скопировать подарки", fields: [("@юзернейм владельца коллекции", "")], actionTitle: "Загрузить") { [weak self] values in
            guard let self, let input = values.first, let name = VisualGramCollectionImport.username(from: input) else {
                self?.message("Введи корректный @юзернейм."); return
            }
            guard self.collectionImportToken == nil else { return }
            let token = UUID()
            let target = self.targetPeerId
            self.collectionImportToken = token
            let resolve = self.context.engine.peers.resolvePeerByName(name: name, referrer: nil)
            |> filter { if case .result = $0 { return true }; return false }
            |> map { result -> EnginePeer? in
                guard case let .result(peer) = result, let peer, case .user = peer else { return nil }
                return peer
            }
            |> take(1)
            |> timeout(20.0, queue: .mainQueue(), alternate: .single(nil))
            |> deliverOnMainQueue
            self.disposables.add(resolve.start(next: { [weak self] peer in
                guard let self, self.collectionImportToken == token else { return }
                guard self.targetPeerId == target, let peer else {
                    self.collectionImportToken = nil
                    self.message("Пользователь не найден или выбран другой профиль."); return
                }
                guard peer.id != target else {
                    self.collectionImportToken = nil
                    self.message("Подарки этого профиля уже отображаются в нём."); return
                }
                let progress = UIAlertController(title: "Загрузка коллекции", message: "@\(name)\nЗагружаются публичные подарки…", preferredStyle: .alert)
                progress.addAction(UIAlertAction(title: "Отмена", style: .cancel, handler: { [weak self] _ in
                    guard let self, self.collectionImportToken == token else { return }
                    self.collectionImportToken = nil
                    self.collectionImportDisposable.set(nil)
                }))
                self.presentNative(progress)
                let finish: ([VisualGramCollectionImport.Item]?, VisualGramCollectionImport.ImportError?) -> Void = { [weak self, weak progress] items, error in
                    guard let self, self.collectionImportToken == token else { return }
                    progress?.dismiss(animated: true, completion: { [weak self] in
                        guard let self, self.collectionImportToken == token else { return }
                        guard self.targetPeerId == target, VisualGramActivation.shared.hasAccess else { self.collectionImportToken = nil; return }
                        guard let items else {
                            self.collectionImportToken = nil
                            switch error {
                            case .tooLarge: self.message("Коллекция слишком большая для одного копирования. Ничего не добавлено.")
                            case .unavailable: self.message("Публичная коллекция недоступна. Ничего не добавлено.")
                            default: self.message("Не удалось загрузить коллекцию полностью. Проверь подключение и попробуй снова. Ничего не добавлено.")
                            }
                            return
                        }
                        guard !items.isEmpty else { self.collectionImportToken = nil; self.message("В профиле нет доступных публичных подарков."); return }
                        let confirm = UIAlertController(title: "Добавить коллекцию?", message: "@\(name): \(items.count) подарков. Они будут добавлены в «\(self.targetTitle)». Текущие подарки сохранятся, уже скопированные экземпляры будут пропущены.", preferredStyle: .alert)
                        confirm.addAction(UIAlertAction(title: "Отмена", style: .cancel, handler: { [weak self] _ in
                            if self?.collectionImportToken == token { self?.collectionImportToken = nil }
                        }))
                        confirm.addAction(UIAlertAction(title: "Добавить", style: .default, handler: { [weak self] _ in
                            guard let self, self.collectionImportToken == token else { return }
                            guard self.targetPeerId == target else {
                                self.collectionImportToken = nil
                                self.message("Профиль изменился. Загрузи коллекцию заново."); return
                            }
                            let accountId = self.context.account.peerId
                            DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                                let count = VisualGramLocalAppearance.shared.importPublicCollection(accountId: accountId, targetPeerId: target, items: items, sourceName: name)
                                DispatchQueue.main.async {
                                    guard let self, self.collectionImportToken == token else { return }
                                    self.collectionImportToken = nil
                                    guard let count else {
                                        self.message("Не удалось сохранить коллекцию. Проверь доступ и попробуй снова."); return
                                    }
                                    self.message(count == 0 ? "Все подарки из этой коллекции уже добавлены." : "Добавлено подарков: \(count). Пропущено повторов: \(items.count - count).")
                                }
                            }
                        }))
                        self.presentNative(confirm)
                    })
                }
                self.collectionImportDisposable.set((VisualGramCollectionImport.load(account: self.context.account, peerId: peer.id, progress: { [weak self, weak progress] count in
                    DispatchQueue.main.async {
                        guard let self, self.collectionImportToken == token else { return }
                        progress?.message = "@\(name)\nЗагружено подарков: \(count)…"
                    }
                })
                |> deliverOnMainQueue).start(next: { finish($0, nil) }, error: { finish(nil, $0) }))
            }))
        }
    }

    private func animateGiftDelivery() {
        guard !UIAccessibility.isReduceMotionEnabled, let view = self.controller?.navigationController?.view ?? self.controller?.view, view.window != nil else { return }
        view.addSubview(ConfettiView(frame: view.bounds))
    }

    private func pickDeliveryDate(currentTime: Int32?, completion: @escaping (Int32) -> Void) {
        self.controller?.push(VisualGramDetailsController(context: self.context, title: "Дата и время", fields: [], date: currentTime ?? Int32(clamping: Int64(Date().timeIntervalSince1970)) + 60, seconds: true, save: { [weak self] _, time in
            guard time > Int32(clamping: Int64(Date().timeIntervalSince1970)), time < Int32.max - 1 else { self?.message("Выбери время в будущем."); return false }
            completion(time); return true
        }))
    }

    private func openScheduledGift(index: Int) {
        let queue = self.scheduledGifts
        guard queue.indices.contains(index) else { return }
        let pending = queue[index]
        let alert = UIAlertController(title: "Отложенный подарок", message: self.dateFormatter.string(from: Date(timeIntervalSince1970: TimeInterval(pending.deliveryDate))), preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: pending.gift.direction == .received ? "Получить сейчас" : "Отправить сейчас", style: .default, handler: { _ in
            VisualGramLocalAppearance.shared.rescheduleGift(id: pending.id, deliveryDate: Int32(clamping: Int64(Date().timeIntervalSince1970)))
        }))
        alert.addAction(UIAlertAction(title: "Изменить время", style: .default, handler: { [weak self] _ in
            DispatchQueue.main.async { self?.pickDeliveryDate(currentTime: pending.deliveryDate) { time in
                VisualGramLocalAppearance.shared.rescheduleGift(id: pending.id, deliveryDate: time)
            } }
        }))
        alert.addAction(UIAlertAction(title: pending.gift.direction == .received ? "Отменить получение" : "Отменить отправку", style: .destructive, handler: { _ in
            VisualGramLocalAppearance.shared.cancelScheduledGift(id: pending.id)
        }))
        alert.addAction(UIAlertAction(title: "Назад", style: .cancel))
        self.presentNative(alert)
    }

    private func openUsernames() {
        let target = self.targetPeerId, account = self.context.account.peerId
        self.controller?.push(VisualGramListController(context: self.context, target: target, title: "Юзернеймы", rows: {
            VisualGramLocalAppearance.shared.appearance(accountId: account, targetPeerId: target).usernames.map { .init(id: $0.name.lowercased(), title: "@" + $0.name, subtitle: VisualGramLocalAppearance.formatGrams($0.tonAmount) + " TON", gift: nil) }
        }, reorder: { ids in
            var saved = false
            VisualGramLocalAppearance.shared.update(accountId: account, targetPeerId: target) { value in
                guard ids.count == value.usernames.count, Set(ids).count == ids.count, Set(ids) == Set(value.usernames.map { $0.name.lowercased() }) else { return }
                value.usernames = ids.compactMap { id in value.usernames.first(where: { $0.name.lowercased() == id }) }; saved = true
            }
            return saved
        }, open: { [weak self] id in self?.editUsernameNamed(id) }, edit: { [weak self] id in self?.editUsernameNamed(id) }, delete: { id in
            VisualGramLocalAppearance.shared.update(accountId: account, targetPeerId: target) { $0.usernames.removeAll { $0.name.lowercased() == id } }
        }))
    }

    private func editUsernameNamed(_ id: String) {
        guard let index = self.appearance.usernames.firstIndex(where: { $0.name.lowercased() == id }) else { return }
        self.editUsername(index: index)
    }

    private func openBalanceHistory(_ currency: VisualGramBalanceHistory) {
        let store = VisualGramLocalAppearance.shared
        let account = self.context.account.peerId
        let target = self.targetPeerId
        let grams = currency == .grams
        let unit = grams ? "GRAM" : "★"
        let formatter = DateFormatter()
        formatter.dateFormat = "dd.MM.yyyy HH:mm:ss"
        let entries: () -> [VisualGramGift.StarsTransaction] = {
            currency.displayedEntries(in: store.appearance(accountId: account, targetPeerId: target), editorOrder: true)
        }
        let formatAmount: (Int64) -> String = { amount in
            let text = grams ? VisualGramLocalAppearance.formatGrams(amount) : String(amount)
            return amount > 0 ? "+" + text : text
        }
        let edit: (String) -> Void = { [weak self] id in
            guard let self, let entry = entries().first(where: { $0.id == id }) else { return }
            let form = VisualGramDetailsController(context: self.context, title: "Изменить операцию", fields: [
                ("Сумма · " + unit, formatAmount(entry.amount)),
                ("Комментарий", entry.comment ?? "")
            ], date: entry.date, seconds: true, showFieldLabels: true, save: { [weak self] fields, date in
                guard let self, fields.count == 2 else { return false }
                let input = fields[0].trimmingCharacters(in: .whitespacesAndNewlines)
                let magnitude = input.hasPrefix("-") || input.hasPrefix("+") ? String(input.dropFirst()) : input
                let amount = grams ? VisualGramLocalAppearance.parseGrams(magnitude) : Int64(magnitude)
                guard let amount, amount > 0 else { self.message("Введи сумму больше нуля."); return false }
                let signed = input.hasPrefix("-") || (!input.hasPrefix("+") && entry.amount < 0) ? -amount : amount
                guard (signed < 0) == (entry.amount < 0) else { self.message("У операции должен остаться исходный знак суммы."); return false }
                let comment = fields[1].trimmingCharacters(in: .whitespacesAndNewlines)
                let edit = VisualGramGift.StarsTransaction.HistoryEdit(amount: signed, date: date, comment: comment.isEmpty ? nil : comment)
                guard store.editBalanceHistoryEntry(target: target, currency: currency, id: id, edit: edit) else {
                    self.message("Операция больше недоступна.")
                    return false
                }
                return true
            })
            self.controller?.push(form)
        }
        self.controller?.push(VisualGramListController(context: self.context, target: target, title: grams ? "Мои операции GRAM" : "Мои операции звёзд", rows: {
            entries().map { entry in
                let title: String
                switch entry.kind {
                case .topUp: title = "Пополнение"
                case .purchase: title = "Покупка"
                case .sale: title = "Продажа"
                case .transfer: title = entry.amount < 0 ? "Исходящий перевод" : "Входящий перевод"
                case .adjustment: title = entry.amount < 0 ? "Списание" : "Начисление"
                }
                let date = formatter.string(from: Date(timeIntervalSince1970: TimeInterval(entry.date)))
                let details = [date, entry.comment ?? entry.walletAddress ?? entry.peerId.map { "ID \($0)" }].compactMap { $0 }.joined(separator: "\n")
                let gift = entry.gift.map { VisualGramGift(gift: $0, counterpartyId: entry.peerId, date: entry.date, text: "") }
                return .init(id: entry.id, title: "\(formatAmount(entry.amount)) \(unit) · \(grams ? title : (entry.title ?? title))", subtitle: details, gift: gift)
            }
        }, reorder: { ids in
            store.saveBalanceHistoryOrder(target: target, currency: currency, ids: ids)
        }, open: edit, edit: edit, delete: { [weak self] id in
            if !store.deleteBalanceHistoryEntry(target: target, currency: currency, id: id) {
                self?.message("Операция больше недоступна.")
            }
        }, deleteConfirmation: "Запись исчезнет из истории баланса. Сумма на балансе не изменится."))
    }

    private func showPendingSeries(target: EnginePeer.Id, id: String) {
        let account = self.context.account.peerId
        let queue = VisualGramLocalAppearance.shared.appearance(accountId: account).scheduledGifts ?? []
        let pending = queue.filter { $0.targetPeerId == target.toInt64() && $0.series?.id == id }
        guard let series = pending.first?.series, let next = pending.map({ $0.deliveryDate }).min() else { self.message("Серия завершена."); return }
        let date = DateFormatter.localizedString(from: Date(timeIntervalSince1970: TimeInterval(next)), dateStyle: .short, timeStyle: .medium)
        let text = "Отправлено \(max(0, series.count - pending.count)) из \(series.count)\nИнтервал · \(series.interval) с\nСледующий · \(date)\n\nПри остановке уже отправленные подарки останутся."
        let alert = UIAlertController(title: "Серия подарков", message: text, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Закрыть", style: .cancel))
        alert.addAction(UIAlertAction(title: "Остановить серию", style: .destructive, handler: { [weak self] _ in
            if !VisualGramLocalAppearance.shared.stopOrdinarySeries(accountId: account, targetPeerId: target, seriesId: series.id) {
                self?.message("Серия завершена или больше недоступна.")
            }
        }))
        self.presentNative(alert)
    }

    private func operationParticipants(_ item: VisualGramGift) -> [Int64?] {
        if item.operationEventId != nil { return [item.operationSenderId, item.operationRecipientId] }
        if item.direction == .sent { return [self.targetPeerId.toInt64(), item.counterpartyId] }
        return [item.counterpartyId, self.targetPeerId.toInt64()]
    }

    private func loadOperationNames(ids: Set<Int64>, completion: @escaping ([Int64: String]) -> Void) {
        guard !ids.isEmpty else { completion([:]); return }
        self.disposables.add((self.context.engine.data.get(EngineDataMap(ids.map { TelegramEngine.EngineData.Item.Peer.Peer(id: EnginePeer.Id($0)) })) |> deliverOnMainQueue).start(next: { peers in
            var names: [Int64: String] = [:]
            for (id, peer) in peers { if let peer { names[id.toInt64()] = peer.compactDisplayTitle } }
            completion(names)
        }))
    }

    private func operationTitle(_ item: VisualGramGift) -> String {
        switch item.operationKind {
        case .craft: return item.operationSucceeded == false ? "Крафт — неудача" : "Крафт"
        case .upgrade: return "Улучшение"
        case .purchase: return "Покупка"
        case .transfer: return "Передача"
        default: return item.direction == .sent ? "Отправка" : "Получение"
        }
    }

    private func openGiftList(history: Bool) {
        let target = self.targetPeerId, account = self.context.account.peerId
        let formatter = DateFormatter(); formatter.dateFormat = "dd.MM.yyyy HH:mm:ss"
        let browser = DuckGramGiftBrowser(context: self.context, target: target, history: history)
        browser.resolve = { [weak self] input, completion in self?.resolvePerson(input, completion: completion) }
        self.controller?.push(VisualGramListController(context: self.context, target: target, title: "Подарки", browser: browser, rows: { [weak self] in
            if browser.telegram { return browser.telegramRows() }
            let history = browser.history
            guard let self else { return [] }
            let value = VisualGramLocalAppearance.shared.appearance(accountId: account, targetPeerId: target)
            let gifts = history ? VisualGramLocalAppearance.giftOperations(in: value) : VisualGramLocalAppearance.orderedOwnedGifts(in: value)
            if history {
                let missing = Set(gifts.flatMap { self.operationParticipants($0).compactMap { $0 } }).subtracting(browser.resolving)
                if !missing.isEmpty {
                    browser.resolving.formUnion(missing)
                    self.loadOperationNames(ids: missing) { [weak browser] loaded in
                        browser?.names.merge(loaded, uniquingKeysWith: { _, new in new })
                        browser?.reload()
                    }
                }
            }
            let names = browser.names
            let rows: [VisualGramListRow] = gifts.map { local in
                let title: String
                switch local.gift { case let .unique(gift): title = "\(gift.title) #\(gift.number)"; case let .generic(gift): title = gift.title ?? "Подарок" }
                if !history {
                    return .init(id: local.identifier, title: title, subtitle: formatter.string(from: Date(timeIntervalSince1970: TimeInterval(local.date))), gift: local)
                }
                if local.operationEventKind == "collectionImport", let count = local.operationImportCount {
                    let source = local.text.isEmpty ? "" : " · @" + local.text
                    let date = formatter.string(from: Date(timeIntervalSince1970: TimeInterval(local.date)))
                    return .init(id: local.identifier, title: "Копирование коллекции", subtitle: "Добавлено: \(count)\(source)\n\(date)", gift: local)
                }
                let operation = self.operationTitle(local)
                if local.operationKind == .transfer, let count = local.operationInputs?.count, count > 1 {
                    return .init(id: local.identifier, title: "Передача · \(count) " + ((local.operationInputs ?? []).allSatisfy { if case .unique = $0 { return true }; return false } ? "NFT" : "шт."), subtitle: formatter.string(from: Date(timeIntervalSince1970: TimeInterval(local.date))), gift: local)
                }
                let people = self.operationParticipants(local)
                let name: (Int64?) -> String = { id in id.map { names[$0] ?? "ID \($0)" } ?? "Не указан" }
                let parties = local.operationKind == .craft || local.operationKind == .upgrade ? "" : "\(name(people[0])) → \(name(people[1]))\n"
                return .init(id: local.identifier, title: operation + " · " + title, subtitle: parties + formatter.string(from: Date(timeIntervalSince1970: TimeInterval(local.date))), gift: local)
            }
            guard history else { return rows }
            let queue = self.scheduledGifts
            let remaining = Dictionary(grouping: queue.compactMap { $0.series?.id }, by: { $0 })
            var seen = Set<String>()
            var scheduled: [VisualGramListRow] = []
            for item in queue {
                let date = formatter.string(from: Date(timeIntervalSince1970: TimeInterval(item.deliveryDate)))
                if let series = item.series {
                    guard seen.insert(series.id).inserted else { continue }
                    let sent = max(0, series.count - (remaining[series.id]?.count ?? 0))
                    scheduled.append(.init(id: "series:" + series.id, title: "Серия · \(sent) из \(series.count)", subtitle: "Интервал · \(series.interval) с\n\(date)", gift: item.gift))
                } else {
                    let title: String
                    switch item.gift.gift { case let .unique(gift): title = "\(gift.title) #\(gift.number)"; case let .generic(gift): title = gift.title ?? "Подарок" }
                    scheduled.append(.init(id: "pending:" + item.id, title: title, subtitle: date, gift: item.gift))
                }
            }
            return scheduled + rows
        }, reorder: { ids in VisualGramLocalAppearance.shared.saveGiftOrder(accountId: account, targetPeerId: target, identifiers: ids) }, open: { [weak self] id in
            guard let self, !browser.telegram, !id.hasPrefix("tg/") else { return }
            if id.hasPrefix("series:") { self.showPendingSeries(target: target, id: String(id.dropFirst(7))) }
            else if browser.history { self.openOperation(id) }
            else if let index = self.appearance.gifts.firstIndex(where: { $0.identifier == id }) { self.openGift(index: index) }
        }, edit: { [weak self] id in
            guard !browser.telegram, !id.hasPrefix("tg/") else { return }
            self?.editGiftDetails(id: id, history: browser.history)
        }, delete: { [weak self] id in
            guard !browser.telegram, !id.hasPrefix("tg/") else { return }
            let history = browser.history
            guard self?.canEditSelectedProfile() == true else { return }
            if id.hasPrefix("pending:") { VisualGramLocalAppearance.shared.cancelScheduledGift(id: String(id.dropFirst(8))) }
            else if history && id.hasPrefix("operation:collection:") {
                DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                    let result = VisualGramLocalAppearance.shared.cancelGiftOperation(accountId: account, targetPeerId: target, identifier: id)
                    DispatchQueue.main.async {
                        switch result {
                        case .success: break
                        case .dependentOperation: self?.message("Часть подарков удалена, передана или использована. Сначала отмени связанные операции. Коллекция осталась без изменений.")
                        default: self?.message("Не удалось отменить копирование. Проверь историю и повтори попытку.")
                        }
                    }
                }
            }
            else if history {
                switch VisualGramLocalAppearance.shared.cancelGiftOperation(accountId: account, targetPeerId: target, identifier: id) {
                case .success: break
                case .legacyUnavailable: self?.message("Эта запись создана старой версией без снимка для отмены. Точно восстановить её состояние невозможно; запись не удалена.")
                case .dependentOperation: self?.message("Подарок уже изменён, передан или использован в следующей операции. Сначала отмени более позднюю операцию.")
                case .balanceChanged: self?.message("Для отмены недостаточно текущего баланса либо изменились данные покупки. Сначала отмени зависимые покупки.")
                default: self?.message("Операция недоступна или её данные изменились. Ничего не отменено.")
                }
            } else { VisualGramLocalAppearance.shared.removeLocalGifts(accountId: account, targetPeerId: target, identifiers: [id]) }
        }))
    }

    private func operation(_ id: String, history: Bool) -> VisualGramGift? {
        if id.hasPrefix("pending:") { return self.scheduledGifts.first(where: { $0.id == String(id.dropFirst(8)) })?.gift }
        return history ? VisualGramLocalAppearance.giftOperations(in: self.appearance).first(where: { $0.identifier == id }) : self.appearance.gifts.first(where: { $0.identifier == id && $0.isHistoryOnly != true && $0.direction == .received })
    }

    private func openOperation(_ id: String) {
        guard let local = self.operation(id, history: true) else { return }
        if id.hasPrefix("pending:") { self.editGiftDetails(id: id, history: true); return }
        let participants = self.operationParticipants(local)
        let ids = Set(participants.compactMap { $0 })
        let target = self.targetPeerId
        self.loadOperationNames(ids: ids) { [weak self] names in
            guard let self else { return }
            let name: (Int64?) -> String = { id in id.map { names[$0] ?? "ID \($0)" } ?? "Не указан" }
            var rows: [VisualGramListRow] = []
            let formatter = DateFormatter(); formatter.dateFormat = "dd.MM.yyyy HH:mm:ss"
            rows.append(.init(id: "event", title: self.operationTitle(local), subtitle: formatter.string(from: Date(timeIntervalSince1970: TimeInterval(local.date))), gift: nil))
            if local.operationKind == .craft || local.operationKind == .upgrade {
                rows.append(.init(id: "owner", title: "Профиль", subtitle: name(participants[1]), gift: nil))
            } else {
                rows.append(.init(id: "from", title: local.operationKind == .purchase ? "Покупатель" : "От кого", subtitle: name(participants[0]), gift: nil))
                rows.append(.init(id: "to", title: "Кому", subtitle: name(participants[1]), gift: nil))
            }
            func addGift(_ gift: StarGift, title: String, id: String) {
                let label: String
                switch gift { case let .unique(gift): label = "\(gift.title) #\(gift.number)"; case let .generic(gift): label = gift.title ?? "Подарок" }
                let preview = VisualGramGift(gift: gift, counterpartyId: nil, date: local.date, text: "")
                rows.append(.init(id: id, title: title, subtitle: label, gift: preview))
            }
            for (index, gift) in (local.operationInputs ?? []).enumerated() { addGift(gift, title: local.operationKind == .upgrade ? "До улучшения" : (local.operationKind == .transfer ? "Передан NFT" : "Использован NFT"), id: "input:\(index)") }
            if local.operationKind == .craft && local.operationEventId == nil {
                rows.append(.init(id: "legacy", title: "Старая запись", subtitle: "Полный состав и результат этой операции не сохранялись старой версией.", gift: nil))
                if local.isCrafted == true { addGift(local.gift, title: "Сохранённый результат", id: "result") }
            } else if local.operationKind == .craft && local.operationSucceeded == false {
                rows.append(.init(id: "failed", title: "Результат: неудача", subtitle: "Новый NFT не получен. Выбранные подарки израсходованы.", gift: nil))
            } else if local.operationKind != .transfer || (local.operationInputs ?? []).isEmpty { addGift(local.operationResult ?? local.gift, title: local.operationKind == .upgrade ? "После улучшения" : "Результат", id: "result") }
            if !local.text.isEmpty { rows.append(.init(id: "caption", title: "Подпись", subtitle: local.text, gift: nil)) }
            self.controller?.push(VisualGramListController(context: self.context, target: target, title: "Операция", rows: { rows }, reorder: nil, open: { _ in }, edit: { _ in }, delete: { _ in }, allowsEditing: false))
        }
    }

    private func editGiftDetails(id: String, history: Bool) {
        guard let local = self.operation(id, history: history) else { return }
        let target = self.targetPeerId
        let initialDate = id.hasPrefix("pending:") ? self.scheduledGifts.first(where: { $0.id == String(id.dropFirst(8)) })?.deliveryDate ?? local.date : local.date
        weak var details: ViewController?
        var fields = [(local.direction == .sent ? "Получатель: @юзернейм или ID" : "Отправитель: @юзернейм или ID", local.counterpartyId.map(String.init) ?? ""), ("Подпись", local.text)]
        if ((!history && local.direction == .received) || id.hasPrefix("pending:")), case .unique = local.gift {
            fields.append(("Владелец · адрес TON или duck.ton", local.tonOwnerAddress ?? ""))
        }
        let form = VisualGramDetailsController(context: self.context, title: "Данные подарка", fields: fields, date: initialDate, seconds: true, save: { [weak self] texts, date in
            guard let self, texts.count == fields.count else { return false }
            let address = texts.count == 3 ? texts[2].trimmingCharacters(in: .whitespacesAndNewlines) : nil
            if let address, !address.isEmpty, !VisualGramGift.validTonOwnerAddress(address) {
                self.message("Укажи адрес кошелька или домен вроде duck.ton. Чтобы убрать владельца, оставь поле пустым."); return false
            }
            let apply: (Int64?) -> Void = { [weak self] person in
                guard let self else { return }
                if id.hasPrefix("pending:") {
                    guard date > Int32(clamping: Int64(Date().timeIntervalSince1970)) else { self.message("Выбери время в будущем."); return }
                    var gift = local; gift.counterpartyId = person; gift.date = date; gift.text = texts[1]
                    if let address { gift.tonOwnerAddress = address.isEmpty ? nil : address }
                    VisualGramLocalAppearance.shared.editScheduledGift(id: String(id.dropFirst(8)), gift: gift, deliveryDate: date)
                } else {
                    guard VisualGramLocalAppearance.shared.editGiftDetails(accountId: self.context.account.peerId, targetPeerId: target, identifier: id, history: history, counterpartyId: person, date: date, text: texts[1], tonOwnerAddress: address) else { self.message("Запись изменилась или у получателя уже есть этот NFT."); return }
                }
                details?.dismiss()
            }
            if texts[0].isEmpty { apply(nil) }
            else { self.resolvePerson(texts[0]) { [weak self] peer in guard let peer else { self?.message("Пользователь не найден."); return }; apply(peer.id.toInt64()) } }
            return false
        })
        details = form; self.controller?.push(form)
    }

    private func openGift(index: Int) {
        guard self.appearance.gifts.indices.contains(index), self.controller != nil else { return }
        let local = self.appearance.gifts[index]
            let show: (EnginePeer?) -> Void = { [weak self] sender in
                guard let self else { return }
                let screen: GiftViewScreen
                if local.direction == .sent {
                    let subject: GiftViewScreen.Subject
                    switch local.displayGift(accountId: self.targetPeerId) {
                    case let .unique(gift): subject = .uniqueGift(gift, nil)
                    case let .generic(gift): subject = .soldOutGift(gift)
                    }
                    screen = GiftViewScreen(context: self.context, subject: subject, customAction: .init(title: "Удалить", action: { [weak self] in
                        guard let self else { return }
                        VisualGramLocalAppearance.shared.removeLocalGifts(accountId: self.context.account.peerId, targetPeerId: self.targetPeerId, identifiers: [local.identifier])
                    }))
                    screen.visualGramPreview = true
                } else {
                    screen = GiftViewScreen(context: self.context, subject: .profileGift(self.targetPeerId, local.profileGift(accountId: self.targetPeerId, sender: sender)))
                }
                self.controller?.push(screen)
            }
            if let senderId = local.counterpartyId {
                self.disposables.add((self.context.engine.data.get(TelegramEngine.EngineData.Item.Peer.Peer(id: EnginePeer.Id(senderId))) |> deliverOnMainQueue).start(next: show))
            } else { show(nil) }
    }

}

func visualGramAppearanceController(context: AccountContext, onOpen: (() -> Void)? = nil) -> ViewController {
    VisualGramActivation.shared.start(vendorIdentifier: UIDevice.current.identifierForVendor?.uuidString, isForeground: UIApplication.shared.applicationState != .background, activeNotification: UIApplication.didBecomeActiveNotification, backgroundNotification: UIApplication.didEnterBackgroundNotification)

    VisualGramActivation.shared.refresh()
    return duckGramSection(context: context, section: -1, target: context.account.peerId, title: "Мой профиль", onOpen: onOpen)
}

func duckGramSection(context: AccountContext, section: Int32, target: EnginePeer.Id, title: String, groupOnly: Bool = false, onOpen: (() -> Void)? = nil) -> ViewController {
    let actions = VisualGramAppearanceActions(context: context)
    actions.targetPeerId = target
    actions.targetTitle = title
    actions.activeSection.set(section)
    let peer: Signal<EnginePeer?, NoError> = section == -1 || section == 0 ? context.engine.data.subscribe(TelegramEngine.EngineData.Item.Peer.Peer(id: target)) : .single(nil)
    let signal = combineLatest(context.sharedContext.presentationData, VisualGramLocalAppearance.shared.ratingChanges(accountId: context.account.peerId, peerId: target), actions.expandedLists.get(), actions.activeSection.get(), actions.settingsRevision.get(), peer)
    |> deliverOnMainQueue
    |> map { presentationData, _, _, activeSection, _, profilePeer -> (ItemListControllerState, (ItemListNodeState, Any)) in
        let value = actions.appearance
        let canEdit = VisualGramLocalAppearance.shared.canEditProfile(accountId: context.account.peerId, targetPeerId: actions.targetPeerId)
        var entries: [VisualGramAppearanceEntry] = []
        func add(_ id: Int32, _ section: Int32, _ title: String, _ kind: VisualGramAppearanceEntry.Kind) {
            entries.append(VisualGramAppearanceEntry(stableId: id, section: section, title: title, kind: kind, theme: presentationData.theme))
        }
        if let warning = VisualGramLocalAppearance.shared.protectedStorageWarning {
            add(1001, -3, warning, .info)
        }
        let hasAccess = VisualGramActivation.shared.hasAccess
        let paidAccess = VisualGramActivation.shared.isPaidAccess
        if hasAccess, let profilePeer {
            let display = VisualGramLocalAppearance.shared.displayPeer(profilePeer, accountId: context.account.peerId) ?? profilePeer
            add(1002, -1, "Открыть профиль", .profile(display))
        }
        let giftCount = activeSection == -1 || activeSection == 1 ? value.gifts.lazy.filter { $0.direction == .received && $0.isHistoryOnly != true }.count : 0
        if activeSection == -1 || !hasAccess { add(1000, hasAccess ? 1 : 6, "Активация", .button(VisualGramActivation.shared.statusText)) }
        if !hasAccess { add(905, 7, "Руководство", .button("")) }
        if hasAccess {
            if activeSection == -1 {
                add(900, 0, "Мой профиль", .button(""))
                add(901, 0, "Подарки и NFT", .button(String(giftCount)))
                add(902, 0, "Деньги", .button(""))
                add(907, 0, "Каналы", .button(""))
                add(904, 0, "Деморежим. Подарки, балансы и операции не меняют реальные активы и платежи Telegram.", .info)
                add(9910, 1, "DuckGram", .button(""))
            } else if !canEdit && activeSection != 3 {
                add(9920, 0, "Оформлением этого профиля управляет владелец. Изменения доступны, если профиль не зарегистрирован в DuckGram или его синхронизация выключена.", .info)
            } else {
                switch activeSection {
            case 0:
                add(3, 0, "Верификация", .button(value.visualGramVerificationOrganization ?? "Выключена"))
                if groupOnly, case let .channel(channel)? = profilePeer, case .broadcast = channel.info {
                    add(2, 0, "Галочка Telegram", .toggle(value.verified))
                }
                if groupOnly { break }
                add(1, 0, "Telegram Premium", .toggle(value.premium))
                add(2, 0, "Галочка Telegram", .toggle(value.verified))
                add(4, 0, "Эмодзи-статус", .button(""))
                if value.overridesEmojiStatus == true { add(5, 0, "Убрать статус", .button("")) }
                add(11, 1, "Номер профиля", .button(value.phoneNumber.map { "+" + $0.name } ?? ""))
                add(12, 1, "Уровень", .button(value.ratingPlan.map { String($0.current(at: Int64(Date().timeIntervalSince1970)).level) } ?? "Настоящий"))
                if target == context.account.peerId {
                    add(18, 1, "Платные сообщения", .button(value.demoMessageStars.map { String($0) + " ★" } ?? "Выкл."))
                }
                add(804, 1, "Юзернеймы", .button(String(value.usernames.count)))
                add(803, 2, "Оформление", .button(""))
                if target == context.account.peerId {
                    add(7, 3, "Другие профили", .button(""))
                } else {
                    add(901, 3, "Подарки и NFT", .button(""))
                    add(902, 3, "Деньги", .button(""))
                    add(40, 4, "Сбросить оформление профиля", .destructive)
                }
            case 1:
                add(20, 0, target == context.account.peerId ? "Добавить себе" : "Добавить в профиль", .button(""))
                add(22, 0, "Отправить подарок", .button(""))
                add(25, 0, "Скопировать коллекцию", .button(""))
                add(27, 1, "Мои подарки", .button(String(giftCount)))
                if target == context.account.peerId && VisualGramLocalAppearance.usesLocalPins(value, references: []) {
                    add(28, 1, "Вернуть закрепления Telegram", .button(""))
                }
                let pending = VisualGramLocalAppearance.shared.appearance(accountId: context.account.peerId).scheduledGifts ?? []
                let queued = Set(pending.filter { $0.targetPeerId == target.toInt64() }.map { $0.series?.id ?? $0.id }).count
                add(26, 1, "История операций", .button(String((value.giftOperationHistory?.count ?? value.gifts.count) + queued)))
                add(850, 1, target == context.account.peerId ? "Во вкладке «Telegram» в «Моих подарках» можно скрыть оригинал у себя или передать его копию в DuckGram." : "В истории можно отменить копирование коллекции или изменить отложенную отправку.", .info)
            case 2:
                add(801, 0, "Звёзды", .button(value.stars.map(String.init) ?? "Настоящий баланс"))
                add(802, 0, "GRAM", .button(value.grams.map { VisualGramLocalAppearance.formatGrams($0) } ?? "Не задан"))
            case 3:
                add(9911, 0, "Режим призрака", .toggle(VisualGramLocalAppearance.shared.appearance(accountId: context.account.peerId).ghostMode ?? false))
                add(9921, 0, "Скрывает онлайн, набор текста и отметки о прочтении.", .info)
                add(9917, 97, "Синхронизация", .toggle(VisualGramCloudSync.shared.enabled))
                add(9914, 97, "Состояние синхронизации", .button(VisualGramCloudSync.shared.enabled ? "Вкл." : "Выкл."))
                add(905, 98, "Руководство", .button(""))
                add(9919, 98, "Поддержка", .button("@litlduck"))
                add(1000, 98, "Активация", .button(VisualGramActivation.shared.statusText))
                add(40, 102, "Сбросить оформление", .destructive)
            case 4, 5:
                let base: Int32 = activeSection == 4 ? 810 : 820
                add(base, 0, "Обычный подарок", .button(""))
                add(base + 1, 0, "NFT по ссылке", .button(""))
                add(base + 2, 0, "Создать NFT", .button(""))
            case 6:
                add(30, 0, "Баланс звёзд", .button(value.stars.map(String.init) ?? "Настоящий баланс"))
                add(31, 0, "Добавить операцию", .button(""))
                add(34, 0, "История операций", .button(""))
                if target == context.account.peerId && value.stars != nil { add(37, 1, "Статистика", .button("")) }
            case 7:
                add(32, 0, "Баланс GRAM", .button(value.grams.map { VisualGramLocalAppearance.formatGrams($0) } ?? "Не задан"))
                let walletLabel = value.gramDisplayAddress.map { String($0.prefix(5)) + "…" + String($0.suffix(5)) } ?? "Указать"
                add(33, 0, "Адрес TON", .button(walletLabel))
                add(38, 0, "Добавить операцию", .button(""))
                add(35, 0, "История операций", .button(""))
                add(36, 1, "Карточка GRAM в профиле", .toggle(value.hideProfileGramCard != true))
                add(851, 1, "Адрес используется для показа в деморежиме. Очисти поле, чтобы вернуть исходный адрес.", .info)
            case 8:
                if target == context.account.peerId { add(908, 0, "Profile V2", .toggle(value.profileV2Enabled ?? true)) }
                add(14, 1, "Цвета и фон профиля", .button(""))
                add(15, 1, "Часы работы", .button(""))
                add(16, 1, "Адрес", .button(""))
            case 9:
                add(10, 0, "Добавить NFT-юзернейм", .button(""))
                add(17, 0, "Скопировать юзернеймы", .button(""))
                add(13, 1, "Мои юзернеймы", .button(String(value.usernames.count)))
            default: break
                }
            }
        }
        if activeSection == -1 || activeSection == 3 || !hasAccess {
            if !paidAccess {
                add(9918, 99, "Получить пробный доступ", .button("@duckkgrambot"))
                add(9912, 99, "Купить доступ", .button(""))
                add(9913, 99, "Пробный доступ на 1 день. Покупай только в наших ботах. Звёзды — @duckkgrambot, СБП и крипта — @duckgrampaybot.", .info)
            }
        }
        let titles = [title, "Подарки и NFT", "Деньги", "DuckGram", target == context.account.peerId ? "Добавить себе" : "Добавить в профиль", "Отправить подарок", "Звёзды", "GRAM", "Оформление", "Юзернеймы"]
        entries.sort()
        let help: ItemListNavigationButton? = activeSection == -1 && hasAccess ? ItemListNavigationButton(content: .text("Помощь"), style: .regular, enabled: true, action: { [weak actions] in
            actions?.open(905)
        }) : nil
        let controllerState = ItemListControllerState(presentationData: ItemListPresentationData(presentationData), title: .text(activeSection == -1 ? "DuckGram" : titles[Int(activeSection)]), leftNavigationButton: nil, rightNavigationButton: help, backNavigationButton: ItemListBackButton(title: presentationData.strings.Common_Back))
        let listState = ItemListNodeState(presentationData: ItemListPresentationData(presentationData), entries: entries, style: .blocks, animateChanges: false)
        return (controllerState, (listState, actions))
    }
    let controller = ItemListController(context: context, state: signal)
    if let onOpen {
        controller.didAppear = { firstTime in
            if firstTime { onOpen() }
        }
    }
    actions.controller = controller
    return controller
}
