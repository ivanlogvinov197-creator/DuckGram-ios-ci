"""Local presentation features, scoped to a signed-in account, Telegram iOS 13.5."""
import shutil

from prepare_native import replace


def apply_premium_local(root, project):
    modules = root / 'submodules'
    chat = modules / 'ChatListUI/Sources'
    ui = modules / 'TelegramUI'
    shutil.copyfile(project / 'native/VisualGramPremiumLocal.swift',
                    modules / 'TelegramCore/Sources/VisualGramPremiumLocal.swift')
    visual = 'VisualGramLocalAppearance.shared.hasVisualPremium(accountId: context.account.peerId)'
    _archive(modules / 'SettingsUI/Sources/ArchiveSettingsController.swift')
    _secondary_entries(ui)
    # Keep normal purchase, gift, channel boosts and explicit subscription
    # management intact. Standalone feature previews close after playback.
    demo = modules / 'PremiumUI/Sources/PremiumDemoScreen.swift'
    replace(demo, '            if state.isPremium == true {\n                buttonText = strings.Common_OK',
            '''            let localPreview: Bool
            if case .other = component.source {
                localPreview = VisualGramLocalAppearance.shared.hasVisualPremium(accountId: component.context.account.peerId)
            } else {
                localPreview = false
            }
            if state.isPremium == true || localPreview {
                buttonText = strings.Common_OK''')
    replace(demo, 'isShimmering: state.isPremium != true,', 'isShimmering: state.isPremium != true && !localPreview,')
    replace(demo, 'if let state = state, state.isPremium == false {\n                            component.action()',
            'if !localPreview, let state = state, state.isPremium == false {\n                            component.action()')
    limit = modules / 'PremiumUI/Sources/PremiumLimitScreen.swift'
    replace(limit, '                let isIncreaseButton = !reachedMaximumLimit && !isPremiumDisabled',
            '''                let localLimit: Bool
                if case .storiesChannelBoost = component.subject {
                    localLimit = false
                } else {
                    localLimit = actionButtonText == nil && !component.context.isPremium && VisualGramLocalAppearance.shared.hasVisualPremium(accountId: component.context.account.peerId)
                }
                let isIncreaseButton = !reachedMaximumLimit && !isPremiumDisabled && !localLimit''')
    listing = chat / 'ChatListFilterPresetListController.swift'
    for path, prefix in [(chat / 'TabBarChatListFilterController.swift', 'return '), (listing, 'let filtersWithCountsSignal = ')]:
        replace(path, prefix + 'context.engine.peers.updatedChatListFilters()\n    |> distinctUntilChanged',
                prefix + '''combineLatest(context.engine.peers.updatedChatListFilters(), VisualGramLocalAppearance.shared.changes)
    |> map { filters, _ -> [ChatListFilter] in
        return context.isPremium ? filters : VisualGramLocalAppearance.shared.localFolderOrder(filters, accountId: context.account.peerId)
    }
    |> distinctUntilChanged''')
    replace(listing, 'if !isPremium, let order = order, order.first != 0 {',
            'if !isPremium, !' + visual + ', let order = order, order.first != 0 {')
    replace(listing, '                    if let updatedFilterOrderValue = updatedFilterOrderValue {',
            '''                    if let updatedFilterOrderValue = updatedFilterOrderValue {
                        if !context.isPremium && VisualGramLocalAppearance.shared.hasVisualPremium(accountId: context.account.peerId) {
                            VisualGramLocalAppearance.shared.setLocalFolderOrder(updatedFilterOrderValue, accountId: context.account.peerId)
                            updatedFilterOrder?.set(.single(nil))
                            updateState { state in
                                var state = state
                                state.isEditing = false
                                return state
                            }
                            return
                        }''')
    replace(listing, 'isDisabled: !isPremium && folderCount >', 'isDisabled: !isPremium && !visualTags && folderCount >')
    legacy = chat / 'ChatListController.swift'
    v2 = ui / 'Components/ChatList/ChatListV2Screen/Sources/ChatListV2ScreenFolders.swift'
    for file, binding in [(legacy,'if let reorderedFilterIds = reorderedFilterIdsValue {'),(v2,'if let reorderedFilterIds {')]:
        replace(file, binding, binding + '''
            if !self.context.isPremium && VisualGramLocalAppearance.shared.hasVisualPremium(accountId: self.context.account.peerId) {
                VisualGramLocalAppearance.shared.setLocalFolderOrder(reorderedFilterIds, accountId: self.context.account.peerId)
                completion()
                return true
            }''')
    replace(legacy, '            strongSelf.isPremium = isPremium ?? false', '''            strongSelf.isPremium = isPremium ?? false
            let folderAccess = VisualGramLocalAppearance.shared.hasVisualPremium(accountId: strongSelf.context.account.peerId)''')
    for items in ['filterItems', 'availableFilters']:
        replace(legacy, '!isPremium && ' + items + '.count > 0', '!isPremium && !folderAccess && ' + items + '.count > 0')
    replace(legacy, 'let filtersLimit = isPremium == false ? limits.maxFoldersCount : nil',
            'let filtersLimit = isPremium == false && !folderAccess ? limits.maxFoldersCount : nil')
    replace(v2, '            self.isPremium = isPremium ?? false', '''            self.isPremium = isPremium ?? false
            let folderAccess = VisualGramLocalAppearance.shared.hasVisualPremium(accountId: self.context.account.peerId)''')
    replace(v2, '!isPremium && tabEntries.count > 0', '!isPremium && !folderAccess && tabEntries.count > 0')
    replace(v2, 'chatListV2FolderOrder(items: items, isPremium: isPremium)', 'chatListV2FolderOrder(items: items, isPremium: folderAccess ? true : isPremium)')
    replace(v2, 'let filtersLimit = isPremium == false ? limits.maxFoldersCount : nil',
            'let filtersLimit = isPremium == false && !folderAccess ? limits.maxFoldersCount : nil')
    replace(listing, 'displayTags: Bool, isPremium: Bool, limits:',
            'displayTags: Bool, isPremium: Bool, visualTags: Bool, limits:')
    replace(listing, 'if isPremium {\n        effectiveDisplayTags = displayTags',
            'if isPremium || visualTags {\n        effectiveDisplayTags = displayTags')
    replace(listing, '        context.engine.peers.updateChatListFiltersDisplayTags(isEnabled: value)', '''        if !context.isPremium {
            VisualGramLocalAppearance.shared.setLocalFolderTags(value, accountId: context.account.peerId)
            return
        }
        context.engine.peers.updateChatListFiltersDisplayTags(isEnabled: value)''')
    replace(listing, '''        context.engine.data.subscribe(
            TelegramEngine.EngineData.Item.ChatList.FiltersDisplayTags()
        )''', '''        combineLatest(
            context.engine.data.subscribe(TelegramEngine.EngineData.Item.ChatList.FiltersDisplayTags()),
            VisualGramLocalAppearance.shared.changes
        ) |> map { value, _ -> Bool in
            return context.isPremium ? value : VisualGramLocalAppearance.shared.localFolderTags(accountId: context.account.peerId, fallback: value)
        }''')
    replace(listing, '        let entries = chatListFilterPresetListControllerEntries(',
            '''        let visualTags = !isPremium && VisualGramLocalAppearance.shared.hasVisualPremium(accountId: context.account.peerId)
        let displayFilters: [(ChatListFilter, Int)] = visualTags ? filtersWithCountsValue.map { (VisualGramLocalAppearance.shared.folderWithLocalColor($0.0, accountId: context.account.peerId), $0.1) } : filtersWithCountsValue
        let entries = chatListFilterPresetListControllerEntries(''')
    replace(listing, 'filters: filtersWithCountsValue, updatedFilterOrder:', 'filters: displayFilters, updatedFilterOrder:')
    replace(listing, 'displayTags: displayTags, isPremium: isPremium, limits:',
            'displayTags: displayTags, isPremium: isPremium, visualTags: visualTags, limits:')
    edit = chat / 'ChatListFilterPresetController.swift'
    replace(edit, '    var initialState = ChatListFilterPresetControllerState(',
            '''    let keepFolderColorLocal = !context.isPremium
    let colorPreset = keepFolderColorLocal ? initialPreset.map { VisualGramLocalAppearance.shared.folderWithLocalColor($0, accountId: context.account.peerId) } : initialPreset
    var initialState = ChatListFilterPresetControllerState(''')
    replace(edit, 'color: initialPreset?.data?.color,', 'color: colorPreset?.data?.color,')
    for color in ('color: resolvedColor', 'currentColor: tagColor'):
        replace(edit, color + ', isPremium: isPremium))', color + ', isPremium: isPremium || ' + visual + '))')
    line, = [line for line in edit.read_text(encoding='utf-8').splitlines() if 'var updatedFilter: ChatListFilter = .filter(' in line and 'color: state.color' in line]
    replace(edit, line, '''                let localColor = keepFolderColorLocal || !context.isPremium
                if localColor {
                    let id = filterId
                    DispatchQueue.main.async {
                        VisualGramLocalAppearance.shared.setLocalFolderColor(state.color, filterId: id, accountId: context.account.peerId)
                    }
                }
''' + line.replace('color: state.color', 'color: localColor ? currentPreset?.data?.color : state.color'))
    replace(edit, '                if currentPresetWithoutPinnedPeers != filter {',
            '''                if keepFolderColorLocal {
                    currentPresetWithoutPinnedPeers = VisualGramLocalAppearance.shared.folderWithLocalColor(currentPresetWithoutPinnedPeers, accountId: context.account.peerId)
                }
                if currentPresetWithoutPinnedPeers != filter {''')
    node = chat / 'Node/ChatListNode.swift'
    page = ui / 'Components/ChatList/ChatListV2Screen/Sources/ChatListV2PageData.swift'
    for path in [node, page]:
        indent = ' ' * (12 if path == node else 8)
        old = '\n'.join([indent + ')', indent + '|> map { filters, displayTags -> [ChatListFilter]? in', indent + '    if !displayTags {'])
        replace(path, '\n' + old, ',\n' + '\n'.join(indent + s for s in [
            '    VisualGramLocalAppearance.shared.changes',
            ')',
            '|> map { originalFilters, displayTags, _ -> [ChatListFilter]? in',
            '    let visual = !context.isPremium && ' + visual,
            '    let showTags = visual ? VisualGramLocalAppearance.shared.localFolderTags(accountId: context.account.peerId, fallback: displayTags) : displayTags',
            '    let filters = visual ? originalFilters.map { VisualGramLocalAppearance.shared.folderWithLocalColor($0, accountId: context.account.peerId) } : originalFilters',
            '    if !showTags {']))
    replace(node, '    if !isPremium {\n        return []\n    }\n    if case .chatList = location {',
            '''    if !isPremium && (chatListFilters == nil || !VisualGramLocalAppearance.shared.hasVisualPremium(accountId: accountPeerId)) {
        return []
    }
    if case .chatList = location {''')

    replace(ui / 'Sources/ChatControllerNode.swift',
            'if let displayAdPeer {\n            self.adMessagesContext',
            'if let displayAdPeer, !' + visual + ' {\n            self.adMessagesContext')
    replace(chat / 'ChatListSearchListPaneNode.swift', '        let adsHiddenPromise = self.adsHiddenPromise',
            '        if ' + visual + ' { self.adsHidden = true }\n        let adsHiddenPromise = self.adsHiddenPromise')
    replace(ui / 'Components/PeerInfo/PeerInfoPanes/Sources/Panes/PeerInfoRecommendedPeersPane.swift',
            'return peer?.isPremium ?? false', 'return (peer?.isPremium ?? false) || ' + visual)
    replace(ui / 'Components/Chat/ChatMessageJoinedChannelBubbleContentNode/Sources/ChatMessageJoinedChannelBubbleContentNode.swift',
            'if !component.context.isPremium {',
            'if !component.context.isPremium && !VisualGramLocalAppearance.shared.hasVisualPremium(accountId: component.context.account.peerId) {')

    shutil.copyfile(project / 'native/VisualGramPremiumReactions.swift',
                    modules / 'TelegramCore/Sources/VisualGramPremiumReactions.swift')
    source = ui / 'Sources'
    menu = source / 'Chat/ChatControllerOpenMessageContextMenu.swift'
    replace(menu, '                    actions.selectedReactionItems = selectedReactions.reactions',
            '''                    actions.selectedReactionItems = selectedReactions.reactions
                    let localReactions = VisualGramReactions(account: self.context.account.peerId, realPremium: self.context.isPremium)
                    if localReactions != nil && message.id.namespace == Namespaces.Message.Cloud {
                        actions.alwaysAllowPremiumReactions = true
                    }''')
    replace(menu, 'if self.presentationInterfaceState.isPremium {', 'if self.presentationInterfaceState.isPremium || localReactions != nil {')
    replace(menu, '''                        if message.areReactionsTags(accountPeerId: self.context.account.peerId) {
                            if removedReaction == nil''', '''                        if VisualGramReactions(account: self.context.account.peerId, realPremium: self.context.isPremium)?.toggle(chosenReaction, message: message) == true {
                            controller?.dismiss(completion: {})
                            return
                        }
                        if message.areReactionsTags(accountPeerId: self.context.account.peerId) {
                            if removedReaction == nil''')
    controller = source / 'ChatController.swift'
    replace(controller, 'if !strongSelf.presentationInterfaceState.isPremium {\n                    strongSelf.presentTagPremiumPaywall()',
            'if !strongSelf.presentationInterfaceState.isPremium && !VisualGramLocalAppearance.shared.hasVisualPremium(accountId: strongSelf.context.account.peerId) {\n                    strongSelf.presentTagPremiumPaywall()')
    replace(controller, '                        let mappedUpdatedReactions = updatedReactions.map { reaction -> UpdateMessageReaction in',
            '''                        if VisualGramReactions(account: strongSelf.context.account.peerId, realPremium: strongSelf.context.isPremium)?.toggle(chosenReaction, message: message) == true {
                            return
                        }
                        let mappedUpdatedReactions = updatedReactions.map { reaction -> UpdateMessageReaction in''')
    entries = source / 'ChatHistoryEntriesForView.swift'
    replace(entries, '    let visualPaidReactions: [String: Int32]', '''    let localReactions = VisualGramReactions(account: context.account.peerId, realPremium: context.isPremium)
    let visualPaidReactions: [String: Int32]''')
    replace(entries, '        if !visualPaidReactions.isEmpty, let count =', '''        if let localReactions {
            message = localReactions.render(message)
        }
        if !visualPaidReactions.isEmpty, let count =''')
    history = source / 'ChatHistoryListNode.swift'
    replace(history, '        let historyViewUpdateValue = historyViewUpdate', '''        if chatLocation.peerId == context.account.peerId, case let .customTag(buffer, nil)? = tag,
           let reaction = ReactionsMessageAttribute.reactionFromMessageTag(tag: buffer) {
            typealias LocalTagUpdate = (ChatHistoryViewUpdate, Int, ChatHistoryLocationInput?, ClosedRange<Int32>?, Set<MessageId>)
            historyViewUpdate = historyViewUpdate |> mapToSignal { value -> Signal<LocalTagUpdate, NoError> in
                guard let overlay = VisualGramReactions(account: context.account.peerId, realPremium: context.isPremium),
                      case let .HistoryView(view, type, scroll, flash, original, data, id) = value.0 else { return .single(value) }
                return overlay.includingLocalTags(in: view, account: context.account, reaction: reaction, thread: chatLocation.threadId)
                |> map { merged -> LocalTagUpdate in
                    return (.HistoryView(view: merged, type: type, scrollPosition: scroll, flashIndicators: flash, originalScrollPosition: original, initialData: data, id: id), value.1, value.2, value.3, value.4)
                }
            }
        }
        let historyViewUpdateValue = historyViewUpdate''')
    panel = source / 'ChatSearchTitleAccessoryPanelNode.swift'
    replace(panel, '!params.interfaceState.isPremium', '(!params.interfaceState.isPremium && !VisualGramLocalAppearance.shared.hasVisualPremium(accountId: self.context.account.peerId))', expected=4)
    replace(panel, '''= context.engine.data.subscribe(
            TelegramEngine.EngineData.Item.Messages.SavedMessageTagStats(peerId: context.account.peerId, threadId: chatLocation.threadId)
        )''', '''= combineLatest(
            context.engine.data.subscribe(TelegramEngine.EngineData.Item.Messages.SavedMessageTagStats(peerId: context.account.peerId, threadId: chatLocation.threadId)),
            VisualGramLocalAppearance.shared.changes
        )
        |> map { values, _ -> [MessageReaction.Reaction: Int] in
            return VisualGramReactions(account: context.account.peerId, realPremium: context.isPremium)?.counts(values, thread: chatLocation.threadId) ?? values
        }''')
    tagmenu = source / 'ChatControllerOpenMessageReactionContextMenu.swift'
    replace(tagmenu, 'if !self.presentationInterfaceState.isPremium {',
            'if !self.presentationInterfaceState.isPremium && !VisualGramLocalAppearance.shared.hasVisualPremium(accountId: self.context.account.peerId) {')
    for path in [panel, tagmenu]:
        original = 'let _ = self.context.engine.stickers.setSavedMessageTagTitle(reaction: reaction, title: value.isEmpty ? nil : value).start()'
        replace(path, original, '''if !self.context.isPremium {
                        VisualGramReactions(account: self.context.account.peerId, realPremium: false)?.setTitle(value.isEmpty ? nil : value, for: reaction)
                    } else {
                        ''' + original + '''
                    }''')
    stickers = modules / 'TelegramCore/Sources/TelegramEngine/Stickers/TelegramEngineStickers.swift'
    replace(stickers, '        public func savedMessageTagData() -> Signal<SavedMessageTags?, NoError> {', '''        public func savedMessageTagData() -> Signal<SavedMessageTags?, NoError> {
            let account = self.account
            let premium = account.postbox.peerView(id: account.peerId)
            |> map { view in view.peers[account.peerId]?.isPremium ?? false }
            |> distinctUntilChanged
            return combineLatest(self.telegramSavedMessageTagData(), premium, VisualGramLocalAppearance.shared.changes)
            |> map { original, real, _ -> SavedMessageTags? in
                guard let local = VisualGramReactions(account: account.peerId, realPremium: real) else { return original }
                return local.tags(original)
            }
            |> distinctUntilChanged
        }

        private func telegramSavedMessageTagData() -> Signal<SavedMessageTags?, NoError> {''')


