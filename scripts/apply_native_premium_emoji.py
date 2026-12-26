"""Transport premium emoji separately from ordinary Telegram user messages."""
import shutil

from prepare_native import replace


def apply_premium_emoji(root, project):
    ui = root / "submodules/TelegramUI"
    core = root / "submodules/TelegramCore/Sources"
    shutil.copyfile(project / "native/VisualGramPremiumEmoji.swift", core / "VisualGramPremiumEmoji.swift")
    node = ui / "Sources/ChatControllerNode.swift"

    # Never set isPremium on the whole context or keyboard: stickers,
    # account status and real Premium features remain independent.
    replace(node, """        self.chatLocationContextHolder = chatLocationContextHolder
        self.controllerInteraction = controllerInteraction
""", """        self.chatLocationContextHolder = chatLocationContextHolder
        if subject == nil, case let .peer(peerId) = chatLocation {
            VisualGramPremiumEmoji.observe(accountId: context.account.peerId, peerId: peerId)
        }
        self.controllerInteraction = controllerInteraction
""")
    replace(node, """            var firstLockedPremiumEmoji: TelegramMediaFile?
            var bubbleUpEmojiOrStickersetsById:""", """            let visualTextEmoji = !sendAsRichMessage && !isScheduledMessages && scheduleTime == nil
                && effectivePresentationInterfaceState.subject == nil && isNewMessage
                && effectivePresentationInterfaceState.sendPaidMessageStars == nil
                && VisualGramPremiumEmoji.canCompose(accountId: self.context.account.peerId, peerId: effectivePresentationInterfaceState.chatLocation.peerId)
            var firstLockedPremiumEmoji: TelegramMediaFile?
            var bubbleUpEmojiOrStickersetsById:""")
    replace(node, 'if file.isPremiumEmoji && !self.chatPresentationInterfaceState.isPremium && self.chatPresentationInterfaceState.chatLocation.peerId != self.context.account.peerId && !isPeerSpecific {',
            'if file.isPremiumEmoji && !self.chatPresentationInterfaceState.isPremium && self.chatPresentationInterfaceState.chatLocation.peerId != self.context.account.peerId && !isPeerSpecific && !visualTextEmoji {')

    keyboard = ui / "Components/ChatEntityKeyboardInputNode/Sources/ChatEntityKeyboardInputNode.swift"
    compose = "VisualGramPremiumEmoji.canCompose(accountId: context.account.peerId, peerId: chatPeerId)"
    replace(keyboard, "            forceHasPremium: forceHasPremium,\n            hideBackground: hideBackground,",
            "            forceHasPremium: forceHasPremium || " + compose + ",\n            hideBackground: hideBackground,")
    replace(keyboard, "                        if file.isPremiumEmoji && !hasPremium && groupId != AnyHashable(\"peerSpecific\") && !forceHasPremium {",
            "                        if file.isPremiumEmoji && !hasPremium && groupId != AnyHashable(\"peerSpecific\") && !forceHasPremium && !" + compose + " {")
    replace(keyboard, "                            return user.isPremium\n                        }\n                        |> distinctUntilChanged",
            "                            return user.isPremium || " + compose + "\n                        }\n                        |> distinctUntilChanged")
    replace(keyboard, "                                            hasPremiumForUse: hasPremium,",
            "                                            hasPremiumForUse: hasPremium || " + compose + ",")
    # The server still controls account-level installation of featured packs.
    pager = ui / "Components/EntityKeyboard/Sources/EmojiPagerContentSignals.swift"
    replace(pager, "                            let isPremiumLocked: Bool = item.file.isPremiumEmoji && !hasPremium\n",
            """                            let visualChatKeyboard = subject == .emoji && !context.isPremium
                                && VisualGramPremiumEmoji.canCompose(accountId: context.account.peerId, peerId: chatPeerId)
                            let isPremiumLocked: Bool = item.file.isPremiumEmoji && (!hasPremium || visualChatKeyboard)
""")
    for source in (keyboard, ui / "Sources/EmojisChatInputContextPanelNode.swift",
                   ui / "Components/Chat/ChatTextInputPanelNode/Sources/ChatTextInputPanelNode.swift"):
        replace(source, "if isLocked && chatPeerId == context.account.peerId {",
                "if isLocked && (chatPeerId == context.account.peerId || " + compose + ") {")
    replace(ui / "Sources/ChatInterfaceStateContextQueries.swift",
            "                return user.isPremium\n            }\n            |> distinctUntilChanged",
            "                return user.isPremium || VisualGramPremiumEmoji.canCompose(accountId: context.account.peerId, peerId: chatLocation.peerId)\n            }\n            |> distinctUntilChanged")

    # Normalize in the core rather than a particular send button. A long
    # press, a single immediate emoji and every 4096 piece share this path.
    replace(core / "PendingMessages/EnqueueMessage.swift", """            arc4random_buf(&randomId, 8)
            var infoFlags = OutgoingMessageInfoFlags()
""", """            arc4random_buf(&randomId, 8)
            let originalForEmoji = message
            let message = (accountPeer as? TelegramUser).map {
                VisualGramPremiumEmoji.normalize(originalForEmoji, account: $0, peer: peerId, randomId: randomId, cached: { transaction.getMedia($0) })
            } ?? originalForEmoji
            var infoFlags = OutgoingMessageInfoFlags()
""")
    replace(core / "PendingMessages/EnqueueMessage.swift", """                        if let replyMessage = transaction.getMessage(replyToMessageId.messageId) {
                            if replyMessage.id.namespace == Namespaces.Message.Cloud, let threadId = replyMessage.threadId {
""", """                        if let replyMessage = transaction.getMessage(replyToMessageId.messageId) {
                            if let requestedQuote = quote {
                                quote = VisualGramPremiumEmoji.cleanQuote(requestedQuote, original: replyMessage)
                            }
                            if replyMessage.id.namespace == Namespaces.Message.Cloud, let threadId = replyMessage.threadId {
""")
    replace(core / "State/ApplyUpdateMessage.swift", """        if let updatedMessage, case let .Id(id) = updatedMessage.id {
            pendingMessageEvent(PeerPendingMessageDelivered(
""", """        if let updatedMessage, case let .Id(id) = updatedMessage.id {
            if let messageId, let updatedTimestamp, message.id.peerId.namespace == Namespaces.Peer.CloudUser {
                VisualGramPremiumEmoji.delivered(account: accountPeerId, outgoing: message, id: messageId, date: updatedTimestamp, text: updatedMessage.text)
            }
            pendingMessageEvent(PeerPendingMessageDelivered(
""")

    history = ui / "Sources/ChatHistoryListNode.swift"
    replace(history, """        historyViewUpdate = combineLatest(visualGramServerHistory, VisualGramLocalAppearance.shared.changes)
        |> map { value, _ in value }
""", """        let visualEmojiHistory = VisualGramEmojiHistory()
        historyViewUpdate = combineLatest(visualGramServerHistory, VisualGramLocalAppearance.shared.changes, visualEmojiHistory.changes)
        |> map { value, _, _ in value }
""")
    replace(history, "                    currentState: previousChatHistoryEntriesForViewState,\n",
            "                    currentState: previousChatHistoryEntriesForViewState,\n                    visualEmojiHistory: visualEmojiHistory,\n")
    entries = ui / "Sources/ChatHistoryEntriesForView.swift"
    replace(entries, "    currentState: ChatHistoryEntriesForViewState,\n",
            "    currentState: ChatHistoryEntriesForViewState,\n    visualEmojiHistory: VisualGramEmojiHistory? = nil,\n")
    replace(entries, """    loop: for entry in view.entries {
        var message = entry.message.withAppliedEphemeralReplacementMessage()
""", """    var visualEmojiMessages: [MessageId: Message] = [:]
    if subject == nil, case let .peer(peerId) = location, peerId.namespace == Namespaces.Peer.CloudUser,
       peerId != context.account.peerId, let visualEmojiHistory {
        VisualGramPremiumEmoji.observe(accountId: context.account.peerId, peerId: peerId)
        visualEmojiMessages = visualEmojiHistory.decorate(account: context.account.peerId, peer: peerId, messages: view.entries.map { $0.message }, engine: context.engine)
    }
    loop: for entry in view.entries {
        var message = (visualEmojiMessages[entry.message.id] ?? entry.message).withAppliedEphemeralReplacementMessage()
""")
