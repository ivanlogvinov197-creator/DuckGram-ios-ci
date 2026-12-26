"""Telegram 13.5 local rendering for the avatar, QR and media editors.

Never change account entitlements. The renderer may use demo assets, but any
Premium-only media attributes must stop at the editor's output boundary.
"""

from pathlib import Path
import re

from prepare_native import replace


C = "TelegramUI/Components/"
STORIES = C + "Stories/StoryContainerScreen/Sources/"
EDITOR = C + "MediaEditorScreen/Sources/"
QR = C + "QrStudioScreen/Sources/"
AVATAR = C + "AvatarEditorScreen/Sources/AvatarEditorScreen.swift"
PICKER = C + "StickerPickerScreen/Sources/StickerPickerScreen.swift"
VIDEO = "GalleryUI/Sources/Items/UniversalVideoGalleryItem.swift"
QUALITY = {
    STORIES + "StoryChatContent.swift": 5,
    C + "ChatList/ChatListV2Screen/Sources/ChatListV2ScreenStories.swift": 1,
    "ChatListUI/Sources/ChatListController.swift": 1,
    "TelegramUI/Sources/ChatHistoryListNode.swift": 1,
}


def _visual(context):
    return f"VisualGramLocalAppearance.shared.hasVisualPremium(accountId: {context}.account.peerId)"


def _avatar(path):
    visual = _visual("component.context")
    replace(path, "isPremium: component.context.isPremium,",
            f"isPremium: component.context.isPremium || {visual},")
    replace(path, "if !component.context.isPremium && isLocked {",
            f"if !component.context.isPremium && isLocked && !{visual} {{")

    # The static completion accepts a UIImage only. The animated one carries
    # sticker/emoji markup, so don't call it for a visual Premium selection.
    replace(path, "if self.isPremiumRequired() {\n                self.presentPremiumToast()",
            f"""let selectedBackground = state.selectedBackground
            let premiumRequired = self.isPremiumRequired()
            let visualAvatar = !controller.context.isPremium && {_visual('controller.context')}
            let useStillPhoto = visualAvatar && (premiumRequired || file.isPremiumEmoji)
            if premiumRequired && !useStillPhoto {{
                self.presentPremiumToast()""")
    replace(path, "let backgroundImage = state.selectedBackground.generateImage(size: size)",
            "let backgroundImage = selectedBackground.generateImage(size: size)")
    replace(path, "let backgroundColors = state.selectedBackground.colors.map",
            "let backgroundColors = selectedBackground.colors.map")
    replace(path, "try? backgroundImage.jpegData(compressionQuality: 0.8)?.write(to: tempUrl)",
            """if !useStillPhoto {
                        try? backgroundImage.jpegData(compressionQuality: 0.8)?.write(to: tempUrl)
                    }""")
    replace(path, "if entity.isAnimated {\n                        let markup: UploadPeerPhotoMarkup",
            """if useStillPhoto {
                        guard controller.viewIfLoaded?.window != nil else { return }
                        let alert = UIAlertController(title: "Использовать фото в Telegram?", message: "Для профиля будет использовано статичное изображение без анимации.", preferredStyle: .alert)
                        alert.addAction(UIAlertAction(title: "Отмена", style: .cancel, handler: nil))
                        alert.addAction(UIAlertAction(title: "Установить", style: .default) { [weak controller] _ in
                            guard let controller, """ + _visual("controller.context") + """ else { return }
                            controller.imageCompletion(combinedImage, { [weak controller] in
                                controller?.dismiss()
                            })
                        })
                        (controller as UIViewController).present(alert, animated: true)
                        return
                    }
                    if entity.isAnimated {
                        let markup: UploadPeerPhotoMarkup""")


