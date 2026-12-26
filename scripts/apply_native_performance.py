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
                    self.visualGramMetadata.set((visualGramGiftCollectionSample""", """                case let .generic(gift):
                    duckGramRefreshGiftCatalog(account: context.account)
                    guard gift.upgradeStars != nil else { break }
                    self.visualGramMetadata.set((visualGramGiftCollectionSample""")
    replace(view, '                        strongSelf.starGiftsMap = starGiftsMap', '''                        if strongSelf.isVisualGramGift, strongSelf.visualGramCanManage,
                           case let .generic(stored) = strongSelf.subject.arguments?.gift,
                           stored.upgradeStars == nil, strongSelf.starGiftsMap[stored.id]?.upgradeStars == nil,
                           starGiftsMap[stored.id]?.upgradeStars != nil {
                            strongSelf.visualGramMetadata.set((visualGramGiftCollectionSample(account: context.account, giftId: stored.id)
                            |> deliverOnMainQueue).start(next: { [weak self] sample in
                                self?.visualGramUpgradeTemplate = sample
                            }))
                        }
                        strongSelf.starGiftsMap = starGiftsMap''')
    replace(view, '            self.giftVariantsDisposable.set((self.context.engine.payments.getStarGiftUpgradeAttributes(giftId: gift.giftId)', '''            let variants = self.isVisualGramGift
                ? duckGramUpgradeAttributes(account: self.context.account, giftId: gift.giftId)
                : self.context.engine.payments.getStarGiftUpgradeAttributes(giftId: gift.giftId)
            self.giftVariantsDisposable.set((variants''')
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
    optimize_profile(ui, grid)
    optimize_capture_timer(ui)
    optimize_upgrade(view, variants)
    optimize_spin(ui / "Gifts/GiftAnimationComponent/Sources/GiftCompositionComponent.swift")
    optimize_craft(core, craft)
    optimize_scroll_grid(variants, craft=False)
    optimize_scroll_grid(craft, craft=True)
    optimize_wallet(ui)


def optimize_capture_timer(ui):
    # The shared emoji renderer already advances by elapsed intervals at 30 Hz
    # in low-power mode. Use that cadence during capture, never cap the UI clock.
    renderer = ui / "DCTMultiAnimationRendererImpl/Sources/DCTMultiAnimationRendererImpl.swift"
    replace(renderer, """    private var displayTimer: Foundation.Timer?

    private(set) var isPlaying: Bool = false {
        didSet {
            if self.isPlaying != oldValue {
                if self.isPlaying {
                    if self.displayTimer == nil {""", """    private var displayTimer: Foundation.Timer?
    private var captureObserver: NSObjectProtocol?

    private(set) var isPlaying: Bool = false {
        didSet {
            if self.isPlaying != oldValue {
                self.updateDisplayTimer()
            }
        }
    }

    private func updateDisplayTimer() {
        self.displayTimer?.invalidate()
        self.displayTimer = nil
        guard self.isPlaying else { return }
        if self.captureObserver == nil {
            self.captureObserver = NotificationCenter.default.addObserver(forName: UIScreen.capturedDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
                self?.updateDisplayTimer()
            }
        }""")
    source = renderer.read_text(encoding="utf-8")
    start = source.index("                        final class TimerTarget: NSObject", source.index("    private func updateDisplayTimer()"))
    end = source.index("    public init() {", start)
    original = source[start:end]
    timer = original[:original.index("                        RunLoop.main.add(displayTimer, forMode: .common)")].splitlines()
    replace(renderer, original, "\n".join(line[16:] for line in timer)
            + "\n        RunLoop.main.add(displayTimer, forMode: .common)\n    }\n\n")
    replace(renderer, "let frameInterval = Double(self.frameSkip) / 60.0", """let step = UIScreen.main.isCaptured ? max(2, self.frameSkip) : self.frameSkip
        let frameInterval = Double(step) / 60.0""")
    replace(renderer, "        // The timer's target holds the renderer weakly", """        if let observer = self.captureObserver { NotificationCenter.default.removeObserver(observer) }
        // The timer's target holds the renderer weakly""")


def optimize_profile(ui, grid):
    # A large collection may contain thousands of models, but only pinned gifts
    # can enter the orbits. Do not construct colors or retain media for the rest.
    profile = ui / "PeerInfo/ProfileScreen/Sources"
    source = profile / "PageCore/ProfileOrbitGiftsSource.swift"
    replace(source, """        for item in state.gifts {
            guard case let .unique(gift) = item.gift else {
                candidates.append(ProfileOrbitGiftCandidate(id: "", isPinned: item.pinnedToTop, uniqueId: nil))
                continue
            }""", """        guard limit > 0 else { return [] }
        for item in state.gifts where item.pinnedToTop {
            guard case let .unique(gift) = item.gift, gift.id != wornId,
                  details[gift.slug] == nil else { continue }""")
    replace(source, "        }\n        return profileOrbitGifts(candidates,",
            "            if candidates.count == limit { break }\n        }\n        return profileOrbitGifts(candidates,")

    # The composited backdrop would be sampled for every moving lens on every frame.
    # Keep the native orbit physics, surface, sticker, patterns and gestures running.
    drop = profile / "ProfileGiftDropView.swift"
    replace(drop, "        self.bodyLayer.contentsScale = UIScreenScale", """        NotificationCenter.default.addObserver(self, selector: #selector(duckGramCaptureChanged), name: UIScreen.capturedDidChangeNotification, object: nil)
        self.bodyLayer.contentsScale = UIScreenScale""")
    replace(drop, "    private func updateLensPresence() {", """    @objc private func duckGramCaptureChanged() {
        self.updateLensPresence()
    }

    private func updateLensPresence() {""")
    replace(drop, "!self.suppressesLens && !UIAccessibility.isReduceTransparencyEnabled",
            "!self.suppressesLens && !UIAccessibility.isReduceTransparencyEnabled && !(self.window?.screen ?? UIScreen.main).isCaptured")

    # Reuse visible cells while their content and layout are unchanged. Continue
    # processing visibility, removal, the footer and empty states on every pass.
    replace(grid, "    private var starsProducts: [ProfileGiftsContext.State.StarGift]?", """    private var starsProducts: [ProfileGiftsContext.State.StarGift]? {
        didSet { self.duckGramCellStyle = nil }
    }
    private struct DuckGramCellStyle {
        let data: PresentationData
        let base: PresentationTheme?
        let tinted: Bool
        let glass: Bool
    }
    private var duckGramCellStyle: DuckGramCellStyle?
    @objc private func duckGramCaptureChanged() {
        self.duckGramCellStyle = nil
        self.updateScrolling(transition: .immediate)
    }""")
    replace(grid, "        self.dataDisposable = combineLatest(", """        NotificationCenter.default.addObserver(self, selector: #selector(duckGramCaptureChanged), name: UIScreen.capturedDidChangeNotification, object: nil)
        self.dataDisposable = combineLatest(""")
    replace(grid, "        var validIds = Set<AnyHashable>()", """        let useGlass = self.tintsColors && !(self.window?.screen ?? UIScreen.main).isCaptured
        let base = self.tintsColors ? self.baseTheme?() : nil
        let previous = self.duckGramCellStyle
        let reusable = !self.canSelect && !self.isReordering && self.reorderingItem == nil
        let reuseCells = reusable && transition.animation.isImmediate
            && previous?.data === params.presentationData && previous?.base === base
            && previous?.tinted == self.tintsColors && previous?.glass == useGlass
        self.duckGramCellStyle = reusable ? DuckGramCellStyle(data: params.presentationData, base: base, tinted: self.tintsColors, glass: useGlass) : nil
        var validIds = Set<AnyHashable>()""")
    replace(grid, "baseTheme: self.tintsColors ? self.baseTheme?() : nil,", "baseTheme: base,")
    replace(grid, "glassBackground: self.tintsColors,", "glassBackground: useGlass,")
    text = grid.read_text(encoding="utf-8")
    start = text.index("                var itemTransition = transition", text.index("validIds.insert(itemId)"))
    end = text.index("\n            }\n            itemFrame.origin.x +=", start)
    body = text[start:end]
    replace(grid, body, """                if !reuseCells || self.starsItems[itemId]?.1.view?.frame != itemFrame {
""" + "\n".join("    " + line if line.strip() else "" for line in body.splitlines()) + "\n                }")


def optimize_upgrade(view, variants):
    # A rejection loop never terminates for a collection with just one option.
    replace(variants, "        private func previewTimerTick() {", """        private static func nextPreviewIndex(after previous: Int, count: Int) -> Int {
            guard count > 1 else { return 0 }
            let index = Int.random(in: 0 ..< (count - 1))
            return index < previous % count ? index : index + 1
        }

        private func previewTimerTick() {""")
    for name in ("Symbol", "Backdrop"):
        replace(variants, f"""            let previous{name}Index = self.preview{name}Index
            var random{name}Index = previous{name}Index
            while random{name}Index == previous{name}Index && !self.preview{name}s.isEmpty {{
                random{name}Index = Int.random(in: 0 ..< self.preview{name}s.count)
            }}
            if !self.preview{name}s.isEmpty {{ self.preview{name}Index = random{name}Index }}""",
                f"""            self.preview{name}Index = Self.nextPreviewIndex(after: self.preview{name}Index, count: self.preview{name}s.count)""")

    # The reveal animation repeatedly requests the same presentation flags.
    # Invalidate on both subject and store changes. Mutations still recheck ownership.
    replace(view, "        private(set) var subject: GiftViewScreen.Subject", """        private var giftProjection: (revision: Int32, reference: StarGiftReference?, canManage: Bool)?
        private(set) var subject: GiftViewScreen.Subject {
            didSet { self.giftProjection = nil }
        }""")
    replace(view, "        fileprivate var visualGramReference: StarGiftReference? {", """        private func resolveVisualGramReference() -> StarGiftReference? {""")
    replace(view, """        fileprivate var visualGramCanManage: Bool {
            return VisualGramLocalAppearance.shared.canManageLocalGift(accountId: self.context.account.peerId, reference: self.visualGramReference)
        }""", """        private func visualGramProjection() -> (reference: StarGiftReference?, canManage: Bool) {
            let store = VisualGramLocalAppearance.shared
            let revision = store.giftDisplayRevision
            if let revision, let cached = self.giftProjection, cached.revision == revision {
                return (cached.reference, cached.canManage)
            }
            let reference = self.resolveVisualGramReference()
            let canManage = store.canManageLocalGift(accountId: self.context.account.peerId, reference: reference)
            if let revision, store.giftDisplayRevision == revision {
                self.giftProjection = (revision, reference, canManage)
            } else {
                self.giftProjection = nil
            }
            return (reference, canManage)
        }

        fileprivate var visualGramReference: StarGiftReference? { self.visualGramProjection().reference }
        fileprivate var visualGramCanManage: Bool { self.visualGramProjection().canManage }""")


def optimize_spin(spin):
    # Both the rolling animation and its idle preview used unbounded random
    # retries. Keep -1 for a revealed attribute when there are no candidates.
    replace(spin, "        private func tick() {", """        private static func nextSpinIndex(after previous: Int32, count: Int) -> Int32 {
            guard count > 0 else { return previous }
            guard count > 1 else { return 0 }
            guard previous >= 0 && Int(previous) < count else { return Int32.random(in: 0 ..< Int32(count)) }
            let index = Int32.random(in: 0 ..< Int32(count - 1))
            return index < previous ? index : index + 1
        }

        private func tick() {""")
    for name in ("Pattern", "Backdrop"):
        for indent in (20, 24):
            pad = " " * indent
            original = f"""let previous{name}Index = self.preview{name}Index
var random{name}Index = previous{name}Index
while random{name}Index == previous{name}Index && !self.preview{name}s.isEmpty {{
    random{name}Index = Int32.random(in: 0 ..< Int32(self.preview{name}s.count))
}}
if !self.preview{name}s.isEmpty {{ self.preview{name}Index = random{name}Index }}"""
            replace(spin, "\n".join(pad + line for line in original.splitlines()),
                    pad + f"self.preview{name}Index = Self.nextSpinIndex(after: self.preview{name}Index, count: self.preview{name}s.count)")
        replace(spin, f"if self.preview{name}Index != -1, case let",
                f"if self.preview{name}s.indices.contains(Int(self.preview{name}Index)), case let")
    replace(spin, "                    self.previewBackdrops = backdrops", """                    self.previewBackdrops = backdrops
                    if !models.indices.contains(Int(self.previewModelIndex)) { self.previewModelIndex = 0 }
                    if !patterns.indices.contains(Int(self.previewPatternIndex)) { self.previewPatternIndex = 0 }
                    if !backdrops.indices.contains(Int(self.previewBackdropIndex)) { self.previewBackdropIndex = 0 }""")
    replace(spin, "            self.spinLink = SharedDisplayLinkDriver.shared.add(framesPerSecond: .max,",
            "            self.spinLink = SharedDisplayLinkDriver.shared.add(framesPerSecond: UIScreen.main.isCaptured ? .fps(60) : .max,")
    # The passing models use only their first frame. Decode fewer pixels during
    # capture and keep the actual revealed gift at its native resolution.
    for size in ("geom.iconSize", "iconSize"):
        pad = "            " if size.startswith("geom.") else "                "
        replace(spin, pad + f"    width: Int({size}.width * 1.6),\n" +
                pad + f"    height: Int({size}.height * 1.6),\n" +
                pad + "    playbackMode: .still(.start),",
                pad + f"    width: Int({size}.width * (UIScreen.main.isCaptured ? 1.2 : 1.6)),\n" +
                pad + f"    height: Int({size}.height * (UIScreen.main.isCaptured ? 1.2 : 1.6)),\n" +
                pad + "    playbackMode: .still(.start),")


def optimize_craft(core, craft):
    # The context is created during presentation. Scan for missing metadata on
    # the same serial queue as the subsequent batches, never in the sheet init.
    source = core.read_text(encoding="utf8")
    start = source.index("            var requestedConfiguredFamily = false")
    end = source.index("\n        }\n    }\n\n    deinit { self.visualGramMetadata.dispose() }", start)
    block = source[start:end]
    replace(core, block, """            self.giftWorkQueue.async { [weak self] in
                guard let self else { return }
""" + indent_block(block) + "\n            }")

    # Indexing is independent of UIKit. Preserve manual selections which may
    # not be present in the context until the next sync.
    main = craft.with_name("GiftCraftScreen.swift")
    replace(main, "        private var availableGifts: [GiftItem] = []",
            "        private var pendingSelection: [Int64: GiftItem] = [:]")
    replace(main, """                self.availableGifts = [
                    initialGiftItem
                ]
""", "")
    source = main.read_text(encoding="utf8")
    start = source.index("                self.craftStateDisposable = (component.craftContext.state")
    end = source.index("                    self.component?.externalState.giftsMap = self.giftMap", start)
    replace(main, source[start:end], """                let indexQueue = Queue(name: "DuckGram.CraftIndex", qos: .userInitiated)
                var known = [initialGiftItem.gift.id: initialGiftItem]
                self.craftStateDisposable = (component.craftContext.state
                |> deliverOn(indexQueue)
                |> map { state -> (CraftGiftsContext.State, [Int64: GiftItem]) in
                    known.reserveCapacity(state.gifts.count)
                    for gift in state.gifts {
                        guard let reference = gift.reference, case let .unique(uniqueGift) = gift.gift else { continue }
                        known[uniqueGift.id] = GiftItem(gift: uniqueGift, reference: reference)
                    }
                    return (state, known)
                }
                |> deliverOnMainQueue).start(next: { [weak self] state, indexed in
                    guard let self, let component = self.component else { return }
                    self.craftState = state
                    self.giftMap = indexed
                    self.pendingSelection = self.pendingSelection.filter { indexed[$0.key] == nil }
                    for (id, item) in self.pendingSelection { self.giftMap[id] = item }
""")
    replace(main, "                                        self.giftMap[item.gift.id] = item",
            """                                        self.pendingSelection[item.gift.id] = item
                                        self.giftMap[item.gift.id] = item""")

    source = craft.read_text(encoding="utf8")
    start = source.index("                self.craftStateDisposable = (component.craftContext.state")
    end = source.index("                    var items: [GiftItem] = []", start)
    replace(craft, source[start:end], """                let selectingMain = component.selectingMainGift
                let selectedIds = component.selectedGiftIds
                let selectionQueue = Queue(name: "DuckGram.CraftSelection", qos: .userInitiated)
                self.craftStateDisposable = (component.craftContext.state
                |> deliverOn(selectionQueue)
                |> map { state -> (CraftGiftsContext.State, [GiftItem], [Int64: ProfileGiftsContext.State.StarGift]) in
""")
    replace(craft, "if component.selectingMainGift && uniqueGift.giftAddress", "if selectingMain && uniqueGift.giftAddress")
    replace(craft, "if component.selectedGiftIds.contains(uniqueGift.id)", "if selectedIds.contains(uniqueGift.id)")
    replace(craft, """                    self.availableGifts = items
                    self.giftMap = giftMap""", """                    return (state, items, giftMap)
                }
                |> deliverOnMainQueue).start(next: { [weak self] state, items, giftMap in
                    guard let self else { return }
                    self.craftState = state
                    self.renderedGrid = nil
                    self.availableGifts = items
                    self.giftMap = giftMap""")

    # Both the warp and the spin advance using elapsed time. Avoid requesting
    # 120 frames/s on ProMotion while recording a 60 fps video.
    cube = craft.with_name("CubeAnimationView.swift")
    replace(cube, "SharedDisplayLinkDriver.shared.add(framesPerSecond: .max)",
            "SharedDisplayLinkDriver.shared.add(framesPerSecond: UIScreen.main.isCaptured ? .fps(60) : .max)", expected=2)


def indent_block(text):
    return "\n".join("    " + line if line.strip() else "" for line in text.split("\n"))


def optimize_scroll_grid(path, *, craft):
    # A scroll inside the same rows only moves the scroll view. Keep the
    # headers/store in sync, but don't rebuild the visible gift components.
    if craft:
        signature = "        func updateScrolling(interactive: Bool, transition: ComponentTransition) -> CGFloat {"
        replace(path, "self.updateScrolling(interactive: update.isInteractive, transition: .immediate)",
                "self.updateScrolling(interactive: update.isInteractive, transition: .immediate, scrollOnly: true)")
        views = "gifts"
    else:
        signature = "        private func updateItems(transition: ComponentTransition) {"
        replace(path, "        private func updateScrolling(transition: ComponentTransition) {",
                "        private func updateScrolling(transition: ComponentTransition, scrollOnly: Bool = false) {")
        replace(path, "                self.updateScrolling(transition: .immediate)",
                "                self.updateScrolling(transition: .immediate, scrollOnly: true)")
        replace(path, "self.updateItems(transition: transition)", "self.updateItems(transition: transition, scrollOnly: scrollOnly)")
        replace(path, "            self.effectiveGifts = effectiveGifts", """            self.renderedGrid = nil
            self.effectiveGifts = effectiveGifts""")
        views = "giftItems"
    replace(path, signature, """        private struct RenderedGrid: Equatable {
            let frame: CGRect
            let columns: Int
            let left: CGFloat
            let width: CGFloat
            let rows: Range<Int>
            let time: Int32
        }
        private var renderedGrid: RenderedGrid?

""" + signature.replace("transition: ComponentTransition)", "transition: ComponentTransition, scrollOnly: Bool = false)"))
    source = path.read_text(encoding="utf8")
    start = source.index("            itemFrame.origin.y += CGFloat(startRow) * rowPitch")
    tail = "                self." + views + ".removeValue(forKey: id)\n            }"
    end = source.index(tail, start) + len(tail)
    loop = source[start:end].replace("validIds.append(itemId)", "validIds.insert(itemId)")
    replace(path, "            var validIds: [AnyHashable] = []", "")
    # Include time for craft so the locked item state refreshes at its deadline.
    key_time = "currentTime" if craft else "0"
    replace(path, source[start:end], """            var firstVisible = endRow
            var pastVisible = endRow
            // Use exactly the cell visibility predicate, including edge contact.
            var rowFrame = itemFrame
            rowFrame.origin.x = visibleBounds.minX
            rowFrame.size.width = visibleBounds.width
            rowFrame.origin.y += CGFloat(startRow) * rowPitch
            for row in startRow ..< endRow {
                if visibleBounds.intersects(rowFrame) {
                    firstVisible = min(firstVisible, row)
                    pastVisible = row + 1
                }
                rowFrame.origin.y += rowPitch
            }
            let grid = RenderedGrid(frame: itemFrame, columns: visibleColumns, left: visibleBounds.minX,
                width: visibleBounds.width, rows: firstVisible ..< pastVisible, time: """ + key_time + """)
            if !scrollOnly || !transition.animation.isImmediate || self.renderedGrid != grid {
                self.renderedGrid = grid
                var validIds = Set<AnyHashable>()
""" + indent_block(loop) + "\n            }")


def optimize_wallet(ui):
    screen = ui / "Wallet/WalletScreen/Sources/WalletScreen.swift"
    replace(screen, "            let serverSlugs = Set(serverCollectibles.compactMap { $0.nft?.gift?.slug })",
            "            let serverSlugs: Set<String> = self.updatedGifts.isEmpty ? [] : Set(serverCollectibles.compactMap { $0.nft?.gift?.slug })")
    # While showing transactions we need only the existence of collectibles
    # to render the tab. Keep the original path for sale and pending changes.
    source = screen.read_text(encoding="utf8")
    start = source.index("            let collectibles = serverCollectibles.filter {")
    end = source.index("            if self.pendingCollectiblesSection && !collectibles.isEmpty", start)
    block = source[start:end].replace("let collectibles = serverCollectibles.filter", "collectibles = serverCollectibles.filter")
    replace(screen, source[start:end], """            let collectibles: [WalletContext.Collectible]
            if component.visualGram && self.selectedSection == .transactions && !self.pendingCollectiblesSection
                && self.updatedGifts.isEmpty && self.suppressedCollectibleAddresses.isEmpty && outgoingCollectibleAddresses.isEmpty {
                collectibles = serverCollectibles
            } else {
""" + indent_block(block.rstrip()) + "\n            }\n")
    replace(screen, "            if self.selectedSection == .transactions && !collectibles.isEmpty {",
            "            if !component.visualGram && self.selectedSection == .transactions && !collectibles.isEmpty {")

    # Render the moving Metal surface at up to 2x when captured, matching
    # the built-in 2x QR button texture. UIKit text and overlays stay sharp.
    metal = ui / "Wallet/WalletCardComponent/Sources/WalletCardBackgroundView.swift"
    replace(metal, "    var hasQRChip: Bool {", """    var captureActive = false

    var hasQRChip: Bool {""")
    replace(metal, "        let displayScale = UIScreenScale",
            "        let displayScale = self.captureActive ? min(UIScreenScale, 2.0) : UIScreenScale")
    replace(metal, "        self.metalView.metalLayer.update(\n", """        self.metalView.metalLayer.captureActive = UIScreen.main.isCaptured
        self.metalView.metalLayer.update(
""")