def _archive(path):
    # Archive settings has a separate entry point outside Privacy & Security.
    replace(path, '    case unknownFooter\n', '    case unknownFooter(Bool)\n')
    replace(path, '''        case .unknownFooter:
            return ItemListTextItem(presentationData: presentationData, text: .markdown(presentationData.strings.ArchiveSettings_UnknownChatsFooter), sectionId: self.section)''',
            '''        case let .unknownFooter(preview):
            let text = preview ? "Предпросмотр в DuckGram. Telegram не будет автоматически архивировать чаты." : presentationData.strings.ArchiveSettings_UnknownChatsFooter
            return ItemListTextItem(presentationData: presentationData, text: .markdown(text), sectionId: self.section)''')
    replace(path, '    isPremiumEnabled: Bool\n', '    previewValue: Bool?,\n    isPremiumEnabled: Bool\n')
    replace(path, 'isOn: isPremium && settings.automaticallyArchiveAndMuteNonContacts',
            'isOn: previewValue ?? (isPremium && settings.automaticallyArchiveAndMuteNonContacts)')
    replace(path, 'entries.append(.unknownFooter)', 'entries.append(.unknownFooter(previewValue != nil))')
    replace(path, '        updateUnknown: { value in\n            if let value {', '''        updateUnknown: { value in
            if let value {
                if !context.isPremium {
                    VisualGramLocalAppearance.shared.saveBusinessDrafts(accountId: context.account.peerId) { $0.archiveIncoming = value }
                    return
                }''')
    replace(path, '        context.engine.data.subscribe(TelegramEngine.EngineData.Item.Peer.Peer(id: context.account.peerId))',
            '''        context.engine.data.subscribe(TelegramEngine.EngineData.Item.Peer.Peer(id: context.account.peerId)),
        VisualGramLocalAppearance.shared.changes''')
    replace(path, 'settings, appConfiguration, accountPeer ->', 'settings, appConfiguration, accountPeer, _ ->')
    replace(path, '        let isPremium = accountPeer?.isPremium ?? false', '''        let isPremium = accountPeer?.isPremium ?? false
        let preview = !isPremium && VisualGramLocalAppearance.shared.hasVisualPremium(accountId: context.account.peerId)
        let localValue = preview ? (VisualGramLocalAppearance.shared.businessDrafts(accountId: context.account.peerId).archiveIncoming ?? settings.automaticallyArchiveAndMuteNonContacts) : nil''')
    replace(path, '            isPremium: isPremium,', '            isPremium: isPremium || preview,\n            previewValue: localValue,')


