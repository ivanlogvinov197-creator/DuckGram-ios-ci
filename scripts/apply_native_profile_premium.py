"""Limit the visual Premium route to client-owned settings and draft previews."""
import shutil
from textwrap import indent

from prepare_native import replace


def _component(ui, name):
    return ui / "Components" / "Settings" / name / "Sources" / (name + ".swift")


def _local_route(path):
    # Snapshot which backend this screen belongs to. Disabling the feature
    # while editing must never turn a local save into an account update.
    replace(path, "    let visualGramTarget: EnginePeer.Id?\n", """    let visualGramTarget: EnginePeer.Id?
    let requiresVisualPremium: Bool
""")
    replace(path, "        self.visualGramTarget = visualGramTarget\n", """        self.requiresVisualPremium = visualGramTarget == nil
        self.visualGramTarget = visualGramTarget ?? VisualGramLocalAppearance.shared.visualPremiumTarget(accountId: context.account.peerId, realPremium: context.isPremium)
""")


def _appearance(ui):
    screen = ui / "Components/Settings/PeerNameColorScreen/Sources/UserApperanceScreen.swift"
    _local_route(screen)
    replace(screen, "if let gift = selectedGift, let resellAmounts = gift.resellAmounts,",
            "if component.visualGramTarget == nil, let gift = selectedGift, let resellAmounts = gift.resellAmounts,")
    replace(screen, "VisualGramLocalAppearance.shared.update(accountId: component.context.account.peerId, targetPeerId: target) {",
            "let saved = VisualGramLocalAppearance.shared.saveVisualProfile(target: target, requiresPremium: component.requiresVisualPremium) {")
    replace(screen, """                    $0.overridesEmojiStatus = true; $0.emojiStatus = resolvedState.emojiStatus
                }
                environment.controller()?.dismiss()""", """                    if resolvedState.changes.contains(.emojiStatus) {
                        $0.overridesEmojiStatus = true
                        $0.emojiStatus = resolvedState.emojiStatus
                    }
                }
                guard saved else {
                    HapticFeedback().impact(.heavy)
                    return
                }
                environment.controller()?.dismiss()""")


