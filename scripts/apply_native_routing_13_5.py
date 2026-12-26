"""Route local profile preferences through the native Telegram 13.5 screens."""
from prepare_native import replace


def apply_routing_13_5(root):
    shared = root / "submodules/TelegramUI/Sources/SharedAccountContext.swift"
    replace(shared,
        "debugFlag: context.sharedContext.immediateExperimentalUISettings.profileV2, botHasProfileWidget: false,",
        "debugFlag: VisualGramLocalAppearance.shared.appearance(accountId: context.account.peerId).profileV2Enabled ?? true, botHasProfileWidget: false,")
    settings = root / "submodules/TelegramUI/Components/Settings/SettingsModel/Sources/SettingsRows.swift"
    replace(settings, "    return (count, limit, count >= limit)\n",
            "    return (count, limit, false)\n")

    gift = root / "submodules/TelegramUI/Components/Gifts/GiftViewScreen/Sources/GiftViewScreen.swift"
    route_gift_actions(gift)
    signatures = {
        "func canSellOnchain(_ gift: StarGift.UniqueGift) -> Bool": "false",
        "func isMyListedOnchainSale(_ gift: StarGift.UniqueGift) -> Bool": "false",
        "func onchainProfileDisplayState(_ gift: StarGift.UniqueGift) -> Bool?": "nil",
        "func unlistGiftOnchain(_ gift: StarGift.UniqueGift)": "",
        "private func unlistGiftOnchainWithSigningAccess(_ gift: StarGift.UniqueGift)": "",
        "func resellGiftOnchain(_ gift: StarGift.UniqueGift, update: Bool)": "",
        "private func resellGiftOnchainWithSigningAccess(_ gift: StarGift.UniqueGift, update: Bool)": "",
        "func openGiftOnchainBuyOffer()": "",
    }
    for signature, result in signatures.items():
        entry = "        " + signature + " {\n"
        replace(gift, entry, entry + f"            guard !self.isVisualGramGift else {{ return {result} }}\n")


def route_gift_actions(gift):
    # Profile and message references carry provenance. A collectible's public
    # slug can also belong to a perfectly real copy in the same profile.
    replace(gift, '''            if case let .message(message) = self.subject, message.id.namespace == Int32.max - 42 {
                return VisualGramLocalAppearance.shared.localReference(messageId: message.id)
            }
            if VisualGramLocalAppearance.isLocalReference(self.subject.arguments?.reference) { return self.subject.arguments?.reference }
            if case let .unique(gift) = self.subject.arguments?.gift { return VisualGramLocalAppearance.shared.localReference(slug: gift.slug) }
            return nil
''', '''            if let controller = self.getController() as? GiftViewScreen, controller.visualGramPreview { return nil }
            switch self.subject {
            case let .message(message):
                guard message.id.namespace == Int32.max - 42, message.flags.contains(.Incoming) else { return nil }
                // Chat message ids name the conversation. The corresponding
                // received gift lives under the signed-in account.
                let owner = self.context.account.peerId
                let reference = StarGiftReference.message(messageId: EngineMessage.Id(peerId: owner, namespace: message.id.namespace, id: message.id.id))
                guard let local = VisualGramLocalAppearance.shared.localGift(accountId: owner, reference: reference),
                      local.counterpartyId == message.id.peerId.toInt64(), local.direction == .received, local.isHistoryOnly != true else { return nil }
                return reference
            case let .profileGift(owner, item):
                guard VisualGramLocalAppearance.isLocalReference(item.reference), case let .message(id) = item.reference,
                      id.peerId == owner else { return nil }
                return item.reference
            case let .uniqueGift(gift, _):
                return VisualGramLocalAppearance.shared.localCatalogReference(gift)
            default:
                return nil
            }
''')
    replace(gift, '''        var canDeleteGift: Bool {
            guard let arguments = self.subject.arguments, arguments.reference != nil, case let .generic(gift) = arguments.gift, gift.availability == nil else {
''', '''        var canDeleteGift: Bool {
            if self.isVisualGramGift {
                guard case .generic = self.subject.arguments?.gift else { return false }
                return self.visualGramCanManage
            }
            guard let arguments = self.subject.arguments, arguments.reference != nil, case let .generic(gift) = arguments.gift, gift.availability == nil else {
''')
    replace(gift, '''        func deleteGift() {
            guard let controller = self.getController() as? GiftViewScreen, let arguments = self.subject.arguments, let reference = arguments.reference else {
                return
            }
''', '''        func deleteGift() {
            guard self.canDeleteGift, let controller = self.getController() as? GiftViewScreen,
                  !controller.visualGramPreview, let arguments = self.subject.arguments, case let .generic(gift) = arguments.gift else { return }
            let originalSubject = self.subject
            let isLocal = self.isVisualGramGift
            let accountId = self.context.account.peerId
            guard let reference = isLocal ? self.visualGramReference : arguments.reference,
                  VisualGramLocalAppearance.isLocalReference(reference) == isLocal else { return }
            let localIdentifier = isLocal ? VisualGramLocalAppearance.shared.localGift(accountId: accountId, reference: reference)?.identifier : nil
            guard !isLocal || localIdentifier != nil else { return }
''')
    replace(gift, '''                text: presentationData.strings.Gift_Delete_Text,
''', '''                text: isLocal ? "Подарок исчезнет из вашего профиля в DuckGram. Подарки Telegram останутся на месте." : "Это настоящий подарок Telegram. Удаление затронет все устройства.\\n\\n" + presentationData.strings.Gift_Delete_Text,
''')
    replace(gift, '''                        if let controller, let deleteGift = controller.deleteGift {
''', '''                        guard controller != nil, self.context.account.peerId == accountId, self.subject == originalSubject,
                              self.isVisualGramGift == isLocal, controller?.visualGramPreview == false else { return }
                        if isLocal {
                            guard let localIdentifier, self.visualGramReference == reference,
                                  VisualGramLocalAppearance.shared.deleteLocalOrdinaryGift(accountId: accountId, reference: reference, expectedIdentifier: localIdentifier, expectedGiftId: gift.id) else {
                                self.showAttributeInfo(tag: self.statusTag, text: "Не удалось удалить подарок. Откройте его заново.")
                                return
                            }
                        } else if let controller, let deleteGift = controller.deleteGift {
''')
    replace(gift, '''                        guard VisualGramLocalAppearance.shared.transferLocalGift(accountId: context.account.peerId, reference: reference, recipientPeerId: recipient, now: context.account.network.getApproximateRemoteTimestamp()) else {
''', '''                        guard self.visualGramReference == reference, self.visualGramCanTransfer,
                              let local = VisualGramLocalAppearance.shared.localGift(accountId: context.account.peerId, reference: reference),
                              case let .unique(current) = local.gift, current.slug == gift.slug, current.id == gift.id,
                              VisualGramLocalAppearance.shared.transferLocalGift(accountId: context.account.peerId, reference: reference, recipientPeerId: recipient, now: context.account.network.getApproximateRemoteTimestamp()) else {
''')
