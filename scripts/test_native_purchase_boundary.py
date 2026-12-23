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


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('source', type=Path)
    args = parser.parse_args()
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
