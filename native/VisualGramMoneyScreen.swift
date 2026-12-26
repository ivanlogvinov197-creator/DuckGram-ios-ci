import Foundation
import AccountContext
import SwiftSignalKit
import TelegramCore
import WalletContext

public func visualGramTransferAddress(_ input: String) -> String? {
    let input = input.trimmingCharacters(in: .whitespacesAndNewlines)
    if let peerId = VisualGramLocalAppearance.visualWalletPeer(address: input) {
        return VisualGramLocalAppearance.visualWalletAddress(peerId: peerId)
    }
    return WalletContext.transferRecipient(from: input)?.address
}

public func initialVisualGramWalletState(context: AccountContext, wallet: WalletContext) -> WalletContext.State {
    let accountId = context.account.peerId
    let appearance = VisualGramLocalAppearance.shared.appearance(accountId: accountId)
    return makeVisualGramWalletState(accountId: accountId, card: VisualGramCardSnapshot(accountId: accountId, appearance: appearance), transactions: [], collectibles: .empty, fiat: wallet.stateValue.fiat)
}

// Currency ticks only change the conversion rate. Keep the small projection
// instead of retaining the entire collection and rebuilding stickers each time.
private struct VisualGramCardSnapshot {
    let address: String
    let balance: Int64
    let stickers: [WalletContext.CardSticker]

    init(accountId: EnginePeer.Id, appearance: VisualGramAppearance) {
        let card = VisualGramLocalAppearance.shared.displayWalletCard(accountId: accountId, peerId: accountId, server: nil, appearanceOverride: appearance)
        self.balance = appearance.enabled ? (appearance.grams ?? 0) : 0
        self.address = VisualGramLocalAppearance.displayedGramAddress(peerId: accountId, appearance: appearance)
        self.stickers = (card?.stickers ?? []).compactMap {
            WalletContext.CardSticker(serverSticker: $0, backgroundNftAddress: card?.backgroundNft?.address)
        }
    }
}

private func makeVisualGramWalletState(accountId: EnginePeer.Id, card: VisualGramCardSnapshot, transactions: [WalletContext.Transaction], collectibles: WalletContext.CollectiblesState, fiat: WalletContext.FiatState) -> WalletContext.State {
    return WalletContext.State(
        phase: .wallet(.init(address: card.address, publicKey: "")),
        balance: .value(card.balance, updatedAt: Int32(clamping: Int64(Date().timeIntervalSince1970))),
        transactions: .init(items: transactions, offset: 0, canLoadMore: false, isLoadingMore: false, error: nil),
        collectibles: collectibles,
        pendingTransfers: [],
        activeOperation: nil,
        fiat: fiat,
        cardStickers: card.stickers
    )
}

private func visualGramCollectibles(_ value: VisualGramAppearance, accountId: EnginePeer.Id) -> WalletContext.CollectiblesState {
    guard value.enabled, value.grams != nil else { return .empty }
    var seen = Set<String>()
    let items = VisualGramLocalAppearance.orderedOwnedGifts(in: value).compactMap { local -> WalletContext.Collectible? in
        guard let nft = VisualGramLocalAppearance.gramCardNft(local, accountId: accountId),
              seen.insert(nft.address).inserted else { return nil }
        return WalletContext.Collectible(nft: nft)
    }
    return .init(items: items, nextOffset: nil, isLoadingMore: false, error: nil)
}

public func visualGramWalletState(context: AccountContext, wallet: WalletContext) -> Signal<WalletContext.State, NoError> {
    let store = VisualGramLocalAppearance.shared
    let accountId = context.account.peerId
    // Only the selected currency and public rates come from the live wallet.
    let fiat = wallet.state |> map { $0.fiat } |> distinctUntilChanged
    let queue = Queue(name: "DuckGram.WalletCollectibles", qos: .userInitiated)
    let snapshots = store.changes
    |> deliverOn(queue)
    |> mapToSignal { _ -> Signal<(VisualGramCardSnapshot, [WalletContext.Transaction], WalletContext.CollectiblesState), NoError> in
        let appearance = store.appearance(accountId: accountId)
        let card = VisualGramCardSnapshot(accountId: accountId, appearance: appearance)
        let collectibles = visualGramCollectibles(appearance, accountId: accountId)
        let entries = appearance.enabled ? VisualGramBalanceHistory.grams.displayedEntries(in: appearance) : []
        let peerIds = Set(entries.compactMap { $0.peerId.map { EnginePeer.Id($0) } })
        let peers = context.engine.data.get(EngineDataMap(peerIds.map { TelegramEngine.EngineData.Item.Peer.Peer(id: $0) }))
        return peers |> deliverOn(queue) |> map { peers in
            let transactions = entries.map { entry -> WalletContext.Transaction in
                let peer = entry.peerId.flatMap { peers[EnginePeer.Id($0)] ?? nil }
                let peerId = entry.peerId.map { EnginePeer.Id($0) }
                    ?? entry.walletAddress.flatMap { VisualGramLocalAppearance.visualWalletPeer(address: $0) }
                let address = peerId.map { VisualGramLocalAppearance.visualWalletAddress(peerId: $0) } ?? entry.walletAddress
                let counterparty: WalletContext.Transaction.Peer
                if let peer, let address {
                    counterparty = .user(peer, address: address, domain: nil)
                } else if let address {
                    counterparty = .address(address, domain: nil)
                } else {
                    counterparty = .unsupported
                }
                return WalletContext.Transaction(
                    id: "duckgram:" + entry.kind.rawValue + ":" + entry.id,
                    presentationId: entry.kind == .transfer ? "pending:" + entry.id : nil,
                    logicalTime: "",
                    timestamp: entry.date,
                    direction: entry.amount < 0 ? .outgoing : .incoming,
                    amount: entry.amount,
                    fee: 0,
                    peer: counterparty,
                    comment: entry.comment
                )
            }
            return (card, transactions, collectibles)
        }
    }
    return combineLatest(snapshots, fiat)
    |> deliverOn(queue)
    |> map { snapshot, fiat in
        makeVisualGramWalletState(accountId: accountId, card: snapshot.0, transactions: snapshot.1, collectibles: snapshot.2, fiat: fiat)
    }
    |> deliverOnMainQueue
}