def _statuses(ui):
    settings = ui / "Components/PeerInfo/ProfileScreen/Sources/Settings"
    legacy = ui / "Components/PeerInfo/PeerInfoScreen/Sources"
    replace(legacy / "PeerInfoSettingsItems.swift", "if case let .user(peer) = data.peer, peer.isPremium {",
            "if case let .user(peer) = data.peer, peer.isPremium || VisualGramLocalAppearance.shared.hasVisualPremium(accountId: context.account.peerId) {")
    replace(legacy / "PeerInfoProfileItems.swift", "if context.isPremium {\n                        entities = generateTextEntities(note.text,",
            "if context.isPremium || VisualGramLocalAppearance.shared.hasVisualPremium(accountId: context.account.peerId) {\n                        entities = generateTextEntities(note.text,")
    replace(settings.parent / "ProfileScreen.swift", """    public func openEmojiStatusSetup() {
        // slice 7: own profile.
    }""", """    public func openEmojiStatusSetup() {
        guard let page = self.pageView, let peer = self.currentData?.peer, peer.id == self.context.account.peerId,
              VisualGramLocalAppearance.shared.hasVisualPremium(accountId: peer.id) else { return }
        let anchor: UIView = page.core.headerView.badgeView ?? page.core.headerView
        self.actionRouter.perform(.openPremiumIntro(emojiStatusFileId: peer.emojiStatus?.fileId, overPhoto: false), source: .row("badge", anchor))
    }""")
    for expression in ["f.isPremium = user.isPremium", "f.contextIsPremium = context.isPremium"]:
        replace(settings / "SettingsRowViews.swift", expression + "\n",
                expression + " || VisualGramLocalAppearance.shared.hasVisualPremium(accountId: context.account.peerId)\n")
    header = settings.parent / "Actions/ProfileHeaderTapHandler.swift"
    replace(header, "import TelegramCore\n", """import TelegramCore
import EmojiStatusSelectionComponent
import EntityKeyboard
import TelegramStringFormatting
import TelegramPresentationData
""")
    # Keep the picker, timer and selected file identical to Settings.
    picker = (settings / "SettingsHeaderTaps.swift").read_text(encoding="utf-8")
    start = picker.index("        let presentationData =", picker.index("func openEmojiStatusPicker("))
    picker = picker[start:picker.index("        controller.pushController =", start)]
    picker = picker.replace("        self.emojiStatusSelectionController?.dismiss()\n", "")
    picker = picker.replace("if let peer = self.currentData?.peer, let emojiStatus = peer.emojiStatus", "if let emojiStatus = peer.emojiStatus")
    if "self." in picker:
        raise RuntimeError("Review upstream status picker state before reusing it in Profile")
    replace(header, "        self.lastPremiumIntroTimestamp = now\n", """        self.lastPremiumIntroTimestamp = now
        if peer.id == context.account.peerId, let sourceView, let host = environment.controller,
           VisualGramLocalAppearance.shared.hasVisualPremium(accountId: peer.id) {
""" + indent(picker, "    ") + """            controller.pushController = { [weak environment] screen in environment?.push(screen) }
            host.present(controller, in: .window(.root))
            return
        }
""")
    pager = ui / "Components/EntityKeyboard/Sources/EmojiPagerContentSignals.swift"
    replace(pager, "        let emojiItems: Signal<EmojiPagerContentComponent, NoError> = combineLatest(", """        let localProfilePremium = (subject == .status || subject == .backgroundIcon || subject == .profilePhoto)
            && VisualGramLocalAppearance.shared.hasVisualPremium(accountId: context.account.peerId)
        let emojiItems: Signal<EmojiPagerContentComponent, NoError> = combineLatest(""")
    replace(pager, "forceHasPremium ? .single(true) : hasPremium(context:",
            "(forceHasPremium || localProfilePremium) ? .single(true) : hasPremium(context:")
    replace(pager, "                if let uniqueGifts, !uniqueGifts.items.isEmpty {", """                var statusGifts: [StarGift.UniqueGift] = []
                var seenSlugs = Set<String>()
                if localProfilePremium {
                    for item in VisualGramLocalAppearance.shared.appearance(accountId: context.account.peerId).gifts {
                        guard item.direction == .received, item.isHistoryOnly != true, case let .unique(gift) = item.gift,
                              seenSlugs.insert(gift.slug).inserted else { continue }
                        statusGifts.append(gift)
                    }
                }
                if let uniqueGifts {
                    for entry in uniqueGifts.items {
                        guard let gift = entry.contents.get(RecentStarGiftItem.self)?.starGift,
                              seenSlugs.insert(gift.slug).inserted else { continue }
                        statusGifts.append(gift)
                    }
                }
                if !statusGifts.isEmpty {""")
    replace(pager, """                    for item in uniqueGifts.items {
                        guard let item = item.contents.get(RecentStarGiftItem.self) else {
                            continue
                        }
                        guard let animationData = EntityKeyboardAnimationData(gift: item.starGift) else {""",
            """                    for statusGift in statusGifts {
                        guard let animationData = EntityKeyboardAnimationData(gift: statusGift) else {""")
    replace(pager, "                            itemGift: item.starGift,", "                            itemGift: statusGift,")
    selection = ui / "Components/EmojiStatusSelectionComponent/Sources/EmojiStatusSelectionComponent.swift"
    replace(selection, "return user.isPremium\n", "return user.isPremium || VisualGramLocalAppearance.shared.hasVisualPremium(accountId: context.account.peerId)\n")
    replace(selection, "if !self.context.isPremium || count < 3, let pushController = controller.pushController {",
            "if (!self.context.isPremium || count < 3), !self.visualStatus, let pushController = controller.pushController {")
    replace(selection, "\n        private let context: AccountContext\n", "\n        private let context: AccountContext\n        private let visualStatus: Bool\n")
    replace(selection, "\n            self.context = context\n",
            "\n            self.context = context\n            self.visualStatus = VisualGramLocalAppearance.shared.hasVisualPremium(accountId: context.account.peerId)\n")
    for action, name, count in [
        ("strongSelf", "setEmojiStatus", 1), ("strongSelf", "setStarGiftStatus", 1),
        ("self", "setEmojiStatus", 2), ("self", "setStarGiftStatus", 1)
    ]:
        replace(selection, "(" + action + ".context.engine.accountData." + name + "(",
                "(" + action + "." + name + "(", count)
    anchor = "        private func applyItem(groupId: AnyHashable, item: EmojiPagerContentComponent.Item?, isPreview: Bool) {"
    replace(selection, anchor, """        private func setEmojiStatus(file: TelegramMediaFile?, expirationDate: Int32?) -> Signal<Never, NoError> {
            if self.visualStatus {
                VisualGramLocalAppearance.shared.saveVisualProfile(target: self.context.account.peerId, requiresPremium: true) {
                    $0.overridesEmojiStatus = true
                    $0.emojiStatus = file.map { PeerEmojiStatus(content: .emoji(fileId: $0.fileId.id), expirationDate: expirationDate) }
                }
                return .complete()
            }
            return self.context.engine.accountData.setEmojiStatus(file: file, expirationDate: expirationDate)
        }

        private func setStarGiftStatus(starGift: StarGift.UniqueGift, expirationDate: Int32?) -> Signal<Never, NoError> {
            if self.visualStatus {
                let local = VisualGramLocalAppearance.shared
                if local.hasVisualPremium(accountId: self.context.account.peerId) {
                    _ = local.setLocalGiftStatus(accountId: self.context.account.peerId, gift: starGift, expirationDate: expirationDate)
                }
                return .complete()
            }
            return self.context.engine.accountData.setStarGiftStatus(starGift: starGift, expirationDate: expirationDate)
        }

""" + anchor)
    replace(ui / "Components/PeerInfo/PeerInfoVisualMediaPaneNode/Sources/PeerInfoGiftsPaneNode.swift", "if self.context.isPremium {",
            "if self.context.isPremium || VisualGramLocalAppearance.shared.hasVisualPremium(accountId: self.context.account.peerId) {")
    for path, width in [
        ("Components/ChatEntityKeyboardInputNode/Sources/ChatEntityKeyboardInputNode.swift", 40),
        ("Components/Chat/ChatTextInputPanelNode/Sources/ChatTextInputPanelNode.swift", 24),
        ("Sources/EmojisChatInputContextPanelNode.swift", 24),
    ]:
        suffix = "\n" + " " * width + "setStatus(file)"
        replace(ui / path, "if hasPremium {" + suffix, "if hasPremium || VisualGramLocalAppearance.shared.hasVisualPremium(accountId: context.account.peerId) {" + suffix)


