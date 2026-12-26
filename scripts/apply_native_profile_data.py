"""Share local presentation with every native 13.5 profile/settings consumer."""
import re

from prepare_native import replace


def apply_chat_verification(ui):
    panel = ui / "ChatVerifiedPeerTitlePanelNode.swift"
    replace(panel, "    private var presentationInterfaceState: ChatPresentationInterfaceState?\n",
            "    var recordsDisplayNotice = true\n    private var presentationInterfaceState: ChatPresentationInterfaceState?\n")
    replace(panel, "            if isFirstTime {\n                let _ = ApplicationSpecificNotice.setDisplayedPeerVerification",
            "            if isFirstTime, self.recordsDisplayNotice {\n                let _ = ApplicationSpecificNotice.setDisplayedPeerVerification")
    node = ui / "ChatControllerNode.swift"
    replace(node, "    private var currentTitleAccessoryPanelNode: ChatTitleAccessoryPanelNode?\n", """    private var currentTitleAccessoryPanelNode: ChatTitleAccessoryPanelNode?
    private var visualGramVerificationPanel: ChatVerifiedPeerTitlePanelNode?
    private var visualGramVerificationPeer: EnginePeer?
    private var visualGramVerification: PeerVerification?
    private let visualGramVerificationDisposable = MetaDisposable()

    private static func visualGramShowsVerification(_ subject: ChatControllerSubject?) -> Bool {
        switch subject {
        case nil, .message: return true
        default: return false
        }
    }

    private func refreshVisualGramVerification(force: Bool) {
        let state = self.chatPresentationInterfaceState
        guard case let .peer(id) = state.chatLocation, id != self.context.account.peerId,
              let raw = state.renderedPeer?.peer, raw.id == id else {
            self.visualGramVerificationPeer = nil
            self.visualGramVerification = nil
            return
        }
        let peer = EnginePeer(raw)
        guard force || self.visualGramVerificationPeer != peer else { return }
        self.visualGramVerificationPeer = peer
        let appearance = VisualGramLocalAppearance.shared.appearance(accountId: self.context.account.peerId, targetPeerId: id)
        self.visualGramVerification = appearance.displayVerification(for: peer)
    }
""")
    replace(node, "        self.inputMediaNodeDataDisposable = (self.inputMediaNodeDataPromise.get()\n", """        self.visualGramVerificationDisposable.set((VisualGramLocalAppearance.shared.changes
        |> deliverOnMainQueue).start(next: { [weak self] _ in
            guard let self else { return }
            let oldValue = self.visualGramVerification
            self.refreshVisualGramVerification(force: true)
            if self.visualGramVerification != oldValue { self.requestLayout(.immediate) }
        }))
        self.inputMediaNodeDataDisposable = (self.inputMediaNodeDataPromise.get()
""")
    replace(node, "        self.companionSettingsDisposable?.dispose()\n",
            "        self.visualGramVerificationDisposable.dispose()\n        self.companionSettingsDisposable?.dispose()\n")
    # A separate slot keeps pinned messages, reports and contact actions reachable.
    replace(node, "        var titleAccessoryPanelNode: ChatTitleAccessoryPanelNode?\n", """        self.refreshVisualGramVerification(force: false)
        let verificationState = self.chatPresentationInterfaceState
        if !hideTopPanels, case .standard(.default) = verificationState.mode,
           verificationState.search == nil, verificationState.peerVerification == nil,
           !verificationState.peerIsBlocked, verificationState.contactStatus?.peerStatusSettings?.contains(.spam) != true,
           let verification = self.visualGramVerification,
           let peer = self.visualGramVerificationPeer,
           peer.restrictionText(platform: "ios", contentSettings: self.context.currentContentSettings.with { $0 }) == nil,
           Self.visualGramShowsVerification(verificationState.subject) {
            let panel = self.visualGramVerificationPanel ?? ChatVerifiedPeerTitlePanelNode(
                context: self.context, animationCache: self.controllerInteraction.presentationContext.animationCache,
                animationRenderer: self.controllerInteraction.presentationContext.animationRenderer)
            panel.recordsDisplayNotice = false
            panel.interfaceInteraction = self.interfaceInteraction
            self.visualGramVerificationPanel = panel
            headerPanels.append(HeaderPanelContainerComponent.Panel(
                key: "visualGramVerification", orderIndex: 3,
                component: AnyComponent(LegacyChatHeaderPanelComponent(
                    panelNode: panel, interfaceState: verificationState.updatedPeerVerification(verification)
                ))))
        } else {
            self.visualGramVerificationPanel = nil
        }

        var titleAccessoryPanelNode: ChatTitleAccessoryPanelNode?
""")


