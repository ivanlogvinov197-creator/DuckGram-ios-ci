"""Wire the opt-in private-chat overlays after the standalone Premium editors."""
import shutil
from prepare_native import replace


def apply_premium_chat(root, project):
    modules = root / "submodules"
    core = modules / "TelegramCore/Sources"
    ui = modules / "TelegramUI"
    for name in ("VisualGramSharedChat.swift", "VisualGramSharedTodos.swift", "VisualGramChatDecorations.swift"):
        shutil.copyfile(project / "native" / name, core / name)

    # A chat-capable peer still reads the old emoji records on the same poll.
    # Only the pair in the active subscription may refresh or install a result.
    cache = core / "VisualGramEmojiSync.swift"
    replace(cache, "        if sync.emojiRefresh == nil {", """        if sync.emojiRefresh == nil {
            VisualGramSharedChat.shared.refetch = { [weak self] target in
                guard let self, let pair = self.subscriptions.keys.first(where: {
                    $0.account == target.account && $0.peer == target.peer
                }), let item = self.subscriptions[pair] else { return }
                self.fetch(pair, item, force: true)
            }""")
    replace(cache, "        if old?.key != value?.key", """        if value == nil {
            VisualGramSharedChat.shared.install(.init(account: pair.account, peer: pair.peer), key: nil, rows: nil)
        }
        if old?.key != value?.key""")
    replace(cache, "        VisualGramCloudSync.shared.requestEmoji(pair.account, peer: pair.peer, record: nil) {", """        let chat = VisualGramChatPair(account: pair.account, peer: pair.peer)
        let history = VisualGramSharedChat.shared.inventory(chat, window: item.window)
        VisualGramCloudSync.shared.requestEmoji(pair.account, peer: pair.peer, record: nil, history: history) {""")
    replace(cache, "            item.next = Date().addingTimeInterval(30)", """            item.next = Date().addingTimeInterval(reply["events"] == nil ? 10 : 30)
            let advanced = VisualGramSharedChat.shared.install(chat, key: key, rows: reply["events"] as? [[String: Any]],
                removed: reply["removed"] as? [Int32])
            if advanced && reply["more"] as? Bool == true { item.reload = true }""")

    # Synthetic rows use their own IDs within the existing display-only namespace.
    gifts = core / "VisualGramChatGifts.swift"
    replace(gifts, "previewIndex: VisualGramChatPreviewIndex? = nil) -> [EngineMessage]",
            "previewIndex: VisualGramChatPreviewIndex? = nil, showShared: Bool = false) -> [EngineMessage]")
    replace(gifts, "checklist: TelegramMediaTodo? = nil) {", "checklist: TelegramMediaTodo? = nil, sticker: TelegramMediaFile? = nil) {")
    replace(gifts, "        if let checklist { media.append(checklist) }", """        if let checklist { media.append(checklist) }
        if let sticker { media.append(sticker) }""")
    replace(gifts, "    guard peerId.namespace == Namespaces.Peer.CloudUser else { return result }", r'''    guard peerId.namespace == Namespaces.Peer.CloudUser else { return result }
    if showShared, let state = VisualGramSharedChat.shared.snapshot(ownId, peerId) {
        let taken = Set(result.map { $0.id.id })
        for event in state.events where includesDate(event.date) && !taken.contains(event.messageId) {
            let incoming = event.sender == state.pair.peer
            let author: Peer? = incoming ? chatPeer : ownPeer
            if event.kind == "todo", let media = state.media(event, account: ownId, peer: peerId) {
                appendMessage(identifier: "shared:\(event.id)", date: event.date, version: event.version,
                    incoming: incoming, author: author, messageId: event.messageId, checklist: media)
            } else if event.kind == "sticker", let id = event.body.file,
                      let file = VisualGramSharedChat.shared.sticker(state.pair, id: id) {
                appendMessage(identifier: "shared:\(event.id)", date: event.date, version: event.version,
                    incoming: incoming, author: author, messageId: event.messageId, sticker: file)
            }
        }
    }''')
    replace(core / "VisualGramPremiumTodos.swift", "Int32.random(in: 1 ..< Int32.max)", "Int32.random(in: 1 ..< 2_000_000_000)", 2)

    history = ui / "Sources/ChatHistoryEntriesForView.swift"
    replace(history, "        VisualGramPremiumEmoji.observe(accountId: context.account.peerId, peerId: peerId)", """        let window = VisualGramSharedChat.historyWindow(
            start: view.earlierId == nil ? nil : view.entries.first?.message.timestamp,
            end: view.laterId == nil ? nil : view.entries.last?.message.timestamp, allowed: showShared)
        VisualGramCloudSync.shared.observeEmojiChat(accountId: context.account.peerId.toInt64(), peerId: peerId.toInt64(), window: window)""")
    node = ui / "Sources/ChatHistoryListNode.swift"
    replace(node, "        let accountAndChatPeer = combineLatest(accountPeer, visualGramChatPeer)", """        let sharedChatAllowed: Signal<Bool, NoError>
        if subject == nil, tag == nil, mode == .bubbles, case let .peer(peerId) = chatLocation,
           peerId.namespace == Namespaces.Peer.CloudUser, peerId != context.account.peerId {
            sharedChatAllowed = context.engine.data.subscribe(TelegramEngine.EngineData.Item.Peer.IsBlocked(id: peerId))
            |> map { status -> Bool in
                if case let .known(blocked) = status { return !blocked }
                return false
            }
            |> distinctUntilChanged
        } else {
            sharedChatAllowed = .single(false)
        }
        let accountAndChatPeer = combineLatest(accountPeer, visualGramChatPeer, sharedChatAllowed)""")
    replace(node, "let (accountPeer, visualGramPeer) = accountAndChatPeer",
            "let (accountPeer, visualGramPeer, showShared) = accountAndChatPeer")
    replace(node, "                    visualEmojiHistory: visualEmojiHistory,",
            "                    visualEmojiHistory: visualEmojiHistory,\n                    showShared: showShared,")
    replace(history, "    visualEmojiHistory: VisualGramEmojiHistory? = nil,",
            "    visualEmojiHistory: VisualGramEmojiHistory? = nil,\n    showShared: Bool = false,")
    replace(history, "            throughTimestamp: view.laterId == nil ? nil : view.entries.last?.message.timestamp\n        )",
            "            throughTimestamp: view.laterId == nil ? nil : view.entries.last?.message.timestamp,\n            showShared: showShared\n        )")
    replace(history, "    var visualEmojiMessages: [MessageId: Message] = [:]", """    var visualChat: VisualGramChatDecorations?
    var visualEmojiMessages: [MessageId: Message] = [:]""")
    replace(history, "        visualEmojiMessages = visualEmojiHistory.decorate", """        if showShared {
            visualChat = VisualGramChatDecorations(account: context.account.peerId, peer: peerId, messages: view.entries.map { $0.message }, engine: context.engine, realPremium: context.isPremium)
        }
        visualEmojiMessages = visualEmojiHistory.decorate""")
    replace(history, """        if let localReactions {
            message = localReactions.render(message)
        }""", """        if let localReactions, visualChat?.overridesLocal(message.id) != true {
            message = localReactions.render(message)
        }
        if let visualChat { message = visualChat.render(message) }""")

    reactions = core / "VisualGramPremiumReactions.swift"
    replace(reactions, "    private static func reaction(_ key:", "    static func reaction(_ key:")
    replace(reactions, "        var selected = self.choices[id] ?? []", """        let shared = VisualGramSharedChat.shared.snapshot(self.account, message.id.peerId)
        let digest = shared?.anchor(message, account: self.account)
        var selected = self.choices[id] ?? []
        if let shared, let digest { selected = VisualGramSharedChat.shared.selection(shared, key: digest) }""")
    replace(reactions, """        VisualGramLocalAppearance.shared.update(accountId: self.account) { state in
            var values = state.premiumReactionChoices""", """        if let shared, let digest {
            VisualGramSharedChat.shared.select(shared, key: digest, values: selected)
            return true
        }
        VisualGramLocalAppearance.shared.update(accountId: self.account) { state in
            var values = state.premiumReactionChoices""")
    hook_stickers(ui)
    hook_todos(ui)
    hook_effects(modules, core, ui)