def _business_profile(ui, premium):
    replace(premium, "        self.focusOnItemTag = focusOnItemTag\n", """        self.focusOnItemTag = focusOnItemTag
        let visualBusiness: Bool
        if case .business = mode, case let .accountContext(account) = screenContext {
            visualBusiness = VisualGramLocalAppearance.shared.visualPremiumTarget(accountId: account.account.peerId, realPremium: account.isPremium) != nil
        } else {
            visualBusiness = false
        }
""")
    replace(premium, "            forceHasPremium: forceHasPremium,\n", "            forceHasPremium: forceHasPremium || visualBusiness,\n")
    for name in ["Hours", "Location"]:
        screen = _component(ui, "Business" + name + "SetupScreen")
        _local_route(screen)
        replace(screen, "        self.initialValue = initialValue\n", """        if let target = visualGramTarget ?? VisualGramLocalAppearance.shared.visualPremiumTarget(accountId: context.account.peerId, realPremium: context.isPremium) {
            let value = VisualGramLocalAppearance.shared.appearance(accountId: context.account.peerId, targetPeerId: target)
            self.initialValue = value.overridesBusinessNAME == true ? value.businessNAME : initialValue
        } else {
            self.initialValue = initialValue
        }
""".replace("NAME", name))
        for value in (["businessHours", "nil"] if name == "Hours" else ["businessLocation"]):
            statement = "VisualGramLocalAppearance.shared.update(accountId: component.context.account.peerId, targetPeerId: target) { $0.enabled = true; $0.overridesBusinessNAME = true; $0.businessNAME = VALUE }".replace("NAME", name).replace("VALUE", value)
            new = statement.replace(".update(accountId: component.context.account.peerId, targetPeerId: target)", ".saveVisualProfile(target: target, requiresPremium: component.requiresVisualPremium)")
            if name == "Hours":
                replace(screen, statement, "return " + new)
            else:
                replace(screen, statement, "let saved = " + new + "\n                guard saved else { return }")
        for path, context in [
            ("ProfileScreen/Sources/Actions/ProfileMyProfileHandler.swift", "self.environment.context"),
            ("PeerInfoScreen/Sources/PeerInfoScreenBusinessActions.swift", "self.context"),
        ]:
            statement = f"let _ = {context}.engine.accountData.updateAccountBusiness{name}(business{name}: nil).startStandalone()"
            replace(ui / "Components/PeerInfo" / path, statement, """if let target = VisualGramLocalAppearance.shared.visualPremiumTarget(accountId: CTX.account.peerId, realPremium: CTX.isPremium) {
                _ = VisualGramLocalAppearance.shared.saveVisualProfile(target: target, requiresPremium: true) {
                    $0.overridesBusinessNAME = true
                    $0.businessNAME = nil
                }
            } else {
                NATIVE
            }""".replace("CTX", context).replace("NAME", name).replace("NATIVE", statement))


def _draft_route(path):
    """Bind backend before loading InitialData, not at save time."""
    name = path.stem
    declaration = f"    public final class InitialData: {name}InitialData {{\n"
    source = path.read_text(encoding="utf-8")
    start = source.index(declaration)
    end = source.index("\n    }", start)
    chunk = source[start:end]
    new = chunk.replace(declaration, declaration + "        fileprivate let visualBusiness: Bool\n")
    new = new.replace("init(", "init(visualBusiness: Bool,", 1).replace(") {\n", ") {\n            self.visualBusiness = visualBusiness\n", 1)
    replace(path, chunk, new)
    anchor = f"Data(context: AccountContext) -> Signal<{name}InitialData, NoError> {{\n"
    replace(path, anchor, anchor + """        let visualBusiness = VisualGramLocalAppearance.shared.visualPremiumTarget(accountId: context.account.peerId, realPremium: context.isPremium) != nil
""")
    replace(path, " InitialData(", " InitialData(visualBusiness: visualBusiness,", 2 if name == "ChatbotSetupScreen" else 1)
    replace(path, "    let initialData: " + name + ".InitialData\n", "    let initialData: " + name + ".InitialData\n    var visualBusiness: Bool { self.initialData.visualBusiness }\n")


