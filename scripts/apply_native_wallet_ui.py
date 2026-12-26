from prepare_native import replace


def apply_wallet_send(wallet_send):
    source = wallet_send / "Sources/WalletSendScreen.swift"
    replace(source, "    let peer: EnginePeer?\n    let resolvedAddress:", "    let peer: EnginePeer?\n    let visualGram: Bool\n    let resolvedAddress:")
    replace(source, "        peer: EnginePeer?,\n        resolvedAddress:", "        peer: EnginePeer?,\n        visualGram: Bool = false,\n        resolvedAddress:")
    replace(source, "        self.peer = peer\n        self.resolvedAddress", "        self.peer = peer\n        self.visualGram = visualGram\n        self.resolvedAddress")
    replace(source, "        if lhs.peer != rhs.peer {", "        if lhs.peer != rhs.peer || lhs.visualGram != rhs.visualGram {")
    replace(source, "        private func resolvePeerAddressIfNeeded() {\n", "        private func resolvePeerAddressIfNeeded() {\n            guard self.component?.visualGram != true else { return }\n")
    replace(source, "            guard let walletAddress = self.walletAddress else {\n                return\n            }\n            let receiveController", """            if component.visualGram {
                let receive = component.context.sharedContext.makeWalletReceiveScreen(context: component.context, address: VisualGramLocalAppearance.visualWalletAddress(peerId: component.context.account.peerId))
                if let parent = (controller as? AttachmentContainable)?.parentController() {
                    parent.push(receive)
                } else {
                    controller.push(receive)
                }
                return
            }
            guard let walletAddress = self.walletAddress else {
                return
            }
            let receiveController""")
    replace(source, "                content: content,\n                actions: [\n                    AlertScreen.Action(title: strings.Common_Cancel),", """                content: component.visualGram ? Array(content.dropLast()) : content,
                actions: [
                    AlertScreen.Action(title: strings.Common_Cancel),""")
    replace(source, "        private func send() {\n", """        private func send() {
            if let component = self.component, component.visualGram {
                self.sendVisualGram(component: component)
                return
            }
""")
    replace(source, "        /// A send while transfers are faked", """        private func sendVisualGram(component: WalletSendScreenComponent) {
            guard let controller = self.environment?.controller() as? WalletSendScreen,
                  !self.recipientAddress.isEmpty, self.isVisible, self.commentSessionAvailable,
                  self.amount > 0, !self.isSubmittingTransfer, self.transferPreviewController == nil,
                  let balance = self.walletBalance, self.amount <= balance else { return }
            self.finishOpening(animated: true)
            self.amountField.endEditing(true)
            // Like performSend, preview only a raw address. Peer transfers finish on this form.
            if let peer = component.peer {
                let transferId = UUID().uuidString
                let accountId = component.context.account.peerId
                let recipient = peer.id
                let amount = self.amount
                let comment = self.comment
                self.isSubmittingTransfer = true
                self.amountField.isUserInteractionEnabled = false
                self.requestUpdate(transition: .immediate)
                Queue.concurrentDefaultQueue().async { [weak self, weak controller] in
                    let result = VisualGramLocalAppearance.shared.transferLocalGrams(
                        accountId: accountId, to: recipient, amount: amount, comment: comment,
                        now: Int32(clamping: Int64(Date().timeIntervalSince1970)), transferId: transferId
                    )
                    Queue.mainQueue().async { [weak self, weak controller] in
                        guard let self, let controller, self.component?.walletContext === component.walletContext,
                              self.component?.peer?.id == recipient, self.component?.visualGram == true else { return }
                        if result == .sent {
                            self.closeAfterTransferRegistration(transferId, component: component, controller: controller)
                        } else {
                            self.isSubmittingTransfer = false
                            self.cancelPendingSend()
                            self.requestUpdate(transition: .easeInOut(duration: 0.2))
                            if self.isVisible {
                                self.presentTransferError(result == .insufficientBalance ? .insufficientBalance(required: amount) : .unavailable)
                            }
                        }
                    }
                }
                return
            }
            let preview = component.context.sharedContext.makeVisualGramTransactionPreviewScreen(
                context: component.context,
                updatedPresentationData: self.currentPresentationData(for: component),
                walletContext: component.walletContext,
                address: self.recipientAddress,
                recipientPeer: nil,
                amount: self.amount,
                comment: self.comment,
                dismissSendScreen: { [weak controller] in
                    guard let controller else { return }
                    if let parent = controller.parentController() {
                        parent.dismiss(animated: false)
                    } else if let navigation = controller.navigationController as? NavigationController {
                        let remaining = navigation.viewControllers.filter { $0 !== controller }
                        navigation.setViewControllers(remaining, animated: false)
                    } else {
                        controller.dismiss(animated: false)
                    }
                    component.completed?()
                }
            )
            if let animation = component.transferAnimation {
                (preview as? WalletSendTransferAnimationController)?.transferAnimation = { [weak controller] id, source in
                    controller?.transferAnimationWillStart?(id)
                    return animation(id, source)
                }
            }
            self.transferPreviewController = preview
            (controller.parentController() ?? controller).push(preview)
        }

        /// A send while transfers are faked""")
    # Demo transfers are already persisted locally, so no live wallet submission will exist.
    replace(source, "                      controller?.peerTransferSubmission != nil else {", "                      (component.visualGram || controller?.peerTransferSubmission != nil) else {")
    replace(source, "                let stillExists = component.walletContext.stateValue.transactions.items.contains(where: {", "                let stillExists = component.visualGram || component.walletContext.stateValue.transactions.items.contains(where: {")
    replace(source, "                let observedWalletContext = component.walletContext\n", """                if component.visualGram {
                    self.walletDisposable.set((VisualGramLocalAppearance.shared.changes |> deliverOnMainQueue).start(next: { [weak self] _ in
                        guard let self else { return }
                        self.walletBalance = VisualGramLocalAppearance.shared.localGramBalance(accountId: component.context.account.peerId)
                        self.walletIsLoading = false
                        if !self.isUpdating { self.requestUpdate(transition: .easeInOut(duration: 0.2)) }
                    }))
                } else {
                let observedWalletContext = component.walletContext
""")
    replace(source, "                }))\n            }\n\n            if self.isVisible {\n                self.resolvePeerAddressIfNeeded()", "                }))\n                }\n            }\n\n            if self.isVisible {\n                self.resolvePeerAddressIfNeeded()")
    replace(source, "                        isLoading: recipientDisplay == .loading,", "                        isLoading: !component.visualGram && recipientDisplay == .loading,")
    replace(source, "                        unavailableText: recipientDisplay == .unavailable", "                        unavailableText: !component.visualGram && recipientDisplay == .unavailable")
    replace(source, "                && self.walletInfo != nil\n", "                && (component.visualGram || self.walletInfo != nil)\n")
    replace(source, "    private var refreshBalanceOnOpen: Bool", "    private var refreshBalanceOnOpen: Bool\n    private let visualGram: Bool")
    replace(source, "        peer: EnginePeer,\n        walletContext: WalletContext,", "        peer: EnginePeer,\n        walletContext: WalletContext,\n        visualGram: Bool = false,")
    replace(source, "        self.refreshBalanceOnOpen = refreshBalanceOnOpen", "        self.refreshBalanceOnOpen = refreshBalanceOnOpen\n        self.visualGram = visualGram", expected=2)
    replace(source, "        address: String,\n        initialAmountNanograms: Int64? = nil,\n        refreshBalanceOnOpen: Bool = true,\n        transferAnimation: WalletSendTransferAnimation? = nil,\n        completed: (() -> Void)? = nil\n    ) {\n        self.walletContext = walletContext\n        self.refreshBalanceOnOpen = refreshBalanceOnOpen\n        self.visualGram = visualGram", "        address: String,\n        initialAmountNanograms: Int64? = nil,\n        refreshBalanceOnOpen: Bool = true,\n        transferAnimation: WalletSendTransferAnimation? = nil,\n        completed: (() -> Void)? = nil\n    ) {\n        self.walletContext = walletContext\n        self.refreshBalanceOnOpen = refreshBalanceOnOpen\n        self.visualGram = false")
    replace(source, "                peer: peer,\n                resolvedAddress:", "                peer: peer,\n                visualGram: visualGram,\n                resolvedAddress:")
    replace(source, "        address: String,\n        initialAmountNanograms: Int64? = nil,", "        address: String,\n        visualGram: Bool = false,\n        initialAmountNanograms: Int64? = nil,")
    replace(source, "        self.visualGram = false\n", "        self.visualGram = visualGram\n")
    replace(source, "                peer: nil,\n                resolvedAddress: nil,", "                peer: nil,\n                visualGram: visualGram,\n                resolvedAddress: nil,")
    replace(source, "                if !component.initialAddress.isEmpty {\n                    self.applyRecipient(component.initialAddress)", """                if component.visualGram {
                    let address = component.peer.map { VisualGramLocalAppearance.visualWalletAddress(peerId: $0.id) }
                        ?? visualGramTransferAddress(component.initialAddress) ?? ""
                    self.updateRecipient(address: address, publicKey: nil)
                } else if !component.initialAddress.isEmpty {
                    self.applyRecipient(component.initialAddress)""")
    replace(source, "            let presentationData = self.currentPresentationData(for: component).initial\n            let title: String", """            let presentationData = self.currentPresentationData(for: component).initial
            if component.visualGram {
                let receive = component.context.sharedContext.makeWalletReceiveScreen(context: component.context, address: self.recipientAddress, isOwnWallet: false)
                if let parent = (controller as? AttachmentContainable)?.parentController() {
                    parent.push(receive)
                } else {
                    controller.push(receive)
                }
                return
            }
            let title: String""")
    replace(source, "        if self.gaslessInfoDisposable == nil {", "        guard !self.visualGram else { return }\n        if self.gaslessInfoDisposable == nil {")