def _qr(modules):
    tab = modules / QR / "QrStudioEmojiTabView.swift"
    visual = _visual("context")
    replace(tab, "hasSearch: true,\n            hideBackground: true",
            f"hasSearch: true,\n            forceHasPremium: {visual},\n            hideBackground: true")
    replace(tab, "let hasPremium = context.isPremium", f"let hasPremium = context.isPremium || {visual}")
    replace(tab, "if file.isPremiumEmoji && !self.context.isPremium {",
            f"if file.isPremiumEmoji && !self.context.isPremium && !{_visual('self.context')} {{")

    screen = modules / QR / "QrStudioScreen.swift"
    replace(screen, "let hasPremium = context.isPremium || self.component.flatMap",
            f"let hasPremium = context.isPremium || {visual} || self.component.flatMap")
    # A delayed fetch must not overwrite a locally authored custom QR.
    replace(screen, "guard current.serverLook(hasPremium: context.isPremium) != serverLook else {",
            f"""if self.canEdit(component), !context.isPremium, {visual},
               self.rawSettings?.kind == 1, self.rawSettings?.customFileIds.isEmpty == false {{
                return
            }}
            guard current.serverLook(hasPremium: context.isPremium) != serverLook else {{""")
    # Leave the real serverLook filter in place even if Premium was toggled
    # while the editor was open. Only the private account preferences are saved.
    replace(screen, "let local = settings.serverLook(hasPremium: context.isPremium)",
            f"""if !context.isPremium, {visual}, settings.kind == 1, !settings.customFileIds.isEmpty {{
                self.saveWorkItem?.perform()
                self.saveWorkItem?.cancel()
                self.saveWorkItem = nil
                return
            }}
            let local = settings.serverLook(hasPremium: context.isPremium)""")


def _quality(modules):
    # Refresh the quality preference on a local Premium toggle, even while
    # the chat list or a story is still open. Keep the actual HD setting.
    projection = re.compile(
        r"(?m)(?<=\))\n( *)\)\n\1\|> map \{ setting, peer -> Bool in\n"
        r"\1    let isPremium = peer\?\.isPremium \?\? false\n"
        r"\1    return setting && isPremium\n\1\}"
    )
    for name, expected in QUALITY.items():
        path = modules / name
        text = path.read_text(encoding="utf-8")
        updated, n = projection.subn(
            r",\n\1    VisualGramLocalAppearance.shared.changes\n\1)\n"
            r"\1|> map { [accountId = context.account.peerId] setting, peer, _ -> Bool in\n"
            r"\1    let isPremium = peer?.isPremium ?? false\n"
            r"\1    return setting && (isPremium || VisualGramLocalAppearance.shared.hasVisualPremium(accountId: accountId))\n"
            r"\1}", text)
        if n != expected:
            raise ValueError(f"{path}: expected {expected} story quality signals, found {n}")
        path.write_text(updated, encoding="utf-8", newline="\n")

    story = modules / STORIES / "StoryItemSetContainerComponent.swift"
    visual = _visual("component.context")
    for action in ["QualityHd", "Download"]:
        replace(story, f'accountUser.isPremium ? "Chat/Context Menu/{action}"',
                f'(accountUser.isPremium || {visual}) ? "Chat/Context Menu/{action}"')
    replace(story, "if !component.slice.additionalPeerData.preferHighQualityStories && !accountUser.isPremium {",
            f"if !component.slice.additionalPeerData.preferHighQualityStories && !accountUser.isPremium && !{visual} {{")
    # This remains nested in the stock non-live, forwarding-allowed branch.
    replace(story, "if accountUser.isPremium {\n                                self.requestSave()",
            f"if accountUser.isPremium || {visual} {{\n                                self.requestSave()")
    video = modules / VIDEO
    replace(video, "if self.context.isPremium {\n                                    addItem(nil, content.fileReference)",
            f"if self.context.isPremium || {_visual('self.context')} {{\n                                    addItem(nil, content.fileReference)")

