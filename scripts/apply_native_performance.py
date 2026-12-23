"""Bound grid layout to the viewport and keep local gift work off the UI thread."""
from prepare_native import replace


def apply_performance(root):
    modules = root / "submodules"
    ui = modules / "TelegramUI/Components"
    grid = ui / "PeerInfo/PeerInfoVisualMediaPaneNode/Sources/GiftsListView.swift"
    replace(grid, "        var validIds: [AnyHashable] = []", "        var validIds = Set<AnyHashable>()")
    replace(grid, "                validIds.append(itemId)", "                validIds.insert(itemId)")
    replace(grid, """        var index: Int32 = 0
        for product in starsProducts {""", """        let rowStride = starsOptionSize.height + optionSpacing
        let rowCount = (starsProducts.count + itemsInRow - 1) / itemsInRow
        func boundedRow(_ y: CGFloat) -> Int {
            guard rowStride > 0, y.isFinite else { return y > 0 ? rowCount : 0 }
            return Int(min(CGFloat(rowCount), max(0, floor((y - topInset) / rowStride))))
        }
        let firstRow = max(0, boundedRow(visibleBounds.minY) - 1)
        let endRow = min(rowCount, boundedRow(visibleBounds.maxY) + 2)
        let startIndex = min(starsProducts.count, firstRow * itemsInRow)
        let endIndex = min(starsProducts.count, endRow * itemsInRow)
        itemFrame.origin.y += CGFloat(firstRow) * rowStride
        var index = Int32(startIndex)
        for product in starsProducts[startIndex ..< max(startIndex, endIndex)] {""")
    replace(grid, """                    for reference in reorderedReferences {
                        if let index = stateItems.firstIndex(where: { $0.reference == reference }) {""", """                    var indexForReference: [StarGiftReference: Int] = [:]
                    for i in stateItems.indices {
                        if let ref = stateItems[i].reference, indexForReference[ref] == nil { indexForReference[ref] = i }
                    }
                    for reference in reorderedReferences {
                        if let index = indexForReference[reference] {""")

    core = modules / "TelegramCore/Sources/TelegramEngine/Payments/StarGifts.swift"
    replace(core, """    private let visualGramMetadata = DisposableSet()""", """    private let visualGramMetadata = DisposableSet()
    private let giftWorkQueue = Queue(name: "DuckGram.CraftGifts")""")
    replace(core, """            return VisualGramLocalAppearance.shared.changes |> map { _ in
                let gifts = VisualGramLocalAppearance.shared.craftableLocalGifts""", """            return VisualGramLocalAppearance.shared.changes |> deliverOn(self.giftWorkQueue) |> map { _ -> State in
                let gifts = VisualGramLocalAppearance.shared.craftableLocalGifts""")
    replace(core, """count: Int32(gifts.count), dataState: .ready(canLoadMore: false, nextOffset: nil))
            }""", """count: Int32(gifts.count), dataState: .ready(canLoadMore: false, nextOffset: nil))
            } |> deliverOnMainQueue""")
    replace(core, """            |> take(1) |> castError(CraftStarGiftError.self)
            |> mapToSignal { attributes in""", """            |> take(1) |> castError(CraftStarGiftError.self)
            |> deliverOn(self.giftWorkQueue)
            |> mapToSignal { attributes -> Signal<ProfileGiftsContext.State.StarGift, CraftStarGiftError> in""")
    replace(core, """                case let .failure(error): return .fail(error)
                }
            }
        }
""", """                case let .failure(error): return .fail(error)
                }
            }
            |> deliverOnMainQueue
        }
""")
    replace(core, "giftId: giftId, forCrafting: true) |> deliverOnMainQueue).start(next: { sample in", "giftId: giftId, forCrafting: true) |> deliverOn(self.giftWorkQueue)).start(next: { sample in")
    replace(core, "            var requestedConfiguredFamily = false", """            var requestedConfiguredFamily = false
            typealias CraftSource = (StarGiftReference, StarGift.UniqueGift)
            var missing: [CraftSource] = []""")
    replace(core, """                let metadata: Signal<StarGift.UniqueGift?, NoError>
                if gift.id < 0 && UUID(uuidString: String(gift.slug.dropFirst(5))) != nil {
                    metadata = visualGramGiftCollectionSample(account: account, giftId: gift.giftId)
                } else {
                    metadata = _internal_getUniqueStarGift(account: account, slug: gift.slug) |> map { Optional($0) } |> `catch` { _ in .single(nil) }
                }
                self.visualGramMetadata.add((metadata |> deliverOnMainQueue).start(next: { fresh in
                    guard let fresh else { return }
                    VisualGramLocalAppearance.shared.updateLocalCraftMetadata(accountId: account.peerId, reference: local.reference(accountId: account.peerId), gift: fresh)
                }))
            }""", """                missing.append((local.reference(accountId: account.peerId), gift))
            }
            if !missing.isEmpty {
                let work = self.giftWorkQueue
                let batches = Signal<[CraftSource], NoError> { subscriber in
                    for i in stride(from: 0, to: missing.count, by: 6) {
                        subscriber.putNext(Array(missing[i ..< min(i + 6, missing.count)]))
                    }
                    subscriber.putCompletion()
                    return EmptyDisposable
                }
                self.visualGramMetadata.add((batches |> deliverOn(work)
                |> mapToQueue { batch -> Signal<[CraftSource?], NoError> in
                    let requests = batch.map { source -> Signal<CraftSource?, NoError> in
                        let (reference, gift) = source
                        let metadata: Signal<StarGift.UniqueGift?, NoError>
                        if gift.id < 0 && UUID(uuidString: String(gift.slug.dropFirst(5))) != nil {
                            metadata = visualGramGiftCollectionSample(account: account, giftId: gift.giftId)
                        } else {
                            metadata = _internal_getUniqueStarGift(account: account, slug: gift.slug) |> map { Optional($0) } |> `catch` { _ in .single(nil) }
                        }
                        return metadata |> take(1) |> timeout(12.0, queue: work, alternate: .single(nil))
                        |> map { fresh -> CraftSource? in fresh.map { (reference, $0) } }
                    }
                    return combineLatest(requests) |> deliverOn(work)
                }).start(next: { results in
                    VisualGramLocalAppearance.shared.updateLocalCraftBatch(accountId: account.peerId, updates: results.compactMap { $0 })
                }))
            }""")

    view = ui / "Gifts/GiftViewScreen/Sources/GiftViewScreen.swift"
    replace(view, """                case let .generic(gift):
                    self.visualGramMetadata.set((visualGramGiftCollectionSample""", """                case let .generic(gift) where gift.upgradeStars != nil:
                    self.visualGramMetadata.set((visualGramGiftCollectionSample""")
    replace(view, """duckGramCraftMetadata(account: context.account, gift: gift) |> deliverOnMainQueue).start(next: { [weak self] fresh in
                        guard let self, let fresh else { return }
                        VisualGramLocalAppearance.shared.updateLocalCraftMetadata(accountId: id.peerId, reference: reference, gift: fresh, collectionFallback: fresh.slug != gift.slug)
                        guard let refreshed = VisualGramLocalAppearance.shared.localGift(accountId: context.account.peerId, reference: reference), refreshed.direction == .received, refreshed.isHistoryOnly != true else { return }""", """duckGramCraftMetadata(account: context.account, gift: gift)
                    |> deliverOn(Queue.concurrentDefaultQueue())
                    |> map { fresh -> Bool in
                        guard let fresh else { return false }
                        VisualGramLocalAppearance.shared.updateLocalCraftMetadata(accountId: id.peerId, reference: reference, gift: fresh, collectionFallback: fresh.slug != gift.slug)
                        return true
                    }
                    |> deliverOnMainQueue).start(next: { [weak self] changed in
                        guard let self, changed, self.visualGramReference == reference,
                              let refreshed = VisualGramLocalAppearance.shared.localGift(accountId: context.account.peerId, reference: reference), refreshed.direction == .received, refreshed.isHistoryOnly != true else { return }""")
    replace(view, """                      case let .message(messageId) = reference, let preview = self.upgradePreview,
                      let result = VisualGramLocalAppearance.shared.upgradeLocalGift(accountId: self.context.account.peerId, reference: reference, preview: preview, keepOriginalInfo: self.keepOriginalInfo, template: self.visualGramUpgradeTemplate, catalogGift: self.starGiftsMap[eligibleGift.id]) else { return }
                self.subject = .profileGift(messageId.peerId, result)
                self.testUpgradeAnimation = true
                self.revealedAttributes.removeAll()
                self.commitUpgrade()""", """                      case let .message(messageId) = reference, let preview = self.upgradePreview else { return }
                let accountId = self.context.account.peerId
                let keepInfo = self.keepOriginalInfo
                let template = self.visualGramUpgradeTemplate
                let catalogGift = self.starGiftsMap[eligibleGift.id]
                self.inProgress = true
                self.updated()
                Queue.concurrentDefaultQueue().async { [weak self] in
                    let result = VisualGramLocalAppearance.shared.upgradeLocalGift(accountId: accountId, reference: reference, preview: preview, keepOriginalInfo: keepInfo, template: template, catalogGift: catalogGift)
                    Queue.mainQueue().async { [weak self] in
                        guard let self else { return }
                        self.inProgress = false
                        guard self.visualGramReference == reference, let result else { self.updated(); return }
                        self.subject = .profileGift(messageId.peerId, result)
                        self.testUpgradeAnimation = true
                        self.revealedAttributes.removeAll()
                        self.commitUpgrade()
                    }
                }""")

    # Synchronous read paths used during peer-info layout must not rebuild thousands of gifts.
    replace(core, "    var _state: ProfileGiftsContext.State?", """    var displayVersion: UInt64 = 0
    var _state: ProfileGiftsContext.State? {
        didSet { self.displayVersion &+= 1 }
    }""")
    replace(core, "    public var currentState: ProfileGiftsContext.State? {", """    private var tabPreview: (UInt64, Int32, [State.StarGift])?
    public var giftTabPreview: [State.StarGift] {
        guard Thread.isMainThread, let revision = VisualGramLocalAppearance.shared.giftDisplayRevision else {
            return Array(self.currentState?.gifts.prefix(3) ?? [])
        }
        var version: UInt64 = 0
        self.impl.syncWith { version = $0.displayVersion }
        if let cached = self.tabPreview, cached.0 == version && cached.1 == revision {
            return cached.2
        }
        let icons = Array(self.currentState?.gifts.prefix(3) ?? [])
        self.tabPreview = (version, revision, icons)
        return icons
    }

    public var giftNotificationsEnabled: Bool {
        var enabled = false
        self.impl.syncWith { enabled = $0._state?.notificationsEnabled ?? false }
        return enabled
    }

    public var currentState: ProfileGiftsContext.State? {""")
    pane = grid.parent / "PeerInfoGiftsPaneNode.swift"
    replace(pane, "selected: self.profileGifts.currentState?.notificationsEnabled ?? false", "selected: self.profileGifts.giftNotificationsEnabled")
    container, = (ui / "PeerInfo").rglob("PeerInfoPaneContainerNode.swift")
    replace(container, """                        var icons: [ProfileGiftsContext.State.StarGift] = []
                        if let gifts = data?.profileGiftsContext?.currentState?.gifts.prefix(3) {
                            icons = Array(gifts)
                        }""", """                        let icons = data?.profileGiftsContext?.giftTabPreview ?? []""")

    # These three fixed-stride grids also traversed the whole catalog on each frame.
    def window(path, loop, data, columns, pitch, indent=12):
        pad = " " * indent
        lines = [
            f"let visibleColumns = {columns}",
            f"let rowPitch = max(1.0, {pitch})",
            f"let totalRows = ({data}.count + visibleColumns - 1) / visibleColumns",
            "let gridTop = itemFrame.minY",
            "func gridRow(_ y: CGFloat) -> Int {",
            "    guard y.isFinite else { return y > 0 ? totalRows : 0 }",
            "    return Int(min(CGFloat(totalRows), max(0, floor((y - gridTop) / rowPitch))))",
            "}",
            "let startRow = max(0, gridRow(visibleBounds.minY) - 1)",
            "let endRow = min(totalRows, gridRow(visibleBounds.maxY) + 2)",
            f"let firstIndex = min({data}.count, startRow * visibleColumns)",
            f"let lastIndex = max(firstIndex, min({data}.count, endRow * visibleColumns))",
            "itemFrame.origin.y += CGFloat(startRow) * rowPitch",
            f"for {loop} in {data}[firstIndex ..< lastIndex] {{",
        ]
        original = f"{pad}for {loop} in {data} {{"
        if data == "starGifts":
            original += "\n" + pad + "    var isVisible = false"
            lines.append("    var isVisible = false")
        replace(path, original, "\n".join(pad + line for line in lines))

    craft = ui / "Gifts/GiftCraftScreen/Sources/SelectCraftGiftScreen.swift"
    window(craft, "gift", "self.availableGifts", "itemsInRow", "itemSize.height + itemSpacing")
    replace(craft, "            var itemsHeight: CGFloat = 0.0", """            let rows = (self.availableGifts.count + itemsInRow - 1) / itemsInRow
            let itemsHeight = max(0.0, CGFloat(rows) * (itemSize.height + itemSpacing) - itemSpacing)""")
    replace(craft, "                itemsHeight = itemFrame.maxY - contentHeight", "")
    variants, = (ui / "Gifts").rglob("GiftUpgradeVariantsScreen.swift")
    window(variants, "attributeList", "self.effectiveGifts", "3", "optionSize.height + optionSpacing")
    options, = (ui / "Gifts").rglob("GiftOptionsScreen.swift")
    window(options, "gift", "starGifts", "3", "starsOptionSize.height + optionSpacing", 16)
    replace(options, "fileprivate var transferStarGifts: [ProfileGiftsContext.State.StarGift]?", """fileprivate var transferStarGifts: [ProfileGiftsContext.State.StarGift]? {
            didSet { self.starGiftsVersion &+= 1 }
        }""")
    replace(options, "currentFilter != .transfer && currentFilter != .resale", "currentFilter != .resale")