def _secondary_entries(ui):
    replace(ui / 'Components/PeerInfo/ProfileScreen/Sources/ProfileScreenComponent.swift',
            'viewerIsPremium: component.context.isPremium,',
            'viewerIsPremium: component.context.isPremium || VisualGramLocalAppearance.shared.hasVisualPremium(accountId: component.context.account.peerId),')
    replace(ui / 'Components/Chat/ChatTextInputPanelNode/Sources/ChatTextInputPanelNode.swift',
            'EmojiSuggestionsComponent.suggestionData(context: context, isSavedMessages: self.presentationInterfaceState?.chatLocation.peerId == self.context?.account.peerId,',
            'EmojiSuggestionsComponent.suggestionData(context: context, isSavedMessages: self.presentationInterfaceState?.chatLocation.peerId == self.context?.account.peerId || VisualGramPremiumEmoji.canCompose(accountId: context.account.peerId, peerId: self.presentationInterfaceState?.chatLocation.peerId),')
    replace(ui / 'Sources/ChatInterfaceStateContextQueries.swift',
            '                shortcuts = context.engine.accountData.shortcutMessageList(onlyRemote: true)',
            '''                let useDrafts = VisualGramLocalAppearance.shared.visualPremiumTarget(accountId: context.account.peerId, realPremium: context.isPremium) != nil
                shortcuts = (useDrafts ? VisualGramLocalAppearance.shared.visualShortcutSignal(accountId: context.account.peerId) : context.engine.accountData.shortcutMessageList(onlyRemote: true))''')
    replace(ui / 'Sources/CommandChatInputContextPanelNode.swift',
            '                    interfaceInteraction.sendShortcut(shortcutId)',
            '''                    if shortcutId < 0 {
                        let accountId = strongSelf.context.account.peerId
                        guard let draft = VisualGramLocalAppearance.shared.businessDrafts(accountId: accountId).replies.first(where: { $0.id == shortcutId }) else { return }
                        interfaceInteraction.updateTextInputStateAndMode { state, mode in
                            for (range, type, _) in textInputStateContextQueryRangeAndType(state) where type == [.command] {
                                guard range.location > 0 && range.location < NSNotFound else { break }
                                let command = NSRange(location: range.location - 1, length: range.length + 1)
                                return (state.replacingFlatRange(command, with: draft.text), mode)
                            }
                            return (state, mode)
                        }
                        return
                    }
                    interfaceInteraction.sendShortcut(shortcutId)''')