def _media(modules):
    editor = modules / EDITOR / "MediaEditorScreen.swift"
    completion = modules / EDITOR / "MediaEditorStoryCompletion.swift"
    picker = modules / PICKER
    # Snapshot the local editing mode for this session so a toggle while
    # composing can't change the export policy. Real quotas stay in force.
    replace(editor, "    let mode: Mode\n    let subject: Signal<Subject?, NoError>",
            """    let mode: Mode
    let duckGramVisualStory: Bool
    let duckGramReactionLimit: Int32
    let subject: Signal<Subject?, NoError>""")
    replace(editor, "self.mode = mode\n        self.subject = subject",
            """self.mode = mode
        let supportsStoryDecorations: Bool
        switch mode {
        case .storyEditor, .botPreview: supportsStoryDecorations = true
        default: supportsStoryDecorations = false
        }
        if supportsStoryDecorations, !context.isPremium, """ + _visual("context") + """ {
            self.duckGramVisualStory = true
            let configured = context.currentAppConfiguration.with { $0.data?["stories_suggested_reactions_limit_premium"] as? Double } ?? 3.0
            let limit = configured.isFinite ? Int32(max(1.0, min(100.0, configured))) : 3
            self.duckGramReactionLimit = max(context.userLimits.maxStoriesSuggestedReactions, limit)
        } else {
            self.duckGramVisualStory = false
            self.duckGramReactionLimit = context.userLimits.maxStoriesSuggestedReactions
        }
        self.subject = subject""")
    replace(editor, "isFormattingLocked: !state.isPremium,",
            "isFormattingLocked: !state.isPremium && !controller.duckGramVisualStory,")
    replace(editor, "guard self.context.isPremium else {",
            "guard self.context.isPremium || self.controller?.duckGramVisualStory == true else {")
    replace(editor, "if self.context.isPremium {", "if self.context.isPremium || self.duckGramVisualStory {")
    replace(editor, "let maxReactionCount = self.context.userLimits.maxStoriesSuggestedReactions",
            "let maxReactionCount = controller.duckGramReactionLimit")
    replace(editor, "let limit = context.userLimits.maxStoriesSuggestedReactions",
            "let limit = self.duckGramReactionLimit")
    replace(editor, "if context.isPremium {\n                let value = presentationData.strings.Story_Editor_TooltipPremiumReactionLimitValue(limit)",
            "if context.isPremium || self.duckGramVisualStory {\n                let value = presentationData.strings.Story_Editor_TooltipPremiumReactionLimitValue(limit)")
    replace(editor, "if !self.context.isPremium {\n            let entities = self.node.entitiesView.entities",
            "if !self.context.isPremium && !self.duckGramVisualStory {\n            let entities = self.node.entitiesView.entities")

    replace(picker, "if controller.context.isPremium {\n                        controller.addLink()",
            f"if controller.context.isPremium || {_visual('controller.context')} {{\n                        controller.addLink()")
    replace(picker, 'iconName: self.context.isPremium ? "Media Editor/Link"',
            f'iconName: (self.context.isPremium || {_visual("self.context")}) ? "Media Editor/Link"')
    replace(picker, "hasPremiumForUse: hasPremium,", f"hasPremiumForUse: hasPremium || {_visual('context')},")

    # The three completion routes collect media attributes separately. Keep
    # the drawing in the rendered photo/video, never submit custom reactions,
    # extra hotspot links or the sticker reference as Telegram capabilities.
    replace(completion, "extension MediaEditorScreenImpl {\n    func requestStoryCompletion",
            """extension MediaEditorScreenImpl {
    private func duckGramStoryArea(_ entity: CodableDrawingEntity, existing: [MediaArea]) -> MediaArea? {
        guard let area = entity.mediaArea else { return nil }
        guard self.duckGramVisualStory else { return area }
        switch area {
        case .link:
            return nil
        case let .reaction(_, reaction, _):
            if case .custom = reaction { return nil }
            let count = existing.reduce(0) { count, value in
                if case .reaction = value { return count + 1 }
                return count
            }
            return count < self.context.userLimits.maxStoriesSuggestedReactions ? area : nil
        default:
            return area
        }
    }

    private func duckGramStoryCaption(_ caption: NSAttributedString) -> NSAttributedString {
        if self.duckGramVisualStory {
            return NSAttributedString(string: caption.string)
        }
        return convertMarkdownToAttributes(caption)
    }

    private func duckGramIncludeSticker(_ file: TelegramMediaFile) -> Bool {
        return !self.duckGramVisualStory || !(file.isPremiumSticker || file.isPremiumEmoji)
    }

    func requestStoryCompletion""")
    replace(completion, "if let mediaArea = entity.mediaArea {",
            "if let mediaArea = self.duckGramStoryArea(entity, existing: mediaAreas) {", 3)
    replace(completion, "stickers.append(file.media)",
            "if self.duckGramIncludeSticker(file.media) { stickers.append(file.media) }", 4)
    replace(completion, "caption = convertMarkdownToAttributes(caption)",
            "caption = self.duckGramStoryCaption(caption)", 2)
    replace(completion, "caption: convertMarkdownToAttributes(item.caption),",
            "caption: self.duckGramStoryCaption(item.caption),")