def wrap_source(path, name):
    text = path.read_text(encoding="utf-8")
    start = text.index("public func " + name + "(")
    end = text.index(") -> Signal<PeerInfoScreenData, NoError> {", start)
    end += len(") -> Signal<PeerInfoScreenData, NoError> {")
    signature = text[start:end]
    declarations = "\n".join(line for line in signature.splitlines() if not line.lstrip().startswith("//"))
    parameters = re.findall(r"(?:\(\s*|,\s*)(\w+):", declarations)
    expected = 18 if name == "peerInfoScreenData" else 10
    if len(parameters) != expected:
        raise ValueError(f"{name} arguments changed: {parameters}")
    arguments = ", ".join(f"{key}: {key}" for key in parameters)
    wrapper = signature + f"""
    return combineLatest(visualGramServer_{name}({arguments}), VisualGramLocalAppearance.shared.ratingChanges(accountId: context.account.peerId, peerId: peerId))
    |> map {{ serverData, _ in
        return visualGramProfileData(serverData, accountId: context.account.peerId, peerId: peerId)
    }}
}}

"""
    private_signature = signature.replace("public func " + name, "private func visualGramServer_" + name, 1)
    replace(path, signature, wrapper + private_signature)


def apply_profile_data(root, project):
    data = root / "submodules/TelegramUI/Components/PeerInfo/PeerInfoData/Sources/PeerInfoData.swift"
    for property_name in ("starsState: StarsContext.State?", "tonState: StarsContext.State?", "walletBalance: Int64?"):
        replace(data, "    public let " + property_name + "\n", "    public var " + property_name + "\n",
                expected=2 if property_name.startswith("walletBalance") else 1)
    wrap_source(data, "peerInfoScreenData")
    wrap_source(data, "peerInfoScreenSettingsData")
    # Legacy groups have no verification field on CachedGroupData.
    replace(data, "    public let serverPeer: EnginePeer?\n",
            "    public let serverPeer: EnginePeer?\n    public var visualGramVerification: PeerVerification?\n")
    with data.open("a", encoding="utf-8", newline="\n") as output:
        output.write('''
// Presentation-only copies: cached/server peer records are never written back.
private func visualGramProfileData(_ serverData: PeerInfoScreenData, accountId: EnginePeer.Id, peerId: EnginePeer.Id) -> PeerInfoScreenData {
    let data = serverData.visualGramCopy()
    data.forceIsContact = serverData.forceIsContact
    let store = VisualGramLocalAppearance.shared
    let appearance = store.appearance(accountId: accountId, targetPeerId: peerId)
    data.peer = store.displayPeer(data.serverPeer, accountId: accountId)
    if let cached = data.cachedData as? CachedChannelData,
       let boosts = store.visualChannel(accountId: accountId, sourcePeerId: peerId)?.boosts {
        data.cachedData = cached.withUpdatedAppliedBoosts(boosts)
    }
    guard appearance.enabled else { return data }
    let verification = appearance.displayVerification(for: data.serverPeer)
    data.visualGramVerification = verification
    if let verification, let cached = data.cachedData as? CachedChannelData {
        data.cachedData = cached.withUpdatedVerification(verification)
    }
    if let verification, let cached = data.cachedData as? CachedUserData {
        data.cachedData = cached.withUpdatedVerification(verification)
    }
    if let plan = appearance.ratingPlan, let cached = data.cachedData as? CachedUserData {
        let now = Int64(Date().timeIntervalSince1970)
        data.cachedData = cached.withUpdatedStarRating(plan.current(at: now)).withUpdatedPendingStarRating(plan.upcoming(at: now))
    }
    if var cached = data.cachedData as? CachedUserData {
        if appearance.overridesBusinessHours == true { cached = cached.withUpdatedBusinessHours(appearance.businessHours) }
        if appearance.overridesBusinessLocation == true { cached = cached.withUpdatedBusinessLocation(appearance.businessLocation) }
        cached = cached.withUpdatedWalletCard(store.displayWalletCard(accountId: accountId, peerId: peerId, server: cached.walletCard))
        data.cachedData = cached
    }
    let owned = appearance.gifts.filter { gift in
        gift.direction == .received && gift.isHistoryOnly != true && (peerId == accountId || gift.savedToProfile != false)
    }
    if !owned.isEmpty {
        if let cached = data.cachedData as? CachedUserData {
            let serverCount = max(0, cached.starGiftsCount ?? 0)
            data.cachedData = cached.withUpdatedStarGiftsCount(Int32(clamping: Int64(serverCount) + Int64(owned.count)))
        }
        if data.profileGiftsContext != nil && data.profileGiftsCollectionsContext != nil && !data.availablePanes.contains(.gifts) {
            data.availablePanes.append(.gifts)
        }
    }
    if peerId == accountId {
        data.starsState = store.profileStarsState(data.starsState, accountId: accountId, ton: false)
        data.tonState = store.profileStarsState(data.tonState, accountId: accountId, ton: true)
        if let balance = store.localGramBalance(accountId: accountId) { data.walletBalance = balance }
    }
    return data
}
''')
    core = root / "submodules/TelegramCore/Sources/VisualGramProfilePresentation.swift"
    core.write_text(r'''import Foundation

public extension VisualGramAppearance {
    var visualGramVerificationOrganization: String? {
        guard let template = self.verification else { return nil }
        switch self.verificationSource?.lowercased() {
        case "hold": return "Hold"
        case "starsov", "major": return "Major"
        default:
            // Before verificationSource was stored, Major was the default.
            return template.description.localizedCaseInsensitiveContains("hold") ? "Hold" : "Major"
        }
    }

    // The saved template describes the source bot, not the peer being viewed.
    func displayVerification(for peer: EnginePeer?) -> PeerVerification? {
        guard self.enabled, let template = self.verification, let organization = self.visualGramVerificationOrganization,
              let peer, !peer.isScam, !peer.isFake else { return nil }
        let prefix: String
        switch peer {
        case let .user(user):
            prefix = user.botInfo == nil ? "Аккаунт верифицирован" : "Бот верифицирован"
        case let .channel(channel):
            if case .broadcast = channel.info, !peer.isMonoForum {
                prefix = "Канал верифицирован"
            } else {
                prefix = "Группа верифицирована"
            }
        case .legacyGroup:
            prefix = "Группа верифицирована"
        default:
            return nil
        }
        return PeerVerification(botId: template.botId, iconFileId: template.iconFileId,
            description: "\(prefix) организацией «\(organization)».", descriptionEntities: [])
    }
}

public extension VisualGramLocalAppearance {
    func profileStarsState(_ server: StarsContext.State?, accountId: EnginePeer.Id, ton: Bool) -> StarsContext.State? {
        let appearance = self.appearance(accountId: accountId)
        guard appearance.enabled, let balance = ton ? appearance.grams : appearance.stars else { return server }
        var state = server ?? StarsContext.State(flags: [], balance: .zero, subscriptions: [], canLoadMoreSubscriptions: false, transactions: [], canLoadMoreTransactions: false, isLoading: false)
        state.balance = StarsAmount(value: balance, nanos: 0)
        state.flags.remove(.isPendingBalance)
        return state
    }
}
''', encoding="utf-8", newline="\n")
    # This same function feeds Settings v2. Keep wallet facts and labels consistent.
    rows = root / "submodules/TelegramUI/Components/PeerInfo/ProfileScreen/Sources/Settings/SettingsRowViews.swift"
    replace(rows, "if showsBalance, let balance = data.globalSettings?.walletBalance {",
            "if showsBalance, let balance = VisualGramLocalAppearance.shared.localGramBalance(accountId: context.account.peerId) ?? data.globalSettings?.walletBalance {")
    replace(rows, "        f.walletBalanceNano = settings.walletBalance\n",
            "        f.walletBalanceNano = VisualGramLocalAppearance.shared.localGramBalance(accountId: context.account.peerId) ?? settings.walletBalance\n")
    adapter = rows.parent.parent / "ProfileSnapshotAdapter.swift"
    group = adapter.with_name("ProfileGroupSnapshotAdapter.swift")
    replace(group, "        self.hasVerification = hasVerification\n",
            "        self.hasVerification = data.visualGramVerification != nil || hasVerification\n")
    replace(group, "        self.verificationIconFileId = badges.verificationIconFileId\n",
            "        self.verificationIconFileId = data.visualGramVerification?.iconFileId ?? badges.verificationIconFileId\n")
    component = adapter.with_name("ProfileScreenComponent.swift")
    replace(component, "let verification = ProfileScreenComponent.peerVerification(component.data?.cachedData) {",
            "let verification = component.data?.visualGramVerification ?? ProfileScreenComponent.peerVerification(component.data?.cachedData) {")
    items = data.parents[2] / "PeerInfoScreen/Sources/PeerInfoProfileItems.swift"
    group_anchor = "    } else if case let .legacyGroup(group) = data.peer {\n        if let cachedData = data.cachedData as? CachedGroupData {"
    replace(items, group_anchor, group_anchor.replace("        if let cachedData", """        if let verification = data.visualGramVerification {
            let prefix = NSMutableAttributedString(string: "  ")
            prefix.addAttribute(ChatTextInputAttributes.customEmoji, value: ChatTextInputTextCustomEmojiAttribute(interactivelySelectedFromPackId: nil, fileId: verification.iconFileId, file: nil), range: NSMakeRange(0, 1))
            items[currentPeerInfoSection]!.append(PeerInfoScreenCommentItem(id: 800, text: verification.description, entities: [], attributedPrefix: prefix, useAccentLinkColor: false, linkAction: { _ in }))
        }
        if let cachedData"""))
    apply_chat_verification(root / "submodules/TelegramUI/Sources")
    replace(adapter, "        self.walletBalanceNano = cachedUserData?.walletCard?.balance\n", '''        let localWallet = VisualGramLocalAppearance.shared.appearance(accountId: context.account.peerId, targetPeerId: user.id)
        self.walletBalanceNano = localWallet.enabled && localWallet.hideProfileGramCard == true ? nil : ((localWallet.enabled ? localWallet.grams : nil) ?? cachedUserData?.walletCard?.balance)
''')