def _business_drafts(ui):
    intro = _component(ui, "BusinessIntroSetupScreen")
    bot = _component(ui, "ChatbotSetupScreen")
    auto = _component(ui, "AutomaticBusinessMessageSetupScreen")
    quick = auto.parent / "QuickReplySetupScreen.swift"
    links = auto.parent / "BusinessLinksSetupScreen.swift"
    for path in (intro, bot, auto, quick, links):
        _draft_route(path)
    for path, field, value, native in [
        (intro, "intro", "intro", "updateBusinessIntro(intro: intro)"),
        (auto, "greeting", "greetingMessage", "updateBusinessGreetingMessage(greetingMessage: greetingMessage)"),
        (auto, "away", "awayMessage", "updateBusinessAwayMessage(awayMessage: awayMessage)"),
    ]:
        anchor = f"                let _ = component.context.engine.accountData.{native}.startStandalone()"
        replace(path, anchor, f"""                if component.visualBusiness {{
                    return VisualGramLocalAppearance.shared.saveBusinessDrafts(accountId: component.context.account.peerId) {{ $0.{field} = {value} }}
                }}
""" + anchor)
    replace(intro, "intro: value)", "intro: visualBusiness ? VisualGramLocalAppearance.shared.businessDrafts(accountId: context.account.peerId).intro : value)")
    replace(intro, "string: environment.strings.Business_Intro_CustomizeSectionHeader,",
            'string: component.visualBusiness ? "Предпросмотр в DuckGram" : environment.strings.Business_Intro_CustomizeSectionHeader,')
    replace(bot, "environment.strings.ChatbotSetup_Text, attributes:", 'component.visualBusiness ? "Настройки сохраняются как черновик. Бот не получает доступ к чатам." : environment.strings.ChatbotSetup_Text, attributes:')
    replace(bot, "        |> mapToSignal { connectedBot -> Signal<ChatbotSetupScreenInitialData, NoError> in",
            """        |> mapToSignal { remoteBot -> Signal<ChatbotSetupScreenInitialData, NoError> in
            let connectedBot = visualBusiness ? VisualGramLocalAppearance.shared.businessDrafts(accountId: context.account.peerId).bot : remoteBot""")
    replace(bot, """                let _ = component.context.engine.accountData.setAccountConnectedBot(bot: TelegramAccountConnectedBot(
                    id: peer.id,
                    recipients: recipients,
                    rights: self.botRights
                )).startStandalone()
            } else {
                let _ = component.context.engine.accountData.setAccountConnectedBot(bot: nil).startStandalone()
""", """                let bot = TelegramAccountConnectedBot(id: peer.id, recipients: recipients, rights: self.botRights)
                if component.visualBusiness {
                    return VisualGramLocalAppearance.shared.saveBusinessDrafts(accountId: component.context.account.peerId) { $0.bot = bot }
                }
                let _ = component.context.engine.accountData.setAccountConnectedBot(bot: bot).startStandalone()
            } else {
                if component.visualBusiness {
                    return VisualGramLocalAppearance.shared.saveBusinessDrafts(accountId: component.context.account.peerId) { $0.bot = nil }
                }
                let _ = component.context.engine.accountData.setAccountConnectedBot(bot: nil).startStandalone()
""")
    replace(auto, "            let (accountPeer, greetingMessage, awayMessage, businessHours) = data", """            let (accountPeer, remoteGreeting, remoteAway, remoteHours) = data
            let drafts = visualBusiness ? VisualGramLocalAppearance.shared.businessDrafts(accountId: context.account.peerId) : nil
            let localProfile = visualBusiness ? VisualGramLocalAppearance.shared.appearance(accountId: context.account.peerId) : nil
            let greetingMessage = visualBusiness ? drafts?.greeting : remoteGreeting
            let awayMessage = visualBusiness ? drafts?.away : remoteAway
            let businessHours = localProfile?.overridesBusinessHours == true ? localProfile?.businessHours : remoteHours""")
    replace(auto, "component.mode == .greeting ? environment.strings.BusinessMessageSetup_TextGreetingMessage : environment.strings.BusinessMessageSetup_TextAwayMessage, attributes:",
            'component.visualBusiness ? "Настройки сохраняются как черновик. Автоматическая отправка отключена." : (component.mode == .greeting ? environment.strings.BusinessMessageSetup_TextGreetingMessage : environment.strings.BusinessMessageSetup_TextAwayMessage), attributes:')
    _business_replies(auto, quick, ui / "Sources/ChatControllerOpenAttachmentMenu.swift")
    _business_links(links)