def hook_stickers(ui):
    keyboard = ui / "Components/ChatEntityKeyboardInputNode/Sources/ChatEntityKeyboardInputNode.swift"
    replace(keyboard, "                        if file.isPremiumSticker && !hasPremium {", """                        if file.isPremiumSticker && !hasPremium {
                            if VisualGramSharedChat.shared.canSend(context.account.peerId, chatPeerId) {
                                let _ = interaction.sendSticker(.standalone(media: file), false, false, nil, false, view, rect, layer, [])
                                return
                            }""")
    controller = ui / "Sources/ChatController.swift"
    marker = "            if fileReference.media.isPremiumSticker, !strongSelf.context.isPremium, VisualGramLocalAppearance.shared.hasVisualPremium(accountId: strongSelf.context.account.peerId) {"
    replace(controller, marker, marker + """
                let state = strongSelf.presentationInterfaceState
                if !schedule, !state.peerIsBlocked, state.subject == nil, state.sendPaidMessageStars == nil, state.slowmodeState == nil,
                   state.interfaceState.replyMessageSubject == nil, state.interfaceState.editMessage == nil,
                   state.interfaceState.forwardMessageIds == nil, case let .peer(id) = strongSelf.chatLocation,
                   let user = state.renderedPeer?.peer as? TelegramUser, user.id == id, user.botInfo == nil,
                   VisualGramSharedChat.shared.sendSticker(account: strongSelf.context.account.peerId, peer: id, file: fileReference.media, failure: { [weak self] in
                       self?.showSharedChatFailure()
                   }) {
                    strongSelf.chatDisplayNode.historyNode.scrollToEndOfHistory()
                    return true
                }""")
    menu = ui / "Sources/Chat/ChatControllerOpenMessageContextMenu.swift"
    replace(menu, """        } else {
            menuItems = [.action(delete)]
        }""", """        } else if let mine = VisualGramSharedChat.shared.owner(account: self.context.account.peerId, message: message.id) {
            guard mine else { return }
            menuItems = [.action(ContextMenuActionItem(text: self.presentationData.strings.Conversation_ContextMenuDelete, textColor: .destructive, icon: { theme in
                generateTintedImage(image: UIImage(bundleImageName: "Chat/Context Menu/Delete"), color: theme.contextMenu.destructiveColor)
            }, action: { [weak self] _, finish in
                finish(.default)
                guard let self else { return }
                if !VisualGramSharedChat.shared.remove(account: self.context.account.peerId, message: message.id, expected: message._asMessage().stableVersion, failure: { [weak self] in self?.showSharedChatFailure() }) {
                    self.showSharedChatFailure()
                }
            }))]
        } else {
            menuItems = [.action(delete)]
        }""")


