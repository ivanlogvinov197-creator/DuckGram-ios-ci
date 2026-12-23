from prepare_native import replace


def apply_december(root):
    modules = root / "submodules"
    ui = modules / "TelegramUI/Sources"
    menu = ui / "ChatControllerOpenAttachmentMenu.swift"
    replace(menu, "                |> map { attachMenuBots, shortcutMessageList in", """                |> deliverOnMainQueue
                |> map { attachMenuBots, shortcutMessageList in""")
    replace(menu, "for bot in attachMenuBots {", """var seenBots = Set<EnginePeer.Id>()
                    for bot in attachMenuBots where seenBots.insert(bot.peer.id).inserted {""")
    replace(menu, "combineLatest(queue: Queue.mainQueue(), buttons, dataSettings).startStandalone", """(combineLatest(queue: Queue.mainQueue(), buttons, dataSettings)
                |> take(1)
                |> deliverOnMainQueue).startStandalone""")
    replace(menu, "guard strongSelf.attachmentController == nil else", """guard strongSelf.attachmentController == nil,
                      strongSelf.isNodeLoaded, strongSelf.displayNode.view.window != nil,
                      !strongSelf.isBeingDismissed else""")
    attachment = modules / "AttachmentUI/Sources/AttachmentController.swift"
    replace(attachment, r'return "app_\(bot.shortName)"', r'return "app_\(bot.peer.id.toInt64())"')
    replace(attachment, "let frame = button.convert(button.bounds, to: self.view)", """guard let window = button.window, window === self.view.window else { return nil }
            let frame = button.convert(button.bounds, to: self.view)""")

    privacy = modules / "SettingsUI/Sources/Privacy and Security"
    screen = privacy / "IncomingMessagePrivacyScreen.swift"
    replace(screen, "isPremium: Bool, configuration: StarsSubscriptionConfiguration", "isPremium: Bool, demo: Bool, configuration: StarsSubscriptionConfiguration")
    replace(screen, "if configuration.paidMessagesAvailable {", "if configuration.paidMessagesAvailable || demo {")
    replace(screen, "isEnabled: isPremium))", "isEnabled: isPremium || demo))", 2)
    replace(screen, "    let initialState = IncomingMessagePrivacyScreenState(\n        updatedValue: value,", """    let store = VisualGramLocalAppearance.shared
    let local = store.appearance(accountId: context.account.peerId)
    let demo = !context.isPremium && VisualGramActivation.shared.hasAccess
    var initialValue = value
    if demo, local.enabled, let price = local.demoMessageStars, price > 0 {
        initialValue = .paidMessages(StarsAmount(value: price, nanos: 0))
    }
    let initialState = IncomingMessagePrivacyScreenState(
        updatedValue: initialValue,""")
    replace(screen, "isPremium: context.isPremium, configuration: configuration", "isPremium: context.isPremium, demo: demo, configuration: configuration")
    replace(screen, "        if !context.isPremium, case .paidMessages = updatedValue {", """        if demo {
            guard updatedValue != initialValue else { return true }
            if case let .paidMessages(amount) = updatedValue {
                guard amount.value > 0, amount.value <= 1000000 else { return false }
                store.update(accountId: context.account.peerId) {
                    $0.enabled = true
                    $0.demoMessageStars = amount.value
                }
                return store.appearance(accountId: context.account.peerId).demoMessageStars == amount.value
            } else if local.demoMessageStars != nil {
                store.update(accountId: context.account.peerId) { $0.demoMessageStars = nil }
                return store.appearance(accountId: context.account.peerId).demoMessageStars == nil
            }
        }
        if !context.isPremium, case .paidMessages = updatedValue {""")
    parent = privacy / "PrivacyAndSecurityController.swift"
    replace(parent, "private func privacyAndSecurityControllerEntries(\n", "private func privacyAndSecurityControllerEntries(\n    demoPrice: Int64?,\n")
    replace(parent, "privacyAndSecurityControllerEntries(presentationData:", "privacyAndSecurityControllerEntries(demoPrice: VisualGramLocalAppearance.shared.appearance(accountId: context.account.peerId).demoMessageStars, presentationData:")
    replace(parent, "            let label: String\n            switch effectiveValue", """            if !isPremium, let demoPrice, demoPrice > 0 {
                effectiveValue = .paidMessages(StarsAmount(value: demoPrice, nanos: 0))
            }
            let label: String
            switch effectiveValue""")

    replace(parent, "        statePromise.get(),", """        combineLatest(statePromise.get(), VisualGramLocalAppearance.shared.changes)
        |> map { state, _ in state },""")

    node = ui / "ChatControllerNode.swift"
    replace(node, "    private func presentLocalPaidMessageConfirmation() -> Bool {", """    private let demoPriceDisposable = MetaDisposable()
    private var demoInputState: ChatPresentationInterfaceState {
        let state = self.chatPresentationInterfaceState
        guard state.sendPaidMessageStars == nil, state.subject == nil,
              state.interfaceState.editMessage == nil,
              case let .peer(id) = state.chatLocation, id.namespace == Namespaces.Peer.CloudUser,
              id != self.context.account.peerId else { return state }
        let owner = VisualGramLocalAppearance.shared.appearance(accountId: self.context.account.peerId, targetPeerId: id)
        guard owner.enabled, let price = owner.demoMessageStars, (1...1000000).contains(price) else { return state }
        return state.updatedSendPaidMessageStars(StarsAmount(value: price, nanos: 0))
    }

    private func presentLocalPaidMessageConfirmation() -> Bool {""")
    replace(node, "let state = self.chatPresentationInterfaceState\n        guard store.visualStarsBalance", "let state = self.demoInputState\n        guard store.visualStarsBalance")
    replace(node, "let current = self.chatPresentationInterfaceState\n            return current.chatLocation.peerId == peerId", "let current = self.demoInputState\n            return current.chatLocation.peerId == peerId")
    replace(node, "                        if let _ = self.chatPresentationInterfaceState.sendPaidMessageStars {", """                        if self.chatPresentationInterfaceState.sendPaidMessageStars == nil, self.demoInputState.sendPaidMessageStars != nil {
                            if !self.presentLocalPaidMessageConfirmation() {
                                controller.showVisualGramStarsSpendError(.unavailable)
                            }
                            return
                        }
                        if let _ = self.chatPresentationInterfaceState.sendPaidMessageStars {""")
    replace(node, "isSecondary: false, transition: transition, interfaceState: self.chatPresentationInterfaceState, metrics: layout.metrics, deviceMetrics:", "isSecondary: false, transition: transition, interfaceState: self.demoInputState, metrics: layout.metrics, deviceMetrics:", 2)
    replace(node, "inputPanelNode.supernode !== self ? .immediate : transition, interfaceState: self.chatPresentationInterfaceState,", "inputPanelNode.supernode !== self ? .immediate : transition, interfaceState: self.demoInputState,")
    replace(node, "        self.textInputPanelNode?.sendMessage = { [weak self] in", """        self.demoPriceDisposable.set((VisualGramLocalAppearance.shared.changes
        |> deliverOnMainQueue
        |> map { [weak self] _ -> Int64? in self?.demoInputState.sendPaidMessageStars?.value }
        |> distinctUntilChanged).start(next: { [weak self] _ in
            self?.requestLayout(.immediate)
        }))
        self.textInputPanelNode?.sendMessage = { [weak self] in""")
    replace(node, "    deinit {\n", "    deinit {\n        self.demoPriceDisposable.dispose()\n")

    stars = modules / "TelegramUI/Components/Stars"
    history = stars / "StarsTransactionsScreen/Sources/StarsTransactionsListPanelComponent.swift"
    replace(history, "                    let itemSubtitle: String?", "                    var itemSubtitle: String?")
    replace(history, "                    let itemLabel: NSAttributedString", """                    if item.id.hasPrefix("vg-grams:"), item.count.currency == .ton {
                        itemTitle = item.title ?? "GRAM"
                        itemSubtitle = item.description
                        if case .unsupported = item.peer {
                            itemPeer = .transaction(item.count.amount.value < 0 ? .outgoing : .incoming)
                        }
                    }
                    let itemLabel: NSAttributedString""")
    detail = stars / "StarsTransactionScreen/Sources/StarsTransactionScreen.swift"
    replace(detail, "titleText = strings.Stars_Transaction_Unsupported_Title", 'titleText = transaction.id.hasPrefix("vg-grams:") ? (transaction.title ?? "GRAM") : strings.Stars_Transaction_Unsupported_Title')