def apply_wallet_dashboard(ui):
    wallet = ui / "Components/Wallet"
    screen = wallet / "WalletScreen/Sources/WalletScreen.swift"
    replace(screen, "    let opensCollectibles: Bool\n", "    let opensCollectibles: Bool\n    let visualGram: Bool\n")
    replace(screen, "        opensCollectibles: Bool\n", "        opensCollectibles: Bool,\n        visualGram: Bool\n")
    replace(screen, "        self.opensCollectibles = opensCollectibles", "        self.opensCollectibles = opensCollectibles\n        self.visualGram = visualGram")
    replace(screen, "            && lhs.opensCollectibles == rhs.opensCollectibles", "            && lhs.opensCollectibles == rhs.opensCollectibles\n            && lhs.visualGram == rhs.visualGram")
    replace(screen, "    private let walletContext: WalletContext\n", "    private let walletContext: WalletContext\n    private let visualGram: Bool\n")
    replace(screen, "        opensCollectibles: Bool = false\n", "        opensCollectibles: Bool = false,\n        visualGram: Bool = false\n")
    replace(screen, "        self.walletContext = walletContext\n        let updatedPresentationData", "        self.walletContext = walletContext\n        self.visualGram = visualGram\n        let updatedPresentationData")
    replace(screen, "                opensCollectibles: opensCollectibles\n", "                opensCollectibles: opensCollectibles,\n                visualGram: visualGram\n")
    replace(screen, "        if self.walletScreenUpdatesDisposable == nil {", "        if !self.visualGram && self.walletScreenUpdatesDisposable == nil {")
    replace(screen, "        componentView.refreshTwoStepAuth()\n        componentView.reloadPreviousWallets()", "        if !self.visualGram {\n            componentView.refreshTwoStepAuth()\n            componentView.reloadPreviousWallets()\n        }")
    replace(screen, "                self.walletState = nil\n", "                self.walletState = component.visualGram ? initialVisualGramWalletState(context: component.context, wallet: component.walletContext) : nil\n")
    replace(screen, "                self.walletStateDisposable = (subscribedContext.state", """                let walletState = component.visualGram ? visualGramWalletState(context: component.context, wallet: subscribedContext) : subscribedContext.state
                self.walletStateDisposable = (walletState""")
    replace(screen, "                    if previousPhase != walletState.phase || previousWalletAddress != walletState.walletAddress {", "                    if !component.visualGram && (previousPhase != walletState.phase || previousWalletAddress != walletState.walletAddress) {")
    replace(screen, "            if self.twoStepAuthData !== component.context.twoStepAuthData {", "            if !component.visualGram && self.twoStepAuthData !== component.context.twoStepAuthData {")
    replace(screen, "            guard let walletAddress = self.walletAddress else {\n                return\n            }\n            let walletContext = component.walletContext\n            controller.push", """            if component.visualGram {
                controller.push(component.context.sharedContext.makeWalletReceiveScreen(context: component.context, address: VisualGramLocalAppearance.visualWalletAddress(peerId: component.context.account.peerId)))
                return
            }
            guard let walletAddress = self.walletAddress else {
                return
            }
            let walletContext = component.walletContext
            controller.push""")
    replace(screen, "                  self.walletAddress != nil,\n                  !self.isResolvingSigningAccess", "                  (component.visualGram || self.walletAddress != nil),\n                  !self.isResolvingSigningAccess")
    replace(screen, "            guard let walletInfo = self.walletInfo else {\n                self.routeToSend", """            if component.visualGram {
                self.routeToSend(address: address)
                return
            }
            guard let walletInfo = self.walletInfo else {
                self.routeToSend""")
    replace(screen, "                    walletContext: component.walletContext,\n                    transferAnimation:", "                    walletContext: component.walletContext,\n                    visualGram: component.visualGram,\n                    transferAnimation:")
    replace(screen, "                    isEnabled: walletAddress != nil,", "                    isEnabled: component.visualGram || walletAddress != nil,")
    replace(screen, "                    isEnabled: walletAddress != nil &&", "                    isEnabled: (component.visualGram || walletAddress != nil) &&")
    replace(screen, "            let menuItems = component.walletContext.tonConnectState", """            let menuItems: Signal<ContextController.Items, NoError>
            if component.visualGram {
                menuItems = .single(ContextController.Items(content: .list(Array(items.prefix(1) + items.suffix(1)))))
            } else {
            menuItems = component.walletContext.tonConnectState""")
    replace(screen, "            let contextController = makeContextController(\n                presentationData: presentationData,\n                source: .reference(WalletContextReferenceContentSource", "            }\n            let contextController = makeContextController(\n                presentationData: presentationData,\n                source: .reference(WalletContextReferenceContentSource")
    replace(screen, "                walletContext: component.walletContext,\n                transaction: transaction,\n                fromChat: false,", "                walletContext: component.visualGram ? nil : component.walletContext,\n                transaction: transaction,\n                fromChat: false,\n                visualGram: component.visualGram,\n                visualTransactions: component.visualGram ? (self.walletState?.transactions.items.filter(\\.isVisibleInWalletHistory) ?? []) : nil,")
    replace(screen, """            self.giftStickers.update(context: component.context, wallet: component.walletContext,
                state: self.walletState, card: self.card.view as? WalletCardComponent.View, visible: environment.isVisible)""", """            self.giftStickers.update(context: component.context, wallet: component.walletContext,
                state: self.walletState, card: self.card.view as? WalletCardComponent.View, visible: environment.isVisible,
                visualGram: component.visualGram, localSaveFailed: { [weak self] in
                    self?.presentCardSaveError(.unavailable)
                })""")
    picker = wallet / "WalletPeerSelectionScreen/Sources/WalletPeerSelectionScreen.swift"
    replace(picker, "    let mode: WalletPeerSelectionScreenMode\n", "    let mode: WalletPeerSelectionScreenMode\n    let visualGram: Bool\n")
    replace(picker, "        mode: WalletPeerSelectionScreenMode,\n        dismissSourceScreen:", "        mode: WalletPeerSelectionScreenMode,\n        visualGram: Bool,\n        dismissSourceScreen:")
    replace(picker, "        self.mode = mode\n        self.dismissSourceScreen", "        self.mode = mode\n        self.visualGram = visualGram\n        self.dismissSourceScreen")
    replace(picker, "            && lhs.mode == rhs.mode\n", "            && lhs.mode == rhs.mode\n            && lhs.visualGram == rhs.visualGram\n")
    replace(picker, "        mode: WalletPeerSelectionScreenMode = .transfer,\n", "        mode: WalletPeerSelectionScreenMode = .transfer,\n        visualGram: Bool = false,\n")
    replace(picker, "                mode: mode,\n                dismissSourceScreen:", "                mode: mode,\n                visualGram: visualGram,\n                dismissSourceScreen:")
    replace(picker, "            self.isResolvingRecipient = !query.isEmpty", "            self.isResolvingRecipient = !query.isEmpty && self.component?.visualGram != true")
    replace(picker, "            self.resolveDisposable.set((component.walletContext.resolveTransferRecipient(query)", "            guard !component.visualGram else { return }\n            self.resolveDisposable.set((component.walletContext.resolveTransferRecipient(query)")
    replace(picker, "                    walletContext: component.walletContext,\n                    resolvedAddress:", "                    walletContext: component.walletContext,\n                    visualGram: component.visualGram,\n                    resolvedAddress:")


    apply_wallet_collectibles(ui)

    transaction = wallet / "WalletTransactionScreen/Sources/WalletTransactionScreen.swift"
    replace(transaction, "        fromChat: Bool,\n        decryptCommentOnOpen: Bool = false,", "        fromChat: Bool,\n        visualGram: Bool = false,\n        visualTransactions: [WalletContext.Transaction]? = nil,\n        decryptCommentOnOpen: Bool = false,")
    replace(transaction, "        self.checkFirstGramsOnAppear = !decryptCommentOnOpen", "        self.checkFirstGramsOnAppear = !visualGram && !decryptCommentOnOpen")
    replace(transaction, "                walletContext: context.walletContext,\n                fromChat: fromChat,", "                walletContext: visualGram ? nil : context.walletContext,\n                fromChat: fromChat,")
    replace(transaction, "            let showsMore = !self.isPreview || (self.isFinishedPreview && self.transaction != nil)", '            let showsMore = self.transaction?.id.hasPrefix("duckgram:") != true && (!self.isPreview || (self.isFinishedPreview && self.transaction != nil))')

    replace(screen, "                    return WalletContext.isTonConnectUrl(value)", """                    if component.visualGram { return visualGramTransferAddress(value) != nil }
                    return WalletContext.isTonConnectUrl(value)""")
    replace(screen, "                if WalletContext.isTonConnectUrl(value) {", """                if component.visualGram {
                    guard let address = visualGramTransferAddress(value) else { return }
                    Queue.mainQueue().after(0.15) {
                        scanner?.dismiss()
                        self.openSend(address: address)
                    }
                } else if WalletContext.isTonConnectUrl(value) {""")
    replace(screen, "            guard let walletAddress,\n", "            guard self.component?.visualGram != true, let walletAddress,\n")
    replace(screen, "            if let address {\n                self.peerAddressDisposable.set", """            if component.visualGram, let address {
                let screen = WalletSendScreen(context: component.context, walletContext: component.walletContext, address: address, visualGram: true, transferAnimation: { [weak self] id, source in
                    return self?.receiveTransferAnimation(id: id, source: source) ?? false
                }, completed: { [weak self] in
                    self?.revealNewTransfer()
                })
                screen.navigationPresentation = .modal
                controller.push(screen)
            } else if let address {
                self.peerAddressDisposable.set""")

    replace(picker, "            guard !component.visualGram else { return }\n            self.resolveDisposable.set", """            if component.visualGram {
                self.recipient = visualGramTransferAddress(query).map { WalletContext.ResolvedTransferRecipient(address: $0, displayName: nil) }
                self.recipientPeer = nil
                self.searchResultsUpdated()
                return
            }
            self.resolveDisposable.set""")
    replace(picker, "            if let recipient = WalletContext.transferRecipient(from: value) {", """            if self.component?.visualGram == true {
                guard let address = visualGramTransferAddress(value) else {
                    self.presentInvalidPasteToast()
                    return
                }
                query = address
            } else if let recipient = WalletContext.transferRecipient(from: value) {""")
    replace(picker, "                    return WalletContext.transferAddress(from: value) != nil\n", "                    return component.visualGram ? visualGramTransferAddress(value) != nil : WalletContext.transferAddress(from: value) != nil\n")
    replace(picker, "                guard let self,\n                      let value,\n                      let recipient = WalletContext.transferRecipient(from: value) else {", """                guard let self, let value else { return }
                if component.visualGram {
                    guard let address = visualGramTransferAddress(value) else { return }
                    let generation = self.actionGeneration
                    Queue.mainQueue().after(0.15) {
                        guard self.actionGeneration == generation else { return }
                        scanner?.dismiss()
                        self.openSendScreen(address: address)
                    }
                    return
                }
                guard let recipient = WalletContext.transferRecipient(from: value) else {""")
    replace(picker, "            self.hasSpaceForPasteButton = availableSize.width - environment.safeInsets.left - environment.safeInsets.right >= 390.0", "            self.hasSpaceForPasteButton = availableSize.width - environment.safeInsets.left - environment.safeInsets.right >= (component.visualGram ? 320.0 : 390.0)")
    replace(picker, "            self.openRecipient(recipient, peer: self.recipientPeer)\n", """            if self.component?.visualGram == true {
                self.openSendScreen(address: recipient.address)
            } else {
                self.openRecipient(recipient, peer: self.recipientPeer)
            }
""")
    replace(picker, "                    address: address,\n                    refreshBalanceOnOpen: false,", "                    address: address,\n                    visualGram: component.visualGram,\n                    refreshBalanceOnOpen: false,")

    pager_start = "private final class WalletTransactionPagerComponent: Component {"
    source_text = transaction.read_text(encoding="utf-8")
    start = source_text.index(pager_start)
    end = source_text.index("private final class WalletTransactionSheetComponent", start)
    pager = source_text[start:end]
    revised_pager = pager.replace("let walletContext: WalletContext\n", "let walletContext: WalletContext?\n").replace("        walletContext: WalletContext,\n", "        walletContext: WalletContext?,\n")
    replace(transaction, pager, revised_pager)
    replace(transaction, "        var initialTransactions = initialState?.items.filter(\\.isVisibleInWalletHistory) ?? []", "        var initialTransactions = visualTransactions ?? initialState?.items.filter(\\.isVisibleInWalletHistory) ?? []")
    replace(transaction, "        if let walletContext {\n            initialComponent = AnyComponent(WalletTransactionPagerComponent(", "        if walletContext != nil || visualTransactions != nil {\n            initialComponent = AnyComponent(WalletTransactionPagerComponent(")
    replace(transaction, "                if displayedFee > 0 {", '                if displayedFee > 0 || transaction.id.hasPrefix("duckgram:") {')
    replace(transaction, "            } else if isSelfTransfer || (transaction.direction == .outgoing && !transaction.gasless), let feeComponent {", '            } else if transaction.id.hasPrefix("duckgram:") || isSelfTransfer || (transaction.direction == .outgoing && !transaction.gasless), let feeComponent {')
    replace(transaction, "                    willDismiss: {\n                        (controller() as? ViewControllerComponentContainer)?.requestLayout(", """                    willDismiss: {
                        guard !context.component.transaction.id.hasPrefix("duckgram:") else { return }
                        (controller() as? ViewControllerComponentContainer)?.requestLayout(""")
    replace(transaction, """                    hasDimView: context.component.hasDimView,
                    autoAnimateOut: false,
                    externalState: sheetExternalState,
                    animateOut: animateOut,
                    onPan: {""", """                    hasDimView: context.component.hasDimView,
                    autoAnimateOut: false,
                    locksScrollOffsetOnDismiss: context.component.transaction.id.hasPrefix("duckgram:"),
                    externalState: sheetExternalState,
                    animateOut: animateOut,
                    onPan: {""")

    sheet = ui.parent / "Components/SheetComponent/Sources/SheetComponent.swift"
    replace(sheet, "    public let autoAnimateOut: Bool\n", "    public let autoAnimateOut: Bool\n    public let locksScrollOffsetOnDismiss: Bool\n")
    replace(sheet, "        autoAnimateOut: Bool = true,\n", "        autoAnimateOut: Bool = true,\n        locksScrollOffsetOnDismiss: Bool = false,\n")
    replace(sheet, "        self.autoAnimateOut = autoAnimateOut\n", "        self.autoAnimateOut = autoAnimateOut\n        self.locksScrollOffsetOnDismiss = locksScrollOffsetOnDismiss\n")
    replace(sheet, "        if lhs.autoAnimateOut != rhs.autoAnimateOut {", "        if lhs.autoAnimateOut != rhs.autoAnimateOut || lhs.locksScrollOffsetOnDismiss != rhs.locksScrollOffsetOnDismiss {")
    replace(sheet, "            let currentContentOffset = scrollView.contentOffset\n", """            let currentContentOffset = scrollView.contentOffset
            if self.lockedDismissalBounds != nil {
                targetContentOffset.pointee = currentContentOffset
                return
            }
""")
    replace(sheet, "        private var ignoreScrolling: Bool = false\n", "        private var ignoreScrolling: Bool = false\n        private var lockedDismissalBounds: CGRect?\n")
    replace(sheet, """            guard !self.ignoreScrolling else {
                return
            }
            let contentOffset""", """            guard !self.ignoreScrolling else {
                return
            }
            if let bounds = self.lockedDismissalBounds {
                if scrollView.bounds != bounds {
                    self.ignoreScrolling = true
                    scrollView.bounds = bounds
                    self.ignoreScrolling = false
                }
                return
            }
            let contentOffset""")
    replace(sheet, "            if contentOffset >= scrollView.contentSize.height {\n", "            if self.component?.locksScrollOffsetOnDismiss != true && contentOffset >= scrollView.contentSize.height {\n")
    replace(sheet, "            self.isAnimatingOut = true\n", """            self.isAnimatingOut = true
            if self.component?.locksScrollOffsetOnDismiss == true {
                // Freeze the drag position before UIKit can rebound to its resting offset.
                let bounds = self.scrollView.bounds
                self.lockedDismissalBounds = bounds
                self.scrollView.isScrollEnabled = false
                self.scrollView.layer.removeAnimation(forKey: "bounds")
                self.scrollView.bounds = bounds
            }
""")
    replace(sheet, "                var targetPosition = self.scrollView.center.y + delta + 6.0", """                let dismissalDistance = self.lockedDismissalBounds == nil ? delta : max(0.0, delta)
                var targetPosition = self.scrollView.center.y + dismissalDistance + 6.0""")
    replace(sheet, "y: targetPosition), completion: { _ in", "y: targetPosition), beginFromCurrentState: self.lockedDismissalBounds != nil, completion: { _ in")

    history_item = wallet / "WalletTransactionItemComponent/Sources/WalletTransactionItemComponent.swift"
    replace(history_item, "            if !isServiceTransaction, let peer = transaction.peer.peer {", """            if transaction.id.hasPrefix("duckgram:purchase:") {
                subtitleText = "Покупка подарка"
            } else if transaction.id.hasPrefix("duckgram:sale:") {
                subtitleText = "Продажа подарка"
            } else if transaction.id.hasPrefix("duckgram:transfer:") {
                subtitleText = displayedDirection == .incoming ? component.strings.Wallet_Transaction_IncomingTransfer : component.strings.Wallet_Transaction_OutgoingTransfer
            }
            if !isServiceTransaction, let peer = transaction.peer.peer {""")
    replace(history_item, "            case .unsupported:\n                if transaction.stakingAction != nil, let walletAddress = component.walletAddress {", """            case .unsupported:
                if transaction.id.hasPrefix("duckgram:topUp:") {
                    peerTitle = component.strings.Wallet_Transaction_Deposit
                } else if transaction.id.hasPrefix("duckgram:purchase:") || transaction.id.hasPrefix("duckgram:sale:") {
                    peerTitle = "Подарок"
                } else if transaction.stakingAction != nil, let walletAddress = component.walletAddress {""")