def hook_todos(ui):
    controller = ui / "Sources/ChatController.swift"
    attachment = ui / "Sources/ChatControllerOpenAttachmentMenu.swift"
    menu = ui / "Sources/Chat/ChatControllerOpenMessageContextMenu.swift"
    failure = "{ [weak self] in self?.showChecklistSaveFailure() }"
    replace(attachment, "    func showChecklistSaveFailure() {", '''    func showSharedChatFailure() {
        self.present(textAlertController(context: self.context, title: nil, text: "Не удалось обновить чат. Проверьте синхронизацию и попробуйте ещё раз.", actions: [
            TextAlertAction(type: .defaultAction, title: self.presentationData.strings.Common_OK, action: {})
        ]), in: .window(.root))
    }

    func showChecklistSaveFailure() {''')
    replace(attachment, """        let account = self.context.account.peerId
        let controller = ComposeTodoScreen(""", """        let account = self.context.account.peerId
        let owner = VisualGramSharedChat.shared.owner(account: account, message: message.id)
        guard owner != false else { return }
        let controller = ComposeTodoScreen(""")
    replace(attachment, """VisualGramLocalAppearance.shared.saveVisualChecklist(account: account, peer: peer.id, todo: next,
                          replacing: message.id, expected: message._asMessage().stableVersion)""", """VisualGramSharedChat.shared.save(account: account, peer: peer.id, todo: next,
                          replacing: message.id, expected: message._asMessage().stableVersion, share: owner == true, failure: """ + failure + ")")
    replace(attachment, """        return ComposeTodoScreen(
            context: self.context,
            initialData: ComposeTodoScreen.initialData(
                context: self.context, localOnly: useLocalChecklist""", """        let shareList = useLocalChecklist && !self.presentationInterfaceState.peerIsBlocked && VisualGramSharedChat.shared.canSend(self.context.account.peerId, peer.id)
        return ComposeTodoScreen(
            context: self.context,
            initialData: ComposeTodoScreen.initialData(
                context: self.context, localOnly: useLocalChecklist""")
    replace(attachment, "VisualGramLocalAppearance.shared.saveVisualChecklist(account: self.context.account.peerId, peer: peer.id, todo: todo)",
            "(!shareList || !self.presentationInterfaceState.peerIsBlocked), VisualGramSharedChat.shared.save(account: self.context.account.peerId, peer: peer.id, todo: todo, share: shareList, failure: " + failure + ")")
    replace(controller, """VisualGramLocalAppearance.shared.checkVisualTask(
                    account: self.context.account.peerId, message: messageId, task: itemId, checked: value
""", """VisualGramSharedChat.shared.check(
                    account: self.context.account.peerId, message: messageId, task: itemId, checked: value, failure: """ + failure + "\n")
    replace(menu, "        if let taskId, store.hasVisualPremium(accountId: account) {", """        let owner = VisualGramSharedChat.shared.owner(account: account, message: message.id)
        if let taskId, owner != nil || store.hasVisualPremium(accountId: account) {""")
    replace(menu, "        if store.hasVisualPremium(accountId: account) {", """        if owner == false { return items }
        if store.hasVisualPremium(accountId: account) {""")
    replace(menu, "store.checkVisualTask(account: account, message: message.id, task: taskId, checked: !checked)",
            "VisualGramSharedChat.shared.check(account: account, message: message.id, task: taskId, checked: !checked, failure: " + failure + ")")
    for task in ["", ", task: taskId"]:
        replace(menu, "store.deleteVisualChecklist(account: account, message: message.id" + task + ")",
                "VisualGramSharedChat.shared.remove(account: account, message: message.id, expected: message._asMessage().stableVersion" + task + ", failure: " + failure + ")")
    replace(menu, "            menuItems = self.localChecklistMenu(message: message, todo: todo, taskId: taskId)",
            "            menuItems = self.localChecklistMenu(message: message, todo: todo, taskId: taskId)\n            if menuItems.isEmpty { return }")