def _business_replies(auto, quick, attachment):
    for path, only_remote in [(auto, "true"), (quick, "false")]:
        initial = f"context.engine.accountData.shortcutMessageList(onlyRemote: {only_remote})"
        live = "component.context.engine.accountData.shortcutMessageList(onlyRemote: false)"
        replace(path, "            " + initial + "\n",
                "            (visualBusiness ? VisualGramLocalAppearance.shared.visualShortcutSignal(accountId: context.account.peerId) : " + initial + ")\n")
        replace(path, " = (" + live + "\n", " = ((component.visualBusiness ? VisualGramLocalAppearance.shared.visualShortcutSignal(accountId: component.context.account.peerId) : " + live + ")\n")
    replace(quick, "                self.keepUpdatedDisposable = component.context.engine.accountData.keepShortcutMessageListUpdated().startStrict()",
            """                if !component.visualBusiness {
                    self.keepUpdatedDisposable = component.context.engine.accountData.keepShortcutMessageListUpdated().startStrict()
                }""")
    replace(quick, "        private var component: QuickReplySetupScreenComponent?",
            """        private var component: QuickReplySetupScreenComponent?
        fileprivate var usesVisualBusiness: Bool? { self.component?.visualBusiness }""")
    replace(quick, "                self.context.engine.accountData.reorderMessageShortcuts(ids: tempOrder, completion: {})",
            """                guard let local = self.parentView?.usesVisualBusiness else { return }
                if local {
                    VisualGramLocalAppearance.shared.saveBusinessDrafts(accountId: self.context.account.peerId) { $0.reorderReplies(ids: tempOrder) }
                } else {
                    self.context.engine.accountData.reorderMessageShortcuts(ids: tempOrder, completion: {})
                }""")
    replace(quick, "                        component.context.engine.accountData.editMessageShortcut(id: id, shortcut: value)", """                        if component.visualBusiness {
                            VisualGramLocalAppearance.shared.saveBusinessDrafts(accountId: component.context.account.peerId) { drafts in
                                guard let index = drafts.replies.firstIndex(where: { $0.id == id }) else { return }
                                drafts.replies[index].shortcut = value
                            }
                        } else {
                            component.context.engine.accountData.editMessageShortcut(id: id, shortcut: value)
                        }""")
    replace(quick, "                        component.context.engine.accountData.deleteMessageShortcuts(ids: ids)", """                        if component.visualBusiness {
                            VisualGramLocalAppearance.shared.saveBusinessDrafts(accountId: component.context.account.peerId) { $0.deleteReplies(ids: ids) }
                        } else {
                            component.context.engine.accountData.deleteMessageShortcuts(ids: ids)
                        }""")
    # Never create a remote chat for a local shortcut. Both editors are in the same module.
    replace(quick, "                let shortcutType: ChatQuickReplyShortcutType", """                if component.visualBusiness {
                    presentVisualBusinessReply(controller: controller, accountId: component.context.account.peerId, shortcut: shortcut)
                    return
                }
                let shortcutType: ChatQuickReplyShortcutType""")
    replace(auto, "            let contents = AutomaticBusinessMessageSetupChatContents(", """            if component.visualBusiness {
                presentVisualBusinessReply(controller: self.environment?.controller(), accountId: component.context.account.peerId, shortcut: shortcutName)
                return
            }
            let contents = AutomaticBusinessMessageSetupChatContents(""")
    replace(quick, "final class QuickReplySetupScreenComponent: Component {", """func presentVisualBusinessReply(controller: UIViewController?, accountId: EnginePeer.Id, shortcut: String) {
    let visual = VisualGramLocalAppearance.shared
    let previous = visual.businessDrafts(accountId: accountId).replies.first(where: { $0.shortcut == shortcut })
    let alert = UIAlertController(title: "/" + shortcut, message: "Сохраните текст для последующей вставки в чат.", preferredStyle: .alert)
    alert.addTextField { field in
        field.text = previous?.text
        field.placeholder = "Сообщение"
    }
    alert.addAction(UIAlertAction(title: "Отмена", style: .cancel))
    alert.addAction(UIAlertAction(title: "Сохранить", style: .default, handler: { [weak alert] _ in
        guard let text = alert?.textFields?.first?.text, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        visual.saveBusinessDrafts(accountId: accountId) { $0.saveReply(shortcut: shortcut, text: String(text.prefix(4096))) }
    }))
    controller?.present(alert, animated: true)
}

final class QuickReplySetupScreenComponent: Component {""")
    replace(attachment, "                    self.context.engine.accountData.shortcutMessageList(onlyRemote: true) |> take(1)",
            """                    (VisualGramLocalAppearance.shared.visualPremiumTarget(accountId: context.account.peerId, realPremium: context.isPremium) != nil
                        ? VisualGramLocalAppearance.shared.visualShortcutSignal(accountId: context.account.peerId)
                        : self.context.engine.accountData.shortcutMessageList(onlyRemote: true)) |> take(1)""")
    replace(attachment, "if context.isPremium, shortcutMessageList.items.count > 0,",
            "if (context.isPremium || VisualGramLocalAppearance.shared.hasVisualPremium(accountId: context.account.peerId)), shortcutMessageList.items.count > 0,")
    replace(attachment, "                                strongSelf.interfaceInteraction?.sendShortcut(shortcutId)", """                                if shortcutId < 0 {
                                    let accountId = strongSelf.context.account.peerId
                                    guard let reply = VisualGramLocalAppearance.shared.businessDrafts(accountId: accountId).replies.first(where: { $0.id == shortcutId }) else { return }
                                    strongSelf.interfaceInteraction?.updateTextInputStateAndMode { current, mode in
                                        let range = current.selectionRange
                                        return (current.replacingFlatRange(NSRange(location: range.lowerBound, length: range.count), with: reply.text), mode)
                                    }
                                    return
                                }
                                strongSelf.interfaceInteraction?.sendShortcut(shortcutId)""")