LANGUAGES = "SettingsUI/Sources/Language Selection/LocalizationListControllerNode.swift"
CHAT = "TelegramUI/Sources/"
DICTATION = C + "Chat/ChatInputDictation/Sources/ChatInputDictationModels.swift"
TEXT = "TelegramCore/Sources/TelegramEngine/Messages/Translate.swift"
TRANSLATION = "TranslateUI/Sources/ChatTranslation.swift"


# The stock enableLocalIfPossible implementation falls back to a network
# request, and always sends polls, transcriptions and rich text to Telegram.
# This path only calls the existing Apple TranslationSession adapter.
_LOCAL_TRANSLATION = """
private func duckGramTranslationParts(_ message: Message) -> [String] {
    if message.attributes.contains(where: { $0 is RichTextMessageAttribute }) { return [] }
    if let poll = message.media.first as? TelegramMediaPoll {
        var parts = [poll.text] + poll.options.map { $0.text }
        if let solution = poll.results.solution {
            parts.append(solution.text)
        }
        return parts
    }
    if !message.text.isEmpty { return [message.text] }
    if let voice = message.attributes.first(where: { $0 is AudioTranscriptionMessageAttribute }) as? AudioTranscriptionMessageAttribute,
       !voice.isPending, !voice.text.isEmpty {
        return [voice.text]
    }
    return []
}

public extension TelegramEngine.Messages {
    func duckGramTranslateOnDevice(ids: [EngineMessage.Id], fromLang: String?, toLang: String) -> Signal<Never, NoError> {
        guard let service = engineExperimentalInternalTranslationService, let fromLang,
              !fromLang.isEmpty, !toLang.isEmpty, fromLang != toLang, !ids.isEmpty else {
            return .complete()
        }
        let account = self.account
        return account.postbox.transaction { transaction -> [MessageId: [String]] in
            var parts: [MessageId: [String]] = [:]
            for id in ids {
                if let message = transaction.getMessage(id) {
                    let source = duckGramTranslationParts(message)
                    if !source.isEmpty { parts[id] = source }
                }
            }
            return parts
        }
        |> mapToSignal { sources -> Signal<Never, NoError> in
            var inputs: [AnyHashable: String] = [:]
            for source in sources.values {
                for text in source where !text.isEmpty {
                    inputs[AnyHashable(text)] = text
                }
            }
            guard !inputs.isEmpty else { return .complete() }
            return service.translate(texts: inputs, fromLang: fromLang, toLang: toLang)
            |> mapToSignal { translated -> Signal<Never, NoError> in
                guard let translated, VisualGramLocalAppearance.shared.hasVisualPremium(accountId: account.peerId) else {
                    return .complete()
                }
                return account.postbox.transaction { transaction -> Void in
                    for (id, source) in sources {
                        guard let original = transaction.getMessage(id), duckGramTranslationParts(original) == source else {
                            continue
                        }
                        let parts: [String] = source.compactMap { text in
                            if text.isEmpty { return "" }
                            return translated[AnyHashable(text)]
                        }
                        guard parts.count == source.count, let title = parts.first, !title.isEmpty else { continue }
                        var options: [TranslationMessageAttribute.Additional] = []
                        var solution: TranslationMessageAttribute.Additional?
                        if let poll = original.media.first as? TelegramMediaPoll {
                            for i in poll.options.indices {
                                options.append(TranslationMessageAttribute.Additional(text: parts[i + 1], entities: []))
                            }
                            if poll.results.solution != nil, let value = parts.last {
                                solution = TranslationMessageAttribute.Additional(text: value, entities: [])
                            }
                        }
                        let translation = TranslationMessageAttribute(text: title, entities: [], additional: options, pollSolution: solution, toLang: toLang)
                        transaction.updateMessage(id, update: { currentMessage in
                            let storeForwardInfo = currentMessage.forwardInfo.flatMap(StoreMessageForwardInfo.init)
                            var attributes = currentMessage.attributes.filter { !($0 is TranslationMessageAttribute) }
                            attributes.append(translation)
                            return .update(StoreMessage(id: currentMessage.id, customStableId: nil, globallyUniqueId: currentMessage.globallyUniqueId, groupingKey: currentMessage.groupingKey, threadId: currentMessage.threadId, timestamp: currentMessage.timestamp, flags: StoreMessageFlags(currentMessage.flags), tags: currentMessage.tags, globalTags: currentMessage.globalTags, localTags: currentMessage.localTags, forwardInfo: storeForwardInfo, authorId: currentMessage.author?.id, text: currentMessage.text, attributes: attributes, media: currentMessage.media))
                        })
                    }
                }
                |> ignoreValues
            }
        }
    }
}
"""


