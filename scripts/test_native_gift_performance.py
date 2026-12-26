"""Offline regression checks for the gift hot paths. Timings are Python models only."""
from pathlib import Path
import math
import random
import sys
import time
import statistics


def journal(old, new, indexed):
    if not indexed:
        def lookup(items, uid):
            return next(((n, x) for n, x in enumerate(items) if x[0] == uid), (0, None))
        changes = []
        for uid in sorted({x[0] for x in old + new}):
            i, before = lookup(old, uid)
            after = lookup(new, uid)[1]
            if before != after:
                changes.append((uid, before, i, after))
        return changes
    positions, seen, changes = {}, set(), []
    for i, value in enumerate(old):
        positions.setdefault(value[0], i)
    for value in new:
        uid = value[0]
        if uid in seen:
            continue
        seen.add(uid)
        i = positions.get(uid)
        before = old[i] if i is not None else None
        if before != value:
            changes.append((uid, before, i or 0, value))
    for uid, i in positions.items():
        if uid not in seen:
            changes.append((uid, old[i], i, None))
    return sorted(changes)


def visible(n, columns, pitch, top, offset, height, bounded):
    rows = math.ceil(n / columns)
    def clamp(y):
        return min(rows, max(0, math.floor((y - top) / pitch)))
    first = max(0, clamp(offset) - 1) * columns if bounded else 0
    end = min(n, (clamp(offset + height) + 2) * columns) if bounded else n
    return [i for i in range(first, end) if
            top + (i // columns) * pitch < offset + height and
            top + (i // columns + 1) * pitch - 10 > offset], max(0, end - first)


def timed(fn):
    samples = []
    for _ in range(5):
        start = time.perf_counter()
        fn()
        samples.append((time.perf_counter() - start) * 1000)
    return statistics.median(samples)


def main(root):
    modules = Path(root) / "submodules"
    ui = modules / "TelegramUI/Components"
    grid = (ui / "PeerInfo/PeerInfoVisualMediaPaneNode/Sources/GiftsListView.swift").read_text(encoding="utf8")
    assert "for product in starsProducts[startIndex ..< max(startIndex, endIndex)]" in grid
    assert "var index = Int32(startIndex)" in grid and "validIds.insert(itemId)" in grid
    assert grid.index("validIds.insert(itemId)") < grid.index("if !reuseCells") < grid.index("visibleItem.update(")
    assert "didSet { self.duckGramCellStyle = nil }" in grid
    assert "!self.canSelect && !self.isReordering" in grid
    assert "previous?.data === params.presentationData" in grid
    assert "previous?.base === base" in grid and "glassBackground: useGlass" in grid
    profile = ui / "PeerInfo/ProfileScreen/Sources"
    orbit = (profile / "PageCore/ProfileOrbitGiftsSource.swift").read_text(encoding="utf8")
    assert orbit.index("where item.pinnedToTop") < orbit.index("for attribute in gift.attributes")
    assert "if candidates.count == limit { break }" in orbit
    renderer = (ui / "DCTMultiAnimationRendererImpl/Sources/DCTMultiAnimationRendererImpl.swift").read_text(encoding="utf8")
    assert "UIScreen.main.isCaptured ? max(2, self.frameSkip) : self.frameSkip" in renderer
    assert "let frameInterval = Double(step) / 60.0" in renderer
    assert "animationTick(frameInterval: frameInterval)" in renderer
    for view in (grid, renderer, (profile / "ProfileGiftDropView.swift").read_text(encoding="utf8"),
                 (ui / "PeerInfo/PeerInfoCoverComponent/Sources/VisualGramProfileGiftBubbles.swift").read_text(encoding="utf8")):
        assert "UIScreen.capturedDidChangeNotification" in view and ".isCaptured" in view
    print("PASS capture observer, timer cadence, cell invalidation and orbit selection guards")
    for name in ("SelectCraftGiftScreen", "GiftUpgradeVariantsScreen", "GiftOptionsScreen"):
        screen, = (ui / "Gifts").rglob(name + ".swift")
        text = screen.read_text(encoding="utf8")
        assert "itemFrame.origin.y += CGFloat(startRow) * rowPitch" in text and "[firstIndex ..< lastIndex]" in text
        if name != "GiftOptionsScreen":
            assert "scrollOnly: true" in text and "scrollOnly: Bool = false" in text
            assert "if !scrollOnly || !transition.animation.isImmediate || self.renderedGrid != grid" in text
            assert "self.renderedGrid = nil" in text and "var validIds = Set<AnyHashable>()" in text
            assert "visibleBounds.intersects(rowFrame)" in text and "visibleBounds.intersects(itemFrame)" in text
        if name == "SelectCraftGiftScreen":
            assert "CGFloat(rows) * (itemSize.height + itemSpacing)" in text
            assert text.index("deliverOn(selectionQueue)") < text.index("for gift in state.gifts") < text.index("self.availableGifts = items")
            assert "time: currentTime)" in text
        if name == "GiftUpgradeVariantsScreen":
            assert "while random" not in text and "guard count > 1 else { return 0 }" in text
    spin = (ui / "Gifts/GiftAnimationComponent/Sources/GiftCompositionComponent.swift").read_text(encoding="utf8")
    assert "while random" not in spin and spin.count("Self.nextSpinIndex(after:") == 4
    assert spin.count("UIScreen.main.isCaptured ? 1.2 : 1.6") == 4
    assert "self.previewPatterns.indices.contains" in spin and "self.previewBackdrops.indices.contains" in spin
    cube = (ui / "Gifts/GiftCraftScreen/Sources/CubeAnimationView.swift").read_text(encoding="utf8")
    assert cube.count("UIScreen.main.isCaptured ? .fps(60) : .max") == 2
    wallet = (ui / "Wallet/WalletScreen/Sources/WalletScreen.swift").read_text(encoding="utf8")
    assert "if !component.visualGram && self.selectedSection == .transactions && !collectibles.isEmpty" in wallet
    assert "self.updatedGifts.isEmpty && self.suppressedCollectibleAddresses.isEmpty && outgoingCollectibleAddresses.isEmpty" in wallet
    assert "self.updatedGifts.isEmpty ? [] : Set(serverCollectibles." in wallet
    card = (ui / "Wallet/WalletCardComponent/Sources/WalletCardBackgroundView.swift").read_text(encoding="utf8")
    assert "self.captureActive ? min(UIScreenScale, 2.0) : UIScreenScale" in card
    view = (ui / "Gifts/GiftViewScreen/Sources/GiftViewScreen.swift").read_text(encoding="utf8")
    commit = view[view.index("func commitUpgrade()"):]
    assert commit.index("self.inProgress = true") < commit.index("Queue.concurrentDefaultQueue().async") < commit.index("upgradeLocalGift(") < commit.index("Queue.mainQueue().async")
    core = (modules / "TelegramCore/Sources/TelegramEngine/Payments/StarGifts.swift").read_text(encoding="utf8")
    assert "updateLocalCraftBatch(" in core and "mapToQueue { batch" in core
    assert "self.giftWorkQueue.async { [weak self] in" in core
    assert "didSet { self.giftProjection = nil }" in view and "cached.revision == revision" in view
    print("PASS upgrade, craft, GRAM and recording patch guards")
    assert "self.tabPreview = (version, revision, icons)" in core
    native = Path(__file__).resolve().parents[1] / "native"
    ledger = (native / "VisualGramGiftOperations.swift").read_text(encoding="utf8")
    assert "oldPositions[current.identifier]" in ledger and "let oldIndex = old.firstIndex" not in ledger
    rng = random.Random(1134)
    for _ in range(1000):
        def sample():
            return [(rng.randrange(30), rng.randrange(6)) for _ in range(rng.randrange(70))]
        a, b = sample(), sample()
        assert journal(a, b, False) == journal(a, b, True)
        n = rng.choice([0, 1, 2, 100, 4999, 5000])
        c = rng.randint(1, 9)
        pitch = rng.uniform(80, 180)
        args = (n, c, pitch, rng.uniform(-50, 250), rng.uniform(-500, n / c * pitch + 500), rng.randint(1, 1400))
        assert visible(*args, False)[0] == visible(*args, True)[0]
    before = [(str(i), 0) for i in range(5000)]
    after = before[:-1] + [("4999", 1)]
    assert journal(before, after, False) == journal(before, after, True)
    args = (5000, 3, 123, 16, 28500, 844)
    print("PASS 1000 journal + 1000 viewport cases, old/new visible indices identical")
    print("Grid iterations:", visible(*args, False)[1], "->", visible(*args, True)[1])
    print("Python model, median of 5, ms (not device timings)")
    for indexed in (False, True):
        print("indexed" if indexed else "baseline",
              "journal %.3f" % timed(lambda: journal(before, after, indexed)),
              "100 scroll frames %.3f" % timed(lambda: [visible(*args, indexed) for _ in range(100)]))


if __name__ == "__main__":
    main(sys.argv[1])
