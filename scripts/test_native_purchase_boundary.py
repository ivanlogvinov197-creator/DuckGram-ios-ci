"""Static integration guard for patched 13.5 purchase routing (no Swift compiler)."""
import argparse
from pathlib import Path
import re


def assert_purchase_boundary(source):
    implementation = source[:source.index('// Native message/privacy and currency-confirmation screens; local payment boundary.')]
    assert 'if visualGramLocal && buyGift == nil { return }' in implementation
    assert 'if !visualGramLocal && visualGramBuyLocalGift(' in implementation
    assert 'if !visualGramLocal && uniqueGift.flags.contains(.isOnchainSale)' in implementation
    assert 'if !visualGramLocal, finalPrice.currency == .stars' in implementation
    assert 'else if !visualGramLocal, finalPrice.currency == .ton' in implementation
    assert 'let paysGramsFromWallet = !visualGramLocal && canPayStarsResaleWithWalletGrams(' in implementation
    assert 'tonBalance: visualGramLocal ? (VisualGramLocalAppearance.shared.changes' in implementation
    assert 'VisualGramLocalAppearance.shared.localGramBalance(accountId: context.account.peerId) ?? 0' in implementation
    assert ': (paysGramsFromWallet ? giftGramsBalance(context: context) : nil)' in implementation
    # Both recursive retries retain the local payment boundary. The on-chain
    # helper accepts no such argument, so it must remain outside this rewrite.
    retries = re.findall(r'^\s+buyStarGiftImpl\(\s*context:.*?\n\s*\)', implementation, re.S | re.M)
    assert len(retries) == 2, 'Native recursive retry paths changed'
    assert all('visualGramLocal: visualGramLocal' in retry for retry in retries)
    onchain = implementation[implementation.index('buyStarGiftOnchainImpl('):implementation.index('    let presentationData =')]
    assert 'visualGramLocal:' not in onchain
    quote = implementation[implementation.index('                if paysGramsFromWallet {'):implementation.index('                let commitAction:')]
    assert 'starsResaleWalletGramsQuote(' in quote
    commit = implementation[implementation.index('                let commitAction:'):implementation.index('                let alertController = giftPurchaseAlertController(')]
    assert 'if currency == .ton && paysGramsFromWallet {' in commit
    assert '} else {\n                        action(currency, message, {})' in commit


def assert_transfer_boundary(screen):
    assert 'walletContext: context.component.source.visualGram ? nil : context.component.walletContext' in screen
    assert 'self.walletContext = source.visualGram ? nil : walletContext' in screen
    assert 'if !source.visualGram, source.preparedTransfer == nil' in screen
    assert 'guard self.previewSource?.visualGram != true, let walletContext' in screen
    send = screen[screen.index('private func send() {'):screen.index('private func submitVisualGram(')]
    assert re.search(r'if let source = self.previewSource, source.visualGram \{\s+self.submitVisualGram\(source\)\s+return', send)
    local = screen[screen.index('private func submitVisualGram('):screen.index('private func authorizeAndSubmit(')]
    assert 'self.walletContext == nil, self.previewOperation == .ready' in local
    assert local.index('self.previewOperation = .submitting') < local.index('.transferLocalGrams(')
    assert local.count('.transferLocalGrams(') == 1
    assert 'toAddress: source.address, amount: source.amount' in local
    assert 'let comment = self.previewComment' in local and 'comment: comment' in local
    assert 'transferId: source.id' in local
    assert 'self.returnToWalletWithPendingTransfer(id: source.id)' in local
    assert all(call not in local for call in ('submitTransfer(', 'prepareTransfer(', 'authorizeAndSubmit('))
    assert 'walletContext.submitTransfer(preparedTransfer' in screen


