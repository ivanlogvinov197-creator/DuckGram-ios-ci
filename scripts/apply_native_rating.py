"""Keep the stock rating sheet, its native preview and level-wrap animation."""
import shutil

from prepare_native import replace


def apply_rating(root, project):
    core = root / "submodules/TelegramCore/Sources"
    peer = root / "submodules/TelegramUI/Components/PeerInfo"
    sheet = peer / "ProfileLevelInfoScreen/Sources"
    legacy = peer / "PeerInfoScreen/Sources"
    v2 = peer / "ProfileScreen/Sources/ProfileScreen.swift"
    for dest, name in ((core, "VisualGramRating"), (sheet, "VisualGramRatingPlayback"),
                       (legacy, "VisualGramRatingEditor")):
        shutil.copyfile(project / f"native/{name}.swift", dest / f"{name}.swift")

    update = core / "TelegramEngine/Peers/UpdateCachedPeerData.swift"
    anchor = "                                                timestamp: starsMyPendingRatingDate\n                                            )\n                                        }\n"
    replace(update, anchor, anchor + """                                        VisualGramRatingScale.observeTelegram(mappedStarRating)
                                        VisualGramRatingScale.observeTelegram(pendingRating?.rating)
""")

    screen = sheet / "ProfileLevelInfoScreen.swift"
    replace(screen, "        private var isPreviewingPendingRating: Bool = false\n", """        private var isPreviewingPendingRating: Bool = false
        private var duckGramPlayback: DuckGramRatingPlayback?
""")
    # Limit substitutions to SheetContent.View, leaving the parent component immutable.
    replace(screen, "component.starRating.stars", "visibleRating.stars", expected=4)
    replace(screen, "component.starRating.level", "visibleRating.level")
    replace(screen, "component.starRating.nextLevelStars", "visibleRating.nextLevelStars", expected=2)
    replace(screen, "progress(for: component.starRating)", "progress(for: visibleRating)")
    replace(screen, "if let pendingStarRating = component.pendingStarRating,", "if let pendingStarRating = visiblePending,", expected=2)
    replace(screen, "            self.component = component\n            self.state = state\n            self.environment = environment\n",
            """            let firstLayout = self.component == nil
            self.component = component
            self.state = state
            self.environment = environment
            if firstLayout {
                self.duckGramPlayback = DuckGramRatingPlayback(context: component.context, peerId: component.peer.id,
                    rating: component.starRating, pending: component.pendingStarRating, invalidate: { [weak self] in
                        (self?.environment?.controller() as? ProfileLevelInfoScreen)?.dismissAnimated()
                    }, refresh: { [weak self] animate in
                        guard let self else { return }
                        let wrap = animate && !self.isPreviewingPendingRating
                        self.isPreviewingPendingRating = false
                        var transition: ComponentTransition = animate ? .spring(duration: 0.4) : .immediate
                        transition = transition.withUserData(TransitionHint(isChangingPreview: wrap))
                        self.state?.updated(transition: transition)
                    })
            }
            let visibleRating = self.duckGramPlayback?.rating ?? component.starRating
            let visiblePending = self.duckGramPlayback == nil ? component.pendingStarRating : self.duckGramPlayback?.pending
""")
    replace(screen, "                            self.isPreviewingPendingRating = !self.isPreviewingPendingRating",
            """                            guard self.duckGramPlayback?.applied != true else { return }
                            self.isPreviewingPendingRating = !self.isPreviewingPendingRating""")

    # The owner can reach this sheet through either implementation of My Profile.
    for path in (v2, legacy / "PeerInfoScreen.swift"):
        replace(path, "import TelegramCore\n", "import TelegramCore\nimport ProfileLevelInfoScreen\n")
    replace(v2, "            self.actionEnvironment.data = data\n",
            """            self.actionEnvironment.data = data
            ProfileLevelInfoScreen.duckGramShowLevelUp(from: self, context: self.context, peer: data.peer)
""")
    replace(v2, "        super.viewDidAppear(animated)\n        self.refreshPersonalChannelsIfNeeded()",
            """        super.viewDidAppear(animated)
        ProfileLevelInfoScreen.duckGramShowLevelUp(from: self, context: self.context, peer: self.currentData?.peer)
        self.refreshPersonalChannelsIfNeeded()""")
    path = legacy / "PeerInfoScreen.swift"
    replace(path, "        self.data = data\n", """        self.data = data
        if !self.isSettings {
            ProfileLevelInfoScreen.duckGramShowLevelUp(from: self.controller, context: self.context, peer: data.peer)
        }
""")
    replace(path, "        self.controllerNode.refreshHasPersonalChannelsIfNeeded()\n",
            """        if !self.isSettings {
            ProfileLevelInfoScreen.duckGramShowLevelUp(from: self, context: self.context, peer: self.controllerNode.data?.peer)
        }
        self.controllerNode.refreshHasPersonalChannelsIfNeeded()
""")
