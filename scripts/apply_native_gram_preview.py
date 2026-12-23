"""Use Telegram's wallet preview for demo GRAM with a separate local submit path."""
from prepare_native import replace


def apply_gram_preview(root):
    modules = root / "submodules"
    protocol = modules / "AccountContext/Sources/AccountContext.swift"
    shared = modules / "TelegramUI/Sources/SharedAccountContext.swift"
    screen = modules / "TelegramUI/Components/Wallet/WalletTransactionScreen/Sources/WalletTransactionScreen.swift"

    # WalletTransactionScreen depends on WalletSendScreen. Use the native factory boundary.
    original = "func makeWalletTransactionPreviewScreen(context: AccountContext, updatedPresentationData: (initial: PresentationData, signal: Signal<PresentationData, NoError>), walletContext: WalletContext, address: String, amount: Int64, sendAll: Bool, comment: String?, initialFee: Int64?, dismissSendScreen: @escaping () -> Void) -> ViewController"
    demo = "func makeVisualGramTransactionPreviewScreen(context: AccountContext, updatedPresentationData: (initial: PresentationData, signal: Signal<PresentationData, NoError>), walletContext: WalletContext, address: String, recipientPeer: EnginePeer?, amount: Int64, comment: String?, dismissSendScreen: @escaping () -> Void) -> ViewController"
    replace(protocol, "    " + original, "    " + demo + "\n    " + original)
    replace(shared, "    public " + original, "    public " + demo + """ {
        return WalletTransactionPreviewScreen(
            context: context, updatedPresentationData: updatedPresentationData,
            walletContext: walletContext, address: address, recipientPeer: recipientPeer,
            amount: amount, sendAll: false, comment: comment, initialFee: 0,
            visualGram: true, dismissSendScreen: dismissSendScreen
        )
    }

    public """ + original)
    replace(screen, "private struct WalletTransactionPreviewSource: Equatable {", """private struct WalletTransactionPreviewSource: Equatable {
    var visualGram = false""")
    replace(screen, """        initialFee: Int64? = nil,
        dismissSendScreen: @escaping () -> Void
    ) {
        let source = WalletTransactionPreviewSource(address: address, recipientPeer: recipientPeer, amount: amount, sendAll: sendAll, comment: comment, collectible: collectible, initialFee: initialFee)""", """        initialFee: Int64? = nil,
        visualGram: Bool = false,
        dismissSendScreen: @escaping () -> Void
    ) {
        var source = WalletTransactionPreviewSource(address: address, recipientPeer: recipientPeer, amount: amount, sendAll: sendAll, comment: comment, collectible: collectible, initialFee: initialFee)
        source.visualGram = visualGram""")

    # The shared sheet accepts a WalletContext, but local content must never receive a signing context.
    replace(screen, """                            dismissSendScreen: context.component.dismissSendScreen
                        ),
                        walletContext: context.component.walletContext,""", """                            dismissSendScreen: context.component.dismissSendScreen
                        ),
                        walletContext: context.component.source.visualGram ? nil : context.component.walletContext,""")
    replace(screen, """        private var isPreview: Bool {
            return self.walletContext != nil""", """        private var isPreview: Bool {
            return self.previewSource != nil""")
    replace(screen, """                self.walletContext = walletContext
                self.previewSource = source""", """                self.walletContext = source.visualGram ? nil : walletContext
                self.previewSource = source""")
    replace(screen, "                if source.collectible == nil {\n                    self.gaslessInfoDisposable", "                if !source.visualGram, source.collectible == nil {\n                    self.gaslessInfoDisposable")
    replace(screen, "                        self.commentSessionAvailable = foreground && !locked && current", """                        let wasAvailable = self.commentSessionAvailable
                        self.commentSessionAvailable = foreground && !locked && current
                        if self.previewSource?.visualGram == true, !wasAvailable, self.commentSessionAvailable, !self.isUpdating {
                            self.componentState?.updated(transition: .immediate)
                        }""")
    replace(screen, "                if source.commentEncrypted, let prepared", "                if !source.visualGram, source.commentEncrypted, let prepared")
    replace(screen, "                if source.preparedTransfer == nil {", "                if !source.visualGram, source.preparedTransfer == nil {")
    replace(screen, "            let displaysCommentEncryption = displaysInput && transaction.collectible == nil", "            let displaysCommentEncryption = displaysInput && transaction.collectible == nil && self.previewSource?.visualGram != true")
    replace(screen, """            let canSign: Bool
            if let latestWalletState""", """            let canSign: Bool
            if self.previewSource?.visualGram == true {
                canSign = self.commentSessionAvailable
            } else if let latestWalletState""")
    replace(screen, """        private func previewCommentUpdated() {
            self.commentRevision""", """        private func previewCommentUpdated() {
            if self.previewSource?.visualGram == true {
                self.componentState?.updated(transition: .immediate)
                return
            }
            self.commentRevision""")
    replace(screen, """        private func prepareCurrentComment(revision: Int, authorizeAfterPreparation: Bool) {
            guard let walletContext""", """        private func prepareCurrentComment(revision: Int, authorizeAfterPreparation: Bool) {
            guard self.previewSource?.visualGram != true, let walletContext""")
    replace(screen, """        private func send() {
            guard self.isPreview, !self.preparingForSend,""", """        private func send() {
            if let source = self.previewSource, source.visualGram {
                self.submitVisualGram(source)
                return
            }
            guard self.isPreview, !self.preparingForSend,""")
    replace(screen, "        private func authorizeAndSubmit(_ preparedTransfer: WalletContext.PreparedTransfer) {", """        private func submitVisualGram(_ source: WalletTransactionPreviewSource) {
            guard source.visualGram, self.walletContext == nil, self.previewOperation == .ready,
                  self.commentSessionAvailable, !self.isClosing, !self.isReturningToWallet,
                  let component = self.component, source.amount > 0, !source.address.isEmpty else { return }
            self.endEditing(true)
            let comment = self.previewComment
            let accountId = component.context.account.peerId
            self.previewOperation = .submitting
            self.componentState?.updated(transition: .immediate)
            Queue.concurrentDefaultQueue().async { [weak self] in
                let result = VisualGramLocalAppearance.shared.transferLocalGrams(
                    accountId: accountId, toAddress: source.address, amount: source.amount,
                    comment: comment, now: Int32(clamping: Int64(Date().timeIntervalSince1970)),
                    transferId: source.id
                )
                Queue.mainQueue().async { [weak self] in
                    guard let self, self.previewSource?.id == source.id else { return }
                    if result == .sent {
                        self.previewOperation = .confirmed
                        self.returnToWalletWithPendingTransfer(id: source.id)
                        if !self.isReturningToWallet {
                            self.dismissSendScreenIfNeeded()
                            self.close()
                        }
                    } else {
                        self.previewOperation = .ready
                        self.componentState?.updated(transition: .easeInOut(duration: 0.2))
                        self.presentTransferError(result == .insufficientBalance ? .insufficientBalance(required: source.amount) : .unavailable)
                    }
                }
            }
        }

        private func authorizeAndSubmit(_ preparedTransfer: WalletContext.PreparedTransfer) {""")
    replace(screen, """            case .insufficientBalance where self.previewSource?.collectible != nil:""", """            case .insufficientBalance where self.previewSource?.visualGram == true:
                title = strings.Wallet_Transfer_ErrorTitle
                text = strings.Wallet_Send_InsufficientFunds
            case .insufficientBalance where self.previewSource?.collectible != nil:""")
    replace(screen, """            guard !self.isClosing, !self.isReturningToWallet, self.previewSource?.collectible == nil,
                  let walletContext = self.walletContext,
                  let controller""", """            guard !self.isClosing, !self.isReturningToWallet, self.previewSource?.collectible == nil,
                  let controller""")
    replace(screen, """            guard walletContext.stateValue.transactions.items.contains(where: {
                $0.presentationId == presentationId && $0.status != .failed
            }) else { return }""", """            if self.previewSource?.visualGram != true {
                guard let walletContext = self.walletContext, walletContext.stateValue.transactions.items.contains(where: {
                    $0.presentationId == presentationId && $0.status != .failed
                }) else { return }
            }""")
    replace(screen, """        private func close(animated: Bool = true, completion: (() -> Void)? = nil) {
            guard !self.isClosing""", """        private func close(animated: Bool = true, completion: (() -> Void)? = nil) {
            if self.previewSource?.visualGram == true, self.previewOperation == .submitting { return }
            guard !self.isClosing""")