def _business_links(path):
    replace(path, "environment.strings.Business_Links_Text, attributes:",
            'component.visualBusiness ? "Сохраняйте черновики сообщений. Публичные ссылки Telegram не создаются." : environment.strings.Business_Links_Text, attributes:')
    replace(path, "            let (peer, businessLinks) = data", """            let (peer, remoteLinks) = data
            let businessLinks = visualBusiness ? TelegramBusinessChatLinks(links: VisualGramLocalAppearance.shared.businessDrafts(accountId: context.account.peerId).links) : remoteLinks""")
    replace(path, """                self.linksDisposable = (component.context.engine.data.subscribe(
                    TelegramEngine.EngineData.Item.Peer.BusinessChatLinks(id: component.context.account.peerId)
                )
                |> deliverOnMainQueue)""", """                let linksSignal: Signal<TelegramBusinessChatLinks?, NoError>
                if component.visualBusiness {
                    let accountId = component.context.account.peerId
                    linksSignal = VisualGramLocalAppearance.shared.changes
                    |> map { _ -> TelegramBusinessChatLinks? in
                        return TelegramBusinessChatLinks(links: VisualGramLocalAppearance.shared.businessDrafts(accountId: accountId).links)
                    }
                } else {
                    linksSignal = component.context.engine.data.subscribe(TelegramEngine.EngineData.Item.Peer.BusinessChatLinks(id: component.context.account.peerId))
                }
                self.linksDisposable = (linksSignal
                |> deliverOnMainQueue)""")
    replace(path, "                self.refreshLinksDisposable = component.context.engine.accountData.refreshBusinessChatLinks().startStrict()", """                if !component.visualBusiness {
                    self.refreshLinksDisposable = component.context.engine.accountData.refreshBusinessChatLinks().startStrict()
                }""")
    replace(path, "        private func createLink() {", """        private func editVisualDraft(link: TelegramBusinessChatLinks.Link?) {
            guard let component = self.component, component.visualBusiness else { return }
            let accountId = component.context.account.peerId
            let editor = UIAlertController(title: "Черновик", message: "Ссылка Telegram не публикуется.", preferredStyle: .alert)
            editor.addTextField { field in
                field.text = link?.title
                field.placeholder = "Название"
            }
            editor.addTextField { field in
                field.text = link?.message
                field.placeholder = "Сообщение"
            }
            editor.addAction(UIAlertAction(title: "Отмена", style: .cancel))
            editor.addAction(UIAlertAction(title: "Сохранить", style: .default, handler: { [weak editor] _ in
                guard let fields = editor?.textFields, fields.count == 2, let text = fields[1].text,
                      !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
                let title = String((fields[0].text ?? "").prefix(80))
                let draft = TelegramBusinessChatLinks.Link(
                    url: link?.url ?? ("duckgram-local://draft/" + UUID().uuidString),
                    message: String(text.prefix(4096)), entities: [], title: title.isEmpty ? "Черновик" : title, viewCount: 0
                )
                VisualGramLocalAppearance.shared.saveBusinessDrafts(accountId: accountId) { value in
                    if let index = value.links.firstIndex(where: { $0.url == draft.url }) {
                        value.links[index] = draft
                    } else if link == nil {
                        value.links.insert(draft, at: 0)
                    }
                }
            }))
            self.environment?.controller()?.present(editor, animated: true)
        }

        private func createLink() {""")
    replace(path, "            if self.isCreatingLink {\n                return", """            if component.visualBusiness {
                self.editVisualDraft(link: nil)
                return
            }
            if self.isCreatingLink {
                return""")
    replace(path, "            let contents = BusinessLinkChatContents(", """            if component.visualBusiness {
                self.editVisualDraft(link: link)
                return
            }
            let contents = BusinessLinkChatContents(""")
    replace(path, "                    let _ = component.context.engine.accountData.deleteBusinessChatLink(url: url).startStandalone()", """                    if component.visualBusiness {
                        VisualGramLocalAppearance.shared.saveBusinessDrafts(accountId: component.context.account.peerId) { $0.links.removeAll { $0.url == url } }
                        return
                    }
                    let _ = component.context.engine.accountData.deleteBusinessChatLink(url: url).startStandalone()""")
    replace(path, "            environment.controller()?.present(component.context.sharedContext.makeShareScreen(context: component.context, params: ShareControllerParams(subject: .url(link.url),", """            if component.visualBusiness {
                let alert = UIAlertController(title: "Черновик", message: "Публичной ссылки пока нет. Можно скопировать текст сообщения.", preferredStyle: .alert)
                alert.addAction(UIAlertAction(title: "Отмена", style: .cancel))
                alert.addAction(UIAlertAction(title: "Скопировать", style: .default) { _ in UIPasteboard.general.string = link.message })
                environment.controller()?.present(alert, animated: true)
                return
            }
            environment.controller()?.present(component.context.sharedContext.makeShareScreen(context: component.context, params: ShareControllerParams(subject: .url(link.url),""")