def _language(modules):
    # Only the device gate is extended. Never set the subscription bit for
    # cloud transcription, the trial limit or a different device's preferences.
    replace(modules / DICTATION, ".allows(isPremium: context.isPremium)",
            f".allows(isPremium: context.isPremium || {_visual('context')})")

    anchor = "public var engineExperimentalInternalTranslationService: ExperimentalInternalTranslationService?"
    replace(modules / TEXT, anchor, anchor + "\n" + _LOCAL_TRANSLATION)
    translation = modules / TRANSLATION
    anchor = "public func translateMessageIds(context: AccountContext,"
    replace(translation, anchor,
            """public func duckGramCanTranslateOnDevice(_ context: AccountContext) -> Bool {
    if #available(iOS 18.0, macCatalyst 26.0, *) {
        return !context.isPremium && """ + _visual("context") + """ && canTranslateChats(context: context)
    }
    return false
}

""" + anchor)
    anchor = "return context.engine.messages.translateMessages(messageIds: messageIdsToTranslate,"
    replace(translation, anchor, """if duckGramCanTranslateOnDevice(context) {
            return context.engine.messages.duckGramTranslateOnDevice(ids: messageIdsToTranslate, fromLang: fromLang, toLang: toLang)
        }
        """ + anchor)

    replace(modules / LANGUAGES, "let isPremium = peer?.isPremium ?? false",
            "let isPremium = (peer?.isPremium ?? false) || duckGramCanTranslateOnDevice(strongSelf.context)")
    replace(modules / CHAT / "ChatControllerContentData.swift",
            "if (isPremium || maybeSuggestPremium || hasAutoTranslate) && !isHidden {",
            "if (isPremium || maybeSuggestPremium || hasAutoTranslate || duckGramCanTranslateOnDevice(context)) && !isHidden {")
    node = modules / CHAT / "ChatControllerNode.swift"
    replace(node, "import TranslateHeaderPanelComponent\n", "import TranslateHeaderPanelComponent\nimport TranslateUI\n")
    replace(node, "isPremium: self.chatPresentationInterfaceState.isPremium,\n                        isActive: translationState.isEnabled,",
            "isPremium: self.chatPresentationInterfaceState.isPremium || duckGramCanTranslateOnDevice(self.context),\n                        isActive: translationState.isEnabled,")
    replace(modules / CHAT / "ChatHistoryListNode.swift",
            "if let translationState, (isPremium || autoTranslate)  && translationState.isEnabled {",
            "if let translationState, (isPremium || autoTranslate || duckGramCanTranslateOnDevice(context)) && translationState.isEnabled {")



RICH = C + "RichTextAttachmentScreen/Sources/RichTextAttachmentScreen.swift"
EFFECTS = "ChatSendMessageActionUI/Sources/ChatSendMessageContextScreen.swift"
PAGER = C + "EntityKeyboard/Sources/EmojiPagerContentSignals.swift"
KEYBOARD = C + "ChatEntityKeyboardInputNode/Sources/ChatEntityKeyboardInputNode.swift"
PEEK = "StickerPeekUI/Sources/StickerPreviewPeekContent.swift"
GRID = "StickerPackPreviewUI/Sources/StickerPackPreviewGridItem.swift"