def check_native_transfers(root):
    ui = root / 'submodules/TelegramUI'
    wallet = ui / 'Components/Wallet'
    def read(name):
        return (wallet / name / 'Sources' / (name + '.swift')).read_text(encoding='utf-8')
    assert 'visualGram: hasLocalMoney' in (ui / 'Sources/ChatControllerOpenAttachmentMenu.swift').read_text(encoding='utf-8')
    assert 'visualGram: component.visualGram' in read('WalletPeerSelectionScreen')
    form = read('WalletSendScreen')
    local = form[form.index('private func sendVisualGram('):form.index('/// A send while transfers are faked')]
    assert 'textAlertController(' not in local and 'WalletPeerTransferSubmission(' not in local
    peer, address = local.split('let preview = component.context.sharedContext.makeVisualGramTransactionPreviewScreen(')
    assert 'if let peer = component.peer {' in peer and 'let recipient = peer.id' in peer
    assert peer.index('!self.isSubmittingTransfer') < peer.index('self.isSubmittingTransfer = true') < peer.index('.transferLocalGrams(')
    assert 'to: recipient, amount: amount, comment: comment' in peer
    assert 'self.closeAfterTransferRegistration(transferId,' in peer
    assert re.search(r'return\s*\}\s*$', peer)
    assert 'recipientPeer: nil' in address and 'address: self.recipientAddress' in address
    assert 'controller.parentController() ?? controller' in address and 'transferLocalGrams(' not in address
    assert '(component.visualGram || controller?.peerTransferSubmission != nil)' in form
    assert 'let stillExists = component.visualGram ||' in form
    shared = (ui / 'Sources/SharedAccountContext.swift').read_text(encoding='utf-8')
    factory = shared.split('func makeVisualGramTransactionPreviewScreen(', 1)[1].split('public func ', 1)[0]
    assert 'return WalletTransactionPreviewScreen(' in factory and 'visualGram: true' in factory
    screen = read('WalletTransactionScreen')
    assert_transfer_boundary(screen)
    for guard in ('source.visualGram ? nil : walletContext', 'self.submitVisualGram(source)', 'transferId: source.id'):
        try:
            assert_transfer_boundary(screen.replace(guard, '', 1))
        except AssertionError:
            continue
        raise AssertionError('Transfer routing guard failed to detect mutation: ' + guard)
    print('PASS one-tap GRAM peer transfers, address preview and local submission boundary')


def check_gift_actions(root):
    core = (root / 'submodules/TelegramCore/Sources/TelegramEngine/Payments/StarGifts.swift').read_text(encoding='utf-8')
    view = (root / 'submodules/TelegramUI/Components/Gifts/GiftViewScreen/Sources/GiftViewScreen.swift').read_text(encoding='utf-8')
    # Both the profile context and standalone payment API must intercept
    # synthetic references before touching counts, Telegram state or payment.
    for name, local_call in [('deleteStarGift', 'deleteLocalOrdinaryGift'), ('transferStarGift', 'transferLocalGift')]:
        endpoint = core.split('func _internal_' + name + '(', 1)[1].split('\n}', 1)[0]
        guard, remote = endpoint.split('\n    }', 1)
        assert 'if VisualGramLocalAppearance.isLocalReference(reference)' in guard
        assert local_call + '(' in guard and 'return ' in guard and '.request(' not in guard
        assert 'account.postbox.transaction' in remote
        context = core.split('public func ' + name + '(', 1)[1].split('self.impl.with', 1)[0]
        assert 'if VisualGramLocalAppearance.isLocalReference(reference)' in context
        assert 'return _internal_transferStarGift(' in context or ('deleteLocalOrdinaryGift(' in context and 'return\n' in context)
    assert 'guard !VisualGramLocalAppearance.isLocalReference(self) else { return nil }' in core
    removal = view.split('func deleteGift() {', 1)[1].split('private func resolveVisualGramReference()', 1)[0]
    for guard in ['!controller.visualGramPreview', 'self.subject == originalSubject', 'self.isVisualGramGift == isLocal',
                  'VisualGramLocalAppearance.isLocalReference(reference) == isLocal', 'self.visualGramReference == reference']:
        assert guard in removal, guard
    local, remote = removal.split('} else if let controller, let deleteGift = controller.deleteGift {')
    assert 'if isLocal {' in local and 'deleteLocalOrdinaryGift(' in local and 'expectedIdentifier: localIdentifier' in local
    assert 'deleteStarGift(' not in local and 'deleteGift(reference)' not in local
    assert 'deleteGift(reference)' in remote and 'engine.payments.deleteStarGift(' in remote
    resolution = view.split('private func resolveVisualGramReference()', 1)[1].split('fileprivate var visualGramCanTransfer', 1)[0]
    assert 'case let .profileGift(owner, item):' in resolution and 'id.peerId == owner' in resolution
    assert 'localReference(slug:' not in resolution.split('case let .uniqueGift(gift, _):', 1)[0]
    transfer = view.split('func transferGift() {', 1)[1].split('func resellGift(', 1)[0]
    picker = transfer.split('controller.push(picker)', 1)[0]
    assert 'self.visualGramReference == reference' in picker and 'transferLocalGift(' in picker
    assert '.transferStarGift(' not in picker and '.transferWalletGift(' not in picker
    print('PASS local card actions, real reference isolation and profile/engine guards')


