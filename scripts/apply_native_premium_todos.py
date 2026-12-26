"""Keep local checklists separate from every Telegram send/edit path."""
import shutil

from prepare_native import replace


def apply_premium_todos(root, project):
    core = root / "submodules/TelegramCore/Sources"
    ui = root / "submodules/TelegramUI"
    shutil.copyfile(project / "native/VisualGramPremiumTodos.swift", core / "VisualGramPremiumTodos.swift")
    store = core / "VisualGramLocalAppearance.swift"
    # Both sides of the optimistic backup comparison use the same projected
    # profile. Restoring a backup cannot overwrite local lists or import them.
    replace(store, 'snapshot.map { ["own": $0] } ?? [:]', '''snapshot.map { value in
                var cloud = value
                cloud.premiumChecklists = nil
                return ["own": cloud]
            } ?? [:]''', expected=2)
    replace(store, '''            let updated = decoded["own"] ?? VisualGramAppearance()
''', '''            var updated = decoded["own"] ?? VisualGramAppearance()
            updated.premiumChecklists = snapshot?.premiumChecklists
''')
    replace(store, '''            var own = self.values[String(localAccount)] ?? VisualGramAppearance()
''', '''            var own = self.values[String(localAccount)] ?? VisualGramAppearance()
            own.premiumChecklists = nil
''')
    replace(store, '''        guard peerId.namespace == Namespaces.Peer.CloudUser else { return }
        let account = accountId.toInt64()
''', '''        guard peerId.namespace == Namespaces.Peer.CloudUser || (messageId == nil && VisualGramChecklist.supported(peerId)) else { return }
        let account = accountId.toInt64()
''')
    replace(store, '''            var keys = Set<String>()
            func include(_ identifier: String, key: String) {
''', '''            if messageId == nil, var owner = values[String(account)], var chats = owner.premiumChecklists,
               chats.removeValue(forKey: String(peer)) != nil {
                owner.premiumChecklists = chats.isEmpty ? nil : chats
                values[String(account)] = owner
            }
            guard EnginePeer.Id(peer).namespace == Namespaces.Peer.CloudUser else { return }
            var keys = Set<String>()
            func include(_ identifier: String, key: String) {
''')

    # Cloud collaboration controls are meaningful only for Telegram lists.
    compose = ui / "Components/ComposeTodoScreen/Sources/ComposeTodoScreen.swift"
    replace(compose, "        fileprivate let canEdit: Bool\n",
            "        fileprivate let canEdit: Bool\n        fileprivate var localOnly = false\n")
    replace(compose, "append: Bool = false, canEdit: Bool = false) -> InitialData {",
            "append: Bool = false, canEdit: Bool = false, localOnly: Bool = false) -> InitialData {")
    replace(compose, "        return InitialData(\n            maxTodoTextLength:",
            "        let result = InitialData(\n            maxTodoTextLength:")
    replace(compose, "            canEdit: canEdit\n        )\n    }",
            "            canEdit: canEdit\n        )\n        result.localOnly = localOnly\n        return result\n    }")
    replace(compose, "            if canEdit {\n                todoSettingsSectionItems.append",
            "            if canEdit && !component.initialData.localOnly {\n                todoSettingsSectionItems.append")

    attachment = ui / "Sources/ChatControllerOpenAttachmentMenu.swift"
    replace(attachment, '''            initialData: ComposeTodoScreen.initialData(
                context: self.context
            ),''', '''            initialData: ComposeTodoScreen.initialData(
                context: self.context, localOnly: useLocalChecklist
            ),''')
    replace(attachment, '''                    case .todo:
                        if strongSelf.context.isPremium {
                            if let controller = strongSelf.configureTodoCreation() as? AttachmentContainable {
''', '''                    case .todo:
                        let useLocalChecklist = !strongSelf.context.isPremium && strongSelf.canCreateLocalChecklist
                        if strongSelf.context.isPremium || useLocalChecklist {
                            if let controller = strongSelf.configureTodoCreation(useLocalChecklist: useLocalChecklist) as? AttachmentContainable {
''')
    replace(attachment, '''    func configureTodoCreation() -> ViewController? {
''', '''    private var canCreateLocalChecklist: Bool {
        guard self.presentationInterfaceState.subject == nil, case let .peer(id) = self.chatLocation,
              let peer = self.presentationInterfaceState.renderedPeer?.peer, peer.id == id,
              self.presentationInterfaceState.sendPaidMessageStars == nil else { return false }
        if let channel = peer as? TelegramChannel, case .broadcast = channel.info { return false }
        return (peer is TelegramUser || peer is TelegramGroup || peer is TelegramChannel)
            && VisualGramLocalAppearance.shared.hasVisualPremium(accountId: self.context.account.peerId)
    }

    func showChecklistSaveFailure() {
        self.present(textAlertController(context: self.context, title: nil, text: "Не удалось сохранить список задач.", actions: [
            TextAlertAction(type: .defaultAction, title: self.presentationData.strings.Common_OK, action: {})
        ]), in: .window(.root))
    }

    func editLocalChecklist(_ message: EngineMessage, todo: TelegramMediaTodo, task: Int32?, append: Bool) {
        guard message.id.namespace == Int32.max - 42, message.id.peerId == self.chatLocation.peerId,
              let peer = self.presentationInterfaceState.renderedPeer?.peer, peer.id == message.id.peerId else { return }
        let account = self.context.account.peerId
        let controller = ComposeTodoScreen(
            context: self.context,
            initialData: ComposeTodoScreen.initialData(context: self.context, existingTodo: todo, focusedId: task, append: append, canEdit: true, localOnly: true),
            peer: EnginePeer(peer),
            completion: { [weak self] next in
                guard let self else { return }
                guard self.context.account.peerId == account, self.chatLocation.peerId == peer.id,
                      VisualGramLocalAppearance.shared.saveVisualChecklist(account: account, peer: peer.id, todo: next,
                          replacing: message.id, expected: message._asMessage().stableVersion) else {
                    self.showChecklistSaveFailure()
                    return
                }
            }
        )
        controller.navigationPresentation = .modal
        self.push(controller)
    }

    func configureTodoCreation(useLocalChecklist: Bool = false) -> ViewController? {
''')
    replace(attachment, '''            completion: { [weak self] todo in
                guard let self else {
                    return
                }
                self.presentPaidMessageAlertIfNeeded''', '''            completion: { [weak self] todo in
                guard let self else {
                    return
                }
                if useLocalChecklist {
                    guard self.canCreateLocalChecklist, self.chatLocation.peerId == peer.id,
                          VisualGramLocalAppearance.shared.saveVisualChecklist(account: self.context.account.peerId, peer: peer.id, todo: todo) else {
                        self.showChecklistSaveFailure()
                        return
                    }
                    self.chatDisplayNode.collapseInput()
                    self.chatDisplayNode.historyNode.scrollToEndOfHistory()
                    return
                }
                self.presentPaidMessageAlertIfNeeded''')

    bubble = ui / "Components/Chat/ChatMessageTodoBubbleContentNode/Sources/ChatMessageTodoBubbleContentNode.swift"
    replace(bubble, '''            if (todo.flags.contains(.othersCanComplete) || message.author?.id == context.account.peerId) {
''', '''            if (todo.flags.contains(.othersCanComplete) || message.author?.id == context.account.peerId || message.id.namespace == Int32.max - 42) {
''')
    replace(bubble, '                    node.isPremium = context.isPremium\n',
            '                    node.isPremium = context.isPremium || message.id.namespace == Int32.max - 42\n')
    replace(ui / "Sources/ChatController.swift",
            '''            let signal = self.context.engine.messages.requestUpdateTodoMessageItems(messageId: messageId, completedIds: completedIds, incompletedIds: incompletedIds)
''', '''            if messageId.namespace == Int32.max - 42 {
                guard messageId.peerId == self.chatLocation.peerId, VisualGramLocalAppearance.shared.checkVisualTask(
                    account: self.context.account.peerId, message: messageId, task: itemId, checked: value
                ) else {
                    self.showChecklistSaveFailure()
                    return
                }
                return
            }
            let signal = self.context.engine.messages.requestUpdateTodoMessageItems(messageId: messageId, completedIds: completedIds, incompletedIds: incompletedIds)
''')
    # Long-pressing a task must also avoid the standard reply/forward/link and
    # edit APIs. Both the bubble and task route to the same local-only menu.
    task_menu = ui / "Sources/Chat/ChatControllerOpenTodoContextMenu.swift"
    replace(task_menu, '''        let completion = todo.completions.first(where: { $0.id == todoItemId })
''', '''        if message.id.namespace == Int32.max - 42 {
            self.openLocalGiftContextMenu(message: EngineMessage(message), selectAll: false, recognizer: nil, taskId: todoItemId)
            return
        }
        let completion = todo.completions.first(where: { $0.id == todoItemId })
''')
    menu = ui / "Sources/Chat/ChatControllerOpenMessageContextMenu.swift"
    replace(menu, '''    private func openLocalGiftContextMenu(message: EngineMessage, selectAll: Bool, recognizer: UIGestureRecognizer?) {
''', '''    private func localChecklistMenu(message: EngineMessage, todo: TelegramMediaTodo, taskId: Int32?) -> [ContextMenuItem] {
        let strings = self.presentationData.strings
        let account = self.context.account.peerId
        let store = VisualGramLocalAppearance.shared
        var items: [ContextMenuItem] = []
        if let taskId, store.hasVisualPremium(accountId: account) {
            let checked = todo.completions.contains { $0.id == taskId }
            items.append(.action(ContextMenuActionItem(text: checked ? strings.Chat_Todo_ContextMenu_UncheckTask : strings.Chat_Todo_ContextMenu_CheckTask, icon: { theme in
                return generateTintedImage(image: UIImage(bundleImageName: checked ? "Chat/Context Menu/Clear" : "Chat/Context Menu/Select"), color: theme.contextMenu.primaryColor)
            }, action: { [weak self] _, finish in
                finish(.default)
                if !store.checkVisualTask(account: account, message: message.id, task: taskId, checked: !checked) {
                    self?.showChecklistSaveFailure()
                }
            })))
        }
        if store.hasVisualPremium(accountId: account) {
            items.append(.action(ContextMenuActionItem(text: taskId == nil ? strings.Conversation_MessageDialogEdit : strings.Chat_Todo_ContextMenu_EditTask, icon: { theme in
                return generateTintedImage(image: UIImage(bundleImageName: "Chat/Context Menu/Edit"), color: theme.contextMenu.primaryColor)
            }, action: { [weak self] _, finish in
                finish(.dismissWithoutContent)
                self?.editLocalChecklist(message, todo: todo, task: taskId, append: false)
            })))
            items.append(.action(ContextMenuActionItem(text: strings.Chat_Todo_ContextMenu_AddTask, icon: { theme in
                return generateTintedImage(image: UIImage(bundleImageName: "Chat/Context Menu/AddCircle"), color: theme.contextMenu.primaryColor)
            }, action: { [weak self] _, finish in
                finish(.dismissWithoutContent)
                self?.editLocalChecklist(message, todo: todo, task: nil, append: true)
            })))
        }
        if let taskId, todo.items.count > 1 {
            items.append(.action(ContextMenuActionItem(text: strings.Chat_Todo_ContextMenu_DeleteTask, textColor: .destructive, icon: { theme in
                return generateTintedImage(image: UIImage(bundleImageName: "Chat/Context Menu/Delete"), color: theme.contextMenu.destructiveColor)
            }, action: { [weak self] _, finish in
                finish(.default)
                if !store.deleteVisualChecklist(account: account, message: message.id, task: taskId) {
                    self?.showChecklistSaveFailure()
                }
            })))
        }
        items.append(.action(ContextMenuActionItem(text: strings.Conversation_ContextMenuDelete, textColor: .destructive, icon: { theme in
            return generateTintedImage(image: UIImage(bundleImageName: "Chat/Context Menu/Delete"), color: theme.contextMenu.destructiveColor)
        }, action: { [weak self] _, finish in
            finish(.default)
            guard let self else { return }
            self.present(textAlertController(context: self.context, title: "Удалить список задач?", text: "", actions: [
                TextAlertAction(type: .genericAction, title: strings.Common_Cancel, action: {}),
                TextAlertAction(type: .destructiveAction, title: strings.Conversation_ContextMenuDelete, action: { [weak self] in
                    if !store.deleteVisualChecklist(account: account, message: message.id) { self?.showChecklistSaveFailure() }
                })
            ]), in: .window(.root))
        })))
        return items
    }

    func openLocalGiftContextMenu(message: EngineMessage, selectAll: Bool, recognizer: UIGestureRecognizer?, taskId: Int32? = nil) {
''')
    replace(menu, '''        let controller = makeContextController(presentationData: self.presentationData, source: .extracted(source),
            items: .single(ContextController.Items(content: .list([.action(delete)]))),
''', '''        let menuItems: [ContextMenuItem]
        if let todo = message.media.first(where: { $0 is TelegramMediaTodo }) as? TelegramMediaTodo {
            menuItems = self.localChecklistMenu(message: message, todo: todo, taskId: taskId)
        } else {
            menuItems = [.action(delete)]
        }
        let controller = makeContextController(presentationData: self.presentationData, source: .extracted(source),
            items: .single(ContextController.Items(content: .list(menuItems))),
''')