def _composition(modules):
    # Rich documents remain fully editable. Keep the actual send guard and
    # the restriction on long-press send (it doesn't confirm a fallback).
    rich = modules / RICH
    visual = _visual("component.context")
    replace(rich, "additionalLeftIcon: component.context.isPremium ? nil :",
            f"additionalLeftIcon: (component.context.isPremium || {visual}) ? nil :", 5)
    replace(rich, "showsPremiumBadge: !component.context.isPremium",
            f"showsPremiumBadge: !component.context.isPremium && !{visual}", 4)
    replace(rich, "if !self.didShowPremiumToast && isSendRichFormattingLocked {",
            f"if !self.didShowPremiumToast && isSendRichFormattingLocked && !{visual} {{")
    replace(rich, "isLocked: isSendRichFormattingLocked,",
            f"isLocked: isSendRichFormattingLocked && !{visual},")
    for path, secret, indent in [(rich, "componentView.isSecretChat", 12),
                                 (modules / CHAT / "ChatControllerNode.swift", "isSecretChat", 24)]:
        anchor = "\n" + " " * indent + "actions.append(TextAlertAction(type: .defaultAction, title: strings.RichText_SubscribeToPremium,"
        replace(path, f"if !{secret} {{" + anchor,
                f"if !{secret} && !{_visual('self.context')} {{" + anchor)
        replace(path, ": strings.RichText_RemoveFormattingText //TODOLANG",
                ': (' + _visual("self.context") + ' ? "В Telegram можно отправить этот текст без расширенного оформления." : strings.RichText_RemoveFormattingText) //TODOLANG')

    # The selected effect is used for the live animation only. Exclude paid
    # effects both from all four send actions and from draft callbacks.
    effects = modules / EFFECTS
    selection = "private var selectedMessageEffect: AvailableMessageEffects.MessageEffect?"
    replace(effects, selection, selection + """
        private var sendableMessageEffect: AvailableMessageEffects.MessageEffect? {
            guard let selected = self.selectedMessageEffect, let component = self.component else { return nil }
            if selected.isPremium && !component.context.isPremium {
                return nil
            }
            return selected
        }""")
    replace(effects, "self.selectedMessageEffect.flatMap", "self.sendableMessageEffect.flatMap", 7)
    replace(effects, "if !component.isPremium, case let .custom(sourceEffectId)",
            f"if !component.isPremium, !{visual}, case let .custom(sourceEffectId)")
    replace(effects, "title: presentationData.strings.Chat_MessageEffectMenu_TitleAddEffect,",
            f'title: (!component.context.isPremium && {visual}) ? "Эффекты Premium — только предпросмотр" : presentationData.strings.Chat_MessageEffectMenu_TitleAddEffect,')
    effect_map = "|> map { hasPremium, availableMessageEffects, searchCategories -> EmojiPagerContentComponent in"
    replace(modules / PAGER, effect_map, effect_map + "\n            let canPreviewEffects = hasPremium || " + _visual("context"))
    replace(modules / PAGER, "if !hasPremium && item.isPremium {",
            "if !canPreviewEffects && item.isPremium {", 2)

    # A tap on a Premium sticker opens the native full animation instead of
    # sending the file. The existing long-press lock still suppresses Send.
    keyboard = modules / KEYBOARD
    gate = "if file.isPremiumSticker && !hasPremium {"
    replace(keyboard, gate, gate + """
                            if """ + _visual("context") + """ {
                                var data = context.sharedContext.currentPresentationData.with { $0 }
                                if let theme = interaction.forceTheme {
                                    data = data.withUpdated(theme: theme)
                                }
                                let content = StickerPreviewPeekContent(context: context, theme: data.theme, strings: data.strings, item: .pack(file), menu: [], openPremiumIntro: {})
                                let preview = makePeekController(presentationData: data, content: content, sourceView: { [weak view] in
                                    guard let view else { return nil }
                                    return (view, rect)
                                }, activateImmediately: true)
                                interaction.presentGlobalOverlayController(preview, nil)
                                return
                            }""")
    replace(modules / PEEK, "self.isLocked = isLocked\n        self.isCreating = isCreating",
            f"self.isLocked = isLocked && !(item.file?.isPremiumSticker == true && {_visual('context')})\n        self.isCreating = isCreating")
    # Featured packs, recent stickers and inline suggestions can bypass the
    # main keyboard. Stop the visual selection before creating a real message.
    chat = modules / CHAT / "ChatController.swift"
    replace(chat, "import ContextUI\n", "import ContextUI\nimport StickerPeekUI\n")
    entry = """}, sendSticker: { [weak self] fileReference, silentPosting, schedule, query, clearInput, sourceView, sourceRect, sourceLayer, bubbleUpEmojiOrStickersets in
            guard let strongSelf = self else {
                return false
            }"""
    replace(chat, entry, entry + """
            if fileReference.media.isPremiumSticker, !strongSelf.context.isPremium, """ + _visual("strongSelf.context") + """ {
                let data = strongSelf.presentationData
                let content = StickerPreviewPeekContent(context: strongSelf.context, theme: data.theme, strings: data.strings, item: .pack(fileReference.media), menu: [], openPremiumIntro: {})
                let preview = makePeekController(presentationData: data, content: content, sourceView: { [weak sourceView] in
                    guard let sourceView, let sourceRect else { return nil }
                    return (sourceView, sourceRect)
                }, activateImmediately: true)
                strongSelf.presentInGlobalOverlay(preview)
                return false
            }""")

    grid = modules / GRID
    replace(grid, "self.animationNode?.alpha = isLocked ? 0.5 : 1.0\n            self.imageNode.alpha = isLocked ? 0.5 : 1.0",
            f"""let dimLockedItem = isLocked && !{_visual('context')}
            self.animationNode?.alpha = dimLockedItem ? 0.5 : 1.0
            self.imageNode.alpha = dimLockedItem ? 0.5 : 1.0""")



