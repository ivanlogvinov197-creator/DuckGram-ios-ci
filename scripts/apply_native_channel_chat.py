"""Show subscriber overrides on both native channel chat headers."""

from prepare_native import replace


def apply_channel_chat(root):
    title_sources = root / "submodules/TelegramUI/Components/ChatTitleView/Sources"
    for filename, indent, account, strings, color in (
        (
            "ChatTitleComponent.swift",
            "                                ",
            "component.context.account.peerId",
            "component.strings",
            "component.theme.chat.inputPanel.inputControlColor",
        ),
        (
            "ChatTitleView.swift",
            "                                    ",
            "self.context.account.peerId",
            "strings",
            "titleTheme.rootController.navigationBar.secondaryTextColor",
        ),
    ):
        original = indent + "if channel.isForumOrMonoForum, customTitle != nil {\n"
        insert = (
            indent + "if case .broadcast = channel.info, let count = VisualGramLocalAppearance.shared"
            f".visualChannel(accountId: {account}, sourcePeerId: peerView.peerId)?.subscriberCountOverride {{\n"
            + indent + f"    let string = NSAttributedString(string: {strings}.Conversation_StatusSubscribers(count), font: subtitleFont, textColor: {color})\n"
            + indent + "    state = .info(string, .generic)\n"
            + indent + "} else if channel.isForumOrMonoForum, customTitle != nil {\n"
        )
        replace(title_sources / filename, original, insert)

    history = root / "submodules/TelegramUI/Sources/ChatHistoryEntriesForView.swift"
    replace(history, "    let visualPaidReactions: [String: Int32]", """    var channelMetrics: [String: VisualGramPostMetrics] = [:]
    let visualPaidReactions: [String: Int32]""")
    replace(history, "        visualPaidReactions = VisualGramLocalAppearance.shared.visualPaidReactions", """        channelMetrics = VisualGramLocalAppearance.shared.visualChannel(accountId: context.account.peerId, sourcePeerId: peerId)?.postMetrics ?? [:]
        visualPaidReactions = VisualGramLocalAppearance.shared.visualPaidReactions""")
    replace(history, "        if !visualPaidReactions.isEmpty, let count =", """        if !channelMetrics.isEmpty, message.id.namespace == Namespaces.Message.Cloud,
           let metrics = channelMetrics[String(message.id.id)] {
            var attributes = message.attributes
            if let views = metrics.views {
                attributes.removeAll { $0 is ViewCountMessageAttribute }
                attributes.append(ViewCountMessageAttribute(count: Int(views)))
            }
            if let emoji = metrics.reaction, let count = metrics.count {
                let old = attributes.compactMap { $0 as? ReactionsMessageAttribute }.first
                var list = old?.reactions ?? []
                let chosen = list.first { $0.value == .builtin(emoji) }?.chosenOrder
                list.removeAll { $0.value == .builtin(emoji) }
                if count > 0 {
                    list.append(MessageReaction(value: .builtin(emoji), count: count, chosenOrder: chosen))
                }
                attributes.removeAll { $0 is ReactionsMessageAttribute }
                attributes.append(ReactionsMessageAttribute(canViewList: old?.canViewList ?? false, isTags: false,
                    reactions: list, recentPeers: old?.recentPeers ?? [], topPeers: old?.topPeers ?? []))
            }
            message = message.withUpdatedAttributes(attributes).withUpdatedStableVersion(stableVersion: message.stableVersion &+ metrics.version)
        }
        if !visualPaidReactions.isEmpty, let count =""")