def assert_telegram_copy_boundary(browser, management, loader):
    # This page must never acquire a live subject, an engine gift context or a
    # Telegram write capability. The only network operation here is fetching originals.
    action = management.split("    func applyTelegramGifts(", 1)[1].split("    static func readPublicGiftOrder(", 1)[0]
    read = loader.split("    public static func load(", 1)[1].split("public extension VisualGramLocalAppearance", 1)[0]
    assert "self.updateValues(" in action and "sent.displayGift(" in action
    assert "account.peerId == peerId, !parsed.isRefunded" in read
    assert re.findall(r"Api\.functions\.[\w.]+", read) == ["Api.functions.payments.getSavedStarGifts"]
    assert read.count(".network.request(") == 1
    assert "if self.telegram { self.confirmVisibility(); return }" in browser
    assert "if fromTelegram { self.confirmCopy(ids, peer: peer) }" in browser
    assert "self.telegram && !self.selecting" in browser
    assert "var canSwipe: Bool { !self.telegram" in browser and "var canReorder: Bool { !self.telegram" in browser
    assert "applyTelegramGifts(" in browser and "self.target == self.account" in browser
    for forbidden in (".engine.", ".payments.", "Api.", ".network.", ".postbox.", "GiftViewScreen(",
                      "StarGiftReference", "deleteStarGift(", "transferStarGift(", "transferWalletGift(",
                      "convertStarGift(", "updateStarGift", "saveStarGift(", "ProfileGiftsContext("):
        assert forbidden not in action and forbidden not in browser, forbidden


def check_telegram_copies(root):
    core = root / "submodules/TelegramCore/Sources"
    ui = root / "submodules/TelegramUI/Components/PeerInfo/PeerInfoScreen/Sources"
    browser = (ui / "VisualGramGiftBrowser.swift").read_text(encoding="utf-8")
    management = (core / "VisualGramGiftManagement.swift").read_text(encoding="utf-8")
    loader = (core / "VisualGramCollectionImport.swift").read_text(encoding="utf-8")
    assert_telegram_copy_boundary(browser, management, loader)
    for mutation in ["deleteStarGift(", "transferStarGift(", "updateStarGiftSavedToProfile("]:
        try:
            assert_telegram_copy_boundary(browser + mutation, management, loader)
        except AssertionError:
            continue
        raise AssertionError("Unsafe gift call passed the check: " + mutation)
    print("PASS Telegram originals: read-only API, local-only controls and blocked write mutations")


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('source', type=Path)
    args = parser.parse_args()
    check_gift_actions(args.source)
    check_telegram_copies(args.source)
    check_native_transfers(args.source)
    path = args.source / 'submodules/TelegramUI/Components/Gifts/GiftViewScreen/Sources/GiftViewBuyGift.swift'
    source = path.read_text(encoding='utf-8')
    assert_purchase_boundary(source)
    # Prove this guard detects each server-routing regression independently.
    for guard in ['!visualGramLocal && uniqueGift.flags', '!visualGramLocal && canPayStarsResaleWithWalletGrams',
                  'visualGramLocal: visualGramLocal', 'tonBalance: visualGramLocal ?']:
        mutated = source.replace(guard, guard.replace('!visualGramLocal && ', '').replace('visualGramLocal: visualGramLocal', '').replace('tonBalance: visualGramLocal ?', 'tonBalance: true ?'), 1)
        try:
            assert_purchase_boundary(mutated)
        except AssertionError:
            continue
        raise AssertionError('Purchase routing guard failed to detect mutation: ' + guard)
    print('PASS local purchase/server wallet boundary on patched Telegram 13.5')


if __name__ == '__main__':
    main()