def _premium_privacy(modules):
    base = modules / "SettingsUI/Sources/Privacy and Security"
    main = base / "PrivacyAndSecurityController.swift"
    incoming = base / "IncomingMessagePrivacyScreen.swift"
    selective = base / "SelectivePrivacySettingsController.swift"
    # Only the presented values change. The shared AccountPrivacySettings
    # promise remains authoritative and is reused when real settings are saved.
    replace(main, "    demoPrice: Int64?,\n", "    demoPrice: Int64?,\n    localDrafts: VisualGramBusinessDrafts?,\n")
    replace(main, "        let isPremium = accountPeer?.isPremium ?? false", """        let localDrafts = VisualGramLocalAppearance.shared.visualPremiumTarget(accountId: context.account.peerId, realPremium: context.isPremium || accountPeer?.isPremium == true).map {
            VisualGramLocalAppearance.shared.businessDrafts(accountId: $0)
        }
        let isPremium = accountPeer?.isPremium == true || localDrafts != nil
        if localDrafts != nil { canAutoarchive = true }""")
    replace(main, ".demoMessageStars, presentationData: presentationData, state: state, privacySettings:", ".demoMessageStars, localDrafts: localDrafts, presentationData: presentationData, state: state, privacySettings:")
    replace(main, "isPremium ? privacySettings.voiceMessages :", "isPremium ? (localDrafts?.voiceRule?.setting ?? privacySettings.voiceMessages) :")
    replace(main, "            if !isPremium, let demoPrice, demoPrice > 0 {", """            if let requirePremium = localDrafts?.requirePremium {
                effectiveValue = requirePremium ? .requirePremium : .everybody
            }
            if !isPremium || localDrafts != nil, let demoPrice, demoPrice > 0 {""")
    replace(main, "automaticallyArchiveAndMuteNonContactsValue = privacySettings.globalSettings.automaticallyArchiveAndMuteNonContacts",
            "automaticallyArchiveAndMuteNonContactsValue = localDrafts?.archiveIncoming ?? privacySettings.globalSettings.automaticallyArchiveAndMuteNonContacts")
    replace(main, "entries.append(.autoArchiveInfo(presentationData.strings.PrivacySettings_AutoArchiveInfo))",
            'entries.append(.autoArchiveInfo(localDrafts != nil ? "Предпросмотр в DuckGram. Telegram не будет автоматически архивировать чаты." : presentationData.strings.PrivacySettings_AutoArchiveInfo))')
    replace(main, "    }, toggleArchiveAndMuteNonContacts: { archiveValue in", """    }, toggleArchiveAndMuteNonContacts: { archiveValue in
        if let target = VisualGramLocalAppearance.shared.visualPremiumTarget(accountId: context.account.peerId, realPremium: context.isPremium) {
            VisualGramLocalAppearance.shared.saveBusinessDrafts(accountId: target) { $0.archiveIncoming = archiveValue }
            return
        }""")

    replace(incoming, "    var initialValue = value\n", """    let visualPrivacy = demo && store.hasVisualPremium(accountId: context.account.peerId)
    var initialValue = value
    if visualPrivacy, let required = store.businessDrafts(accountId: context.account.peerId).requirePremium {
        initialValue = required ? .requirePremium : .everybody
    }
""")
    replace(incoming, "        if let accountPeer, accountPeer.isPremium {", "        if visualPrivacy || accountPeer?.isPremium == true {")
    replace(incoming, "    case footer(value: GlobalPrivacySettings.NonContactChatsPrivacy)", "    case footer(value: GlobalPrivacySettings.NonContactChatsPrivacy, visualPrivacy: Bool)")
    replace(incoming, "case let .footer(value):", "case let .footer(value, visualPrivacy):")
    replace(incoming, "text = presentationData.strings.Privacy_Messages_SectionFooter",
            'text = visualPrivacy ? "Только предпросмотр в DuckGram. Telegram по-прежнему принимает сообщения согласно настройкам аккаунта." : presentationData.strings.Privacy_Messages_SectionFooter')
    replace(incoming, "enableSetting: Bool, isPremium: Bool, demo: Bool, configuration:", "enableSetting: Bool, isPremium: Bool, demo: Bool, visualPrivacy: Bool, configuration:")
    replace(incoming, "isPremium: context.isPremium, demo: demo, configuration:", "isPremium: context.isPremium, demo: demo, visualPrivacy: visualPrivacy, configuration:")
    replace(incoming, ".footer(value: state.updatedValue)", ".footer(value: state.updatedValue, visualPrivacy: visualPrivacy)", 2)
    replace(incoming, "        entries.append(.info)\n", "        if !visualPrivacy { entries.append(.info) }\n")
    replace(incoming, "            guard updatedValue != initialValue else { return true }", """            guard updatedValue != initialValue else { return true }
            if visualPrivacy {
                if case let .paidMessages(amount) = updatedValue, !(1 ... 1000000).contains(amount.value) { return false }
                return store.saveVisualIncoming(accountId: context.account.peerId, value: updatedValue)
            }""")

    replace(selective, "private func selectivePrivacySettingsControllerEntries(presentationData:", "private func selectivePrivacySettingsControllerEntries(visualPrivacy: Bool, presentationData:")
    replace(selective, "entries: selectivePrivacySettingsControllerEntries(presentationData:", "entries: selectivePrivacySettingsControllerEntries(visualPrivacy: visualPrivacy, presentationData:")
    replace(selective, "    let isPremium = peer?.isPremium ?? false", "    let isPremium = visualPrivacy || peer?.isPremium == true")
    replace(selective, "settingInfoText = presentationData.strings.Privacy_VoiceMessages_CustomHelp",
            'settingInfoText = visualPrivacy ? "Предпросмотр в DuckGram. Получение голосовых сообщений в Telegram не меняется." : presentationData.strings.Privacy_VoiceMessages_CustomHelp')
    replace(selective, "settingInfoText = presentationData.strings.Privacy_Gifts_CustomHelp",
            'settingInfoText = visualPrivacy ? "Предпросмотр в DuckGram. Получение подарков в Telegram не меняется." : presentationData.strings.Privacy_Gifts_CustomHelp')
    replace(selective, """        if isEnabled {
            entries.append(.hideReadTime(presentationData.theme, presentationData.strings.Settings_Privacy_ReadTime, isEnabled, isEnabled && state.hideReadTimeEnabled == true))
            entries.append(.hideReadTimeInfo(presentationData.theme, presentationData.strings.Settings_Privacy_ReadTimeFooter))""", """        if visualPrivacy {
            entries.append(.hideReadTime(presentationData.theme, presentationData.strings.Settings_Privacy_ReadTime, true, state.hideReadTimeEnabled == true))
            entries.append(.hideReadTimeInfo(presentationData.theme, "Переключатель времени прочтения сохраняется только в DuckGram. Telegram продолжает применять свои правила."))
        } else if isEnabled {
            entries.append(.hideReadTime(presentationData.theme, presentationData.strings.Settings_Privacy_ReadTime, isEnabled, isEnabled && state.hideReadTimeEnabled == true))
            entries.append(.hideReadTimeInfo(presentationData.theme, presentationData.strings.Settings_Privacy_ReadTimeFooter))""")
    replace(selective, "    var initialEnableFor: [EnginePeer.Id: SelectivePrivacyPeer] = [:]", """    let store = VisualGramLocalAppearance.shared
    let visualPrivacy = store.visualPremiumTarget(accountId: context.account.peerId, realPremium: context.isPremium) != nil
    let drafts = visualPrivacy ? store.businessDrafts(accountId: context.account.peerId) : nil
    let localRule: VisualGramBusinessDrafts.PrivacyRule?
    if kind == .voiceMessages {
        localRule = drafts?.voiceRule
    } else if kind == .giftsAutoSave {
        localRule = drafts?.giftRule
    } else {
        localRule = nil
    }
    let current = localRule?.setting ?? current
    var initialEnableFor: [EnginePeer.Id: SelectivePrivacyPeer] = [:]""")
    replace(selective, "hideReadTimeEnabled: globalSettings?.hideReadTime, disallowedGifts: globalSettings?.disallowedGifts, showGiftButton: globalSettings?.displayGiftButton",
            "hideReadTimeEnabled: drafts?.hideReadTime ?? globalSettings?.hideReadTime, disallowedGifts: drafts?.giftRestrictions ?? globalSettings?.disallowedGifts, showGiftButton: drafts?.showGiftButton ?? globalSettings?.displayGiftButton")
    replace(selective, "    let arguments = SelectivePrivacySettingsControllerArguments(context: context, updateType: { type in", """    var resolvedExceptions = true
    if let localRule, !localRule.allowed.isEmpty || !localRule.denied.isEmpty {
        resolvedExceptions = false
        let ids = Set((localRule.allowed + localRule.denied).map { EnginePeer.Id($0) })
        actionsDisposable.add((context.engine.data.get(EngineDataMap(ids.map(TelegramEngine.EngineData.Item.Peer.Peer.init)))
        |> deliverOnMainQueue).start(next: { peerMap in
            func exceptions(_ rawIds: [Int64]) -> [EnginePeer.Id: SelectivePrivacyPeer] {
                var result: [EnginePeer.Id: SelectivePrivacyPeer] = [:]
                for rawId in rawIds {
                    let id = EnginePeer.Id(rawId)
                    if let candidate = peerMap[id], let peer = candidate {
                        result[id] = SelectivePrivacyPeer(peer: peer, participantCount: nil)
                    }
                }
                return result
            }
            updateState { $0.withUpdatedEnableFor(exceptions(localRule.allowed)).withUpdatedDisableFor(exceptions(localRule.denied)) }
            resolvedExceptions = true
        }))
    }
    let arguments = SelectivePrivacySettingsControllerArguments(context: context, updateType: { type in""")
    replace(selective, "            let type: UpdateSelectiveAccountPrivacySettingsType", """            if visualPrivacy, kind == .voiceMessages || kind == .giftsAutoSave {
                guard resolvedExceptions else { return }
                store.saveBusinessDrafts(accountId: context.account.peerId) { drafts in
                    let rule = VisualGramBusinessDrafts.PrivacyRule(settings)
                    if kind == .voiceMessages {
                        drafts.voiceRule = rule
                    } else {
                        drafts.giftRule = rule
                        drafts.giftRestrictions = disallowedGifts
                        drafts.showGiftButton = showGiftButton
                    }
                }
                return
            }
            if visualPrivacy, kind == .presence {
                if let hideReadTimeEnabled {
                    store.saveBusinessDrafts(accountId: context.account.peerId) { $0.hideReadTime = hideReadTimeEnabled }
                }
                // The ordinary last-seen editor remains a real Telegram setting.
                if settings == current { return }
            }
            let type: UpdateSelectiveAccountPrivacySettingsType""")
    replace(selective, "            if let _ = arguments.updateHideReadTime, let globalSettings {",
            "            if !visualPrivacy, let _ = arguments.updateHideReadTime, let globalSettings {")


def apply_profile_premium(root, project):
    modules = root / "submodules"
    ui = modules / "TelegramUI"
    shutil.copyfile(project / "native/VisualGramProfilePremium.swift", modules / "TelegramCore/Sources/VisualGramProfilePremium.swift")
    _appearance(ui)
    _statuses(ui)
    _business_profile(ui, modules / "PremiumUI/Sources/PremiumIntroScreen.swift")
    _business_drafts(ui)
    _premium_privacy(modules)