WALLPAPER = C + "Settings/WallpaperGalleryScreen/Sources/"
ACCENT = C + "Settings/ThemeAccentColorScreen/Sources/ThemeAccentColorControllerNode.swift"


def _wallpaper(modules):
    # For a local-only account expose just the native Apply For Me action,
    # never send a "for both" request from either editor.
    toolbar = modules / WALLPAPER / "WallpaperGalleryToolbarNode.swift"
    replace(toolbar, "    case setPeer(String, Bool)", "    case setPeer(String, Bool)\n    case setPeerLocal")
    replace(toolbar, "case let .setPeer(name, isPremium):",
            "case .setPeerLocal:\n            applyTitle = strings.Wallpaper_ApplyForMe\n        case let .setPeer(name, isPremium):")
    replace(toolbar, "case .set, .setPeer, .setChannel:", "case .set, .setPeer, .setPeerLocal, .setChannel:")
    wallpaper = modules / WALLPAPER / "WallpaperGalleryController.swift"
    accent = modules / ACCENT
    for path, ctx in [(wallpaper, "self.context"), (accent, "context"), (accent, "self.context")]:
        value = f".setPeer(peer.compactDisplayTitle, {ctx}.isPremium)"
        replace(path, "doneButtonType = " + value,
                f"doneButtonType = (!{ctx}.isPremium && {_visual(ctx)}) ? .setPeerLocal : {value}")
    replace(wallpaper, "case .user = peer {\n            toolbarHeight += 58.0",
            f"case .user = peer, self.context.isPremium || !{_visual('self.context')} {{\n            toolbarHeight += 58.0")
    replace(accent, "!self.state.displayPatternPanel {\n            toolbarBottomInset += 58.0",
            f"!self.state.displayPatternPanel, self.context.isPremium || !{_visual('self.context')} {{\n            toolbarBottomInset += 58.0")
    replace(accent, "apply(strongSelf.state, strongSelf.serviceBackgroundColor, forBoth)",
            "apply(strongSelf.state, strongSelf.serviceBackgroundColor, forBoth && (strongSelf.context.isPremium || !" + _visual("strongSelf.context") + "))")



def apply_premium_editors(root: Path, project: Path):
    modules = root / "submodules"
    _avatar(modules / AVATAR)
    _qr(modules)
    _quality(modules)
    _media(modules)
    _language(modules)
    _composition(modules)
    _wallpaper(modules)