def apply_wallet_collectibles(ui):
    wallet = ui / "Components/Wallet"
    stickers = wallet / "WalletScreen/Sources/WalletGiftStickerCoordinator.swift"
    sheet = wallet / "WalletCollectibleScreen/Sources/WalletCollectibleScreen.swift"
    account = ui.parent / "AccountContext/Sources/AccountContext.swift"

    # Give the stock NFT pager the same snapshot as the grid, never live wallet assets.
    replace(account, "public protocol WalletCollectibleStickerHost: AnyObject {", """public protocol VisualGramCollectibleSource: AnyObject {
    var visualGramCollectibles: WalletContext.CollectiblesState? { get }
}

public protocol WalletCollectibleStickerHost: AnyObject {""")
    replace(stickers, "import WalletContext\n", "import WalletContext\nimport TelegramCore\n")
    replace(stickers, "extension WalletGiftStickerCoordinator: WalletCollectibleStickerHost {",
            "extension WalletGiftStickerCoordinator: WalletCollectibleStickerHost, VisualGramCollectibleSource {")
    replace(stickers, "    private weak var wallet: WalletContext?\n", """    private weak var wallet: WalletContext?
    private(set) var visualGramCollectibles: WalletContext.CollectiblesState?
    private var localSaveFailed: (() -> Void)?
    private var localSavedStickers: [WalletContext.CardSticker] = []
""")
    replace(stickers, "card: WalletCardComponent.View?, visible: Bool) {", """card: WalletCardComponent.View?, visible: Bool, visualGram: Bool, localSaveFailed: @escaping () -> Void) {
        self.visualGramCollectibles = visualGram ? (state?.collectibles ?? .empty) : nil
        self.localSaveFailed = visualGram ? localSaveFailed : nil
        self.localSavedStickers = visualGram ? (state?.cardStickers ?? []) : []""")
    replace(stickers, "        self.pendingCommit = self.placements\n        self.wallet?.updateCardStickers(self.placements, walletAddress: address)", """        if self.visualGramCollectibles != nil {
            // Native editing uses fractional positions and radians. The profile
            // already stores percentages and degrees, including on older builds.
            guard let context = self.context,
                  address == VisualGramLocalAppearance.displayedGramAddress(peerId: context.account.peerId, appearance: VisualGramLocalAppearance.shared.appearance(accountId: context.account.peerId)) else { return }
            let layout = self.placements.map { sticker in
                (address: sticker.gift.address, placement: VisualGramGift.CardPlacement(
                    x: sticker.x * 100, y: sticker.y * 100, scale: sticker.scale, angle: sticker.angle * 180 / .pi
                ), background: sticker.style != nil)
            }
            self.pendingCommit = nil
            if VisualGramLocalAppearance.shared.saveGramCard(accountId: context.account.peerId, stickers: layout) {
                self.localSavedStickers = self.placements
            } else {
                self.placements = self.localSavedStickers
                self.sync()
                self.localSaveFailed?()
            }
            return
        }
        guard !self.placements.contains(where: { $0.gift.address.hasPrefix("visualgram:") }),
              VisualGramLocalAppearance.visualWalletPeer(address: address) == nil else { return }
        self.pendingCommit = self.placements
        self.wallet?.updateCardStickers(self.placements, walletAddress: address)""")
    replace(stickers, "    fileprivate func styleAvailability(_ gift: WalletContext.Collectible) -> StyleAvailability {", """    fileprivate func styleAvailability(_ gift: WalletContext.Collectible) -> StyleAvailability {
        if self.visualGramCollectibles != nil {
            guard gift.address.hasPrefix("visualgram:"), let unique = gift.nft?.gift else { return .unavailable }
            for case .backdrop in unique.attributes { return .allowed }
            return .unavailable
        }""")
    # The native pattern is rendered asynchronously. Do not hide the color action
    # while the image for a local gift is still decoding.
    replace(stickers, "&& self.media[pending.gift.address]?.patternImage != nil,",
            "&& (self.visualGramCollectibles != nil || self.media[pending.gift.address]?.patternImage != nil),")
    replace(stickers, "&& media?.patternImage != nil,",
            "&& (self.visualGramCollectibles != nil || media?.patternImage != nil),")

    replace(sheet, '            let ownerAddress = component.context.walletContext?.stateValue.walletAddress ?? ""', """            let ownerAddress: String
            if component.collectible.address.hasPrefix("visualgram:") {
                let owner = component.collectible.nft?.ownerAddress ?? ""
                ownerAddress = owner.isEmpty ? VisualGramLocalAppearance.displayedGramAddress(peerId: component.context.account.peerId, appearance: VisualGramLocalAppearance.shared.appearance(accountId: component.context.account.peerId)) : owner
            } else {
                ownerAddress = component.context.walletContext?.stateValue.walletAddress ?? ""
            }""")
    replace(sheet, '                let endIndex = ownerAddress.index(ownerIndex, offsetBy: 4, limitedBy: ownerAddress.endIndex) ?? ownerAddress.endIndex',
            '                let endIndex = ownerAddress.hasSuffix(".ton") ? ownerAddress.endIndex : (ownerAddress.index(ownerIndex, offsetBy: 4, limitedBy: ownerAddress.endIndex) ?? ownerAddress.endIndex)')
    replace(sheet, "        let initialState = walletContext.stateValue.collectibles", """        let initialState: WalletContext.CollectiblesState
        if collectible.address.hasPrefix("visualgram:") {
            initialState = (stickerHost as? VisualGramCollectibleSource)?.visualGramCollectibles ?? .empty
        } else {
            initialState = walletContext.stateValue.collectibles
        }""")
    replace(sheet, "        self.stateDisposable.set((walletContext.state\n", """        guard !collectible.address.hasPrefix("visualgram:") else { return }
        self.stateDisposable.set((walletContext.state
""")
    replace(sheet, "        if self.screenUpdatesDisposable == nil {",
            '        if !self.currentAddress.hasPrefix("visualgram:"), self.screenUpdatesDisposable == nil {')
    replace(sheet, "            self.uniqueGift = nil\n", """            let localGift = component.collectible.address.hasPrefix("visualgram:")
            self.uniqueGift = localGift ? component.collectible.nft?.gift : nil
""")
    replace(sheet, "                let remoteGift = component.context.engine.payments.getUniqueStarGift(slug: slug)",
            "                guard !localGift else { return }\n                let remoteGift = component.context.engine.payments.getUniqueStarGift(slug: slug)")
    replace(sheet, "        private func openMenu(sourceView: UIView) {", """        private func openMenu(sourceView: UIView) {
            if self.component?.collectible.address.hasPrefix("visualgram:") == true {
                self.openCardMenu(sourceView: sourceView)
                return
            }""")
    replace(sheet, "                for view in [self.giftSellButton, self.giftAddToCardButton] where", """                if component.collectible.address.hasPrefix("visualgram:") {
                    headerButtons.removeAll { $0.0 !== self.giftAddToCardButton }
                }
                for view in [self.giftTransferButton, self.giftSellButton, self.giftAddToCardButton] where""")
    replace(sheet, "                let headerButtonCount = CGFloat(headerButtons.count)",
            "                let headerButtonCount = CGFloat(max(1, headerButtons.count))")
    replace(sheet, "            if component.collectible.kind == .gift {\n                let uniqueGift = self.uniqueGift\n                let displayed =",
            '            if component.collectible.kind == .gift && !component.collectible.address.hasPrefix("visualgram:") {\n                let uniqueGift = self.uniqueGift\n                let displayed =')
    replace(sheet, "                if let valueAmount = uniqueGift.valueAmount, let valueCurrency = uniqueGift.valueCurrency {",
            '                if !component.collectible.address.hasPrefix("visualgram:"), let valueAmount = uniqueGift.valueAmount, let valueCurrency = uniqueGift.valueCurrency {')
    for method in ["sellGift()", "openTransfer()", "unlistGift()", "updateDisplayedOnProfile(gift: StarGift.UniqueGift, displayed: Bool)"]:
        marker = "        private func " + method + " {\n"
        replace(sheet, marker, marker + '            guard self.component?.collectible.address.hasPrefix("visualgram:") == false else { return }\n')
    replace(sheet, "    private func openTransfer(_ collectible: WalletContext.Collectible) {\n",
            '    private func openTransfer(_ collectible: WalletContext.Collectible) {\n        guard !collectible.address.hasPrefix("visualgram:") else { return }\n')