def hook_effects(modules, core, ui):
    # Only the normal and silent text paths carry an out-of-band selection.
    # Never write a premium effect into Telegram's draft or outgoing attributes.
    params = modules / "AccountContext/Sources/AccountContext.swift"
    replace(params, "public struct ChatSendMessageActionSheetControllerSendParameters {",
            "public struct ChatSendMessageActionSheetControllerSendParameters {\n    public var visualEffectId: Int64? = nil")
    sheet = modules / "ChatSendMessageActionUI/Sources/ChatSendMessageContextScreen.swift"
    replace(sheet, ' ? "Эффекты Premium — только предпросмотр" :', ' ? "Эффекты Premium в DuckGram" :')
    for mode, spaces in [("generic", 12), ("silently", 28)]:
        indent = " " * spaces
        target = "\n" + indent + "component.sendMessage(." + mode + ", sendParameters)"
        replace(sheet, target, "\n" + indent + """var parameters = sendParameters
""" + indent + """if let selected = self.selectedMessageEffect, selected.isPremium, !component.context.isPremium,
""" + indent + """   VisualGramLocalAppearance.shared.hasVisualPremium(accountId: component.context.account.peerId) {
""" + indent + """    parameters.visualEffectId = selected.id
""" + indent + """}
""" + indent + "component.sendMessage(." + mode + ", parameters)")
    interaction = ui / "Components/ChatControllerInteraction/Sources/ChatControllerInteraction.swift"
    replace(interaction, "public final class ChatSendMessageEffect {\n    public let id: Int64", """public final class ChatSendMessageEffect {
    public let id: Int64
    public private(set) var visualOnly = false

    public init(visualId: Int64) {
        self.id = visualId
        self.visualOnly = true
    }""")
    node = ui / "Sources/ChatControllerNode.swift"
    for path in [ui / "Sources/Chat/ChatMessageDisplaySendMessageOptions.swift", node]:
        for before in ["sendCurrentMessage(true, ", "sendCurrentMessage(false, "] + (["let messageEffect = "] if path == node else []):
            value = "parameters?.effect.flatMap(ChatSendMessageEffect.init)"
            replace(path, before + value, before + "parameters?.visualEffectId.map { ChatSendMessageEffect(visualId: $0) } ?? " + value)
    replace(ui / "Sources/ChatController.swift", "self.sendMediaRecording(silentPosting: silentPosting, messageEffect: messageEffect)",
            "self.sendMediaRecording(silentPosting: silentPosting, messageEffect: messageEffect?.visualOnly == true ? nil : messageEffect)")
    replace(node, "            if !messages.isEmpty, let messageEffect {",
            "            if !messages.isEmpty, let messageEffect, !messageEffect.visualOnly {")
    marker = "                        messages[messages.count - 1] = messages[messages.count - 1].withUpdatedCorrelationId(correlationId)"
    replace(node, marker, marker + """
                        if let messageEffect, messageEffect.visualOnly, messages.count == 1,
                           scheduleTime == nil, !postpone, !self.chatPresentationInterfaceState.peerIsBlocked, self.chatPresentationInterfaceState.subject == nil,
                           self.chatPresentationInterfaceState.sendPaidMessageStars == nil,
                           case let .peer(peer) = self.chatPresentationInterfaceState.chatLocation {
                            VisualGramChatEffects.reserve(account: self.context.account.peerId, peer: peer, correlation: correlationId, effect: messageEffect.id)
                        }""")
    emoji = core / "VisualGramPremiumEmoji.swift"
    replace(emoji, "        guard !account.isPremium, account.id != peer,", """        VisualGramChatEffects.enqueue(message, account: account, peer: peer, random: randomId)
        guard !account.isPremium, account.id != peer,""")
    replace(emoji, """        lock.lock()
        let item = pending.removeValue(forKey: info.uniqueId)""", """        VisualGramChatEffects.delivered(account: account, message: outgoing, random: info.uniqueId, date: date, text: text)
        lock.lock()
        let item = pending.removeValue(forKey: info.uniqueId)""")
