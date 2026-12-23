"""Connect local channel settings to native broadcast-channel profile surfaces."""

from prepare_native import replace


def apply_channel_settings(root):
    sources = root / "submodules/TelegramUI/Components/PeerInfo/PeerInfoScreen/Sources"
    data = root / "submodules/TelegramUI/Components/PeerInfo/PeerInfoData/Sources/PeerInfoData.swift"
    replace(
        data,
        """        case .channel:
            let status = context.account.viewTracker.peerView(peerId, updateData: false)
            |> map { peerView -> PeerInfoStatusData? in
                guard let _ = peerView.peers[peerId] as? TelegramChannel else {
                    return PeerInfoStatusData(text: strings.Channel_Status, isActivity: false, key: nil)
                }
""",
        """        case .channel:
            let status = combineLatest(
                context.account.viewTracker.peerView(peerId, updateData: false),
                VisualGramLocalAppearance.shared.changes
            )
            |> map { peerView, _ -> PeerInfoStatusData? in
                guard let channel = peerView.peers[peerId] as? TelegramChannel else {
                    return PeerInfoStatusData(text: strings.Channel_Status, isActivity: false, key: nil)
                }
                if case .broadcast = channel.info,
                   let count = VisualGramLocalAppearance.shared.visualChannel(accountId: context.account.peerId, sourcePeerId: peerId)?.subscriberCountOverride {
                    return PeerInfoStatusData(text: strings.Conversation_StatusSubscribers(count), isActivity: false, key: nil)
                }
""",
    )

    replace(data, """            return context.engine.data.subscribe(
                TelegramEngine.EngineData.Item.Peer.PersonalChannel(id: peerId)
            )
""", """            let nativeChannel = context.engine.data.subscribe(
                TelegramEngine.EngineData.Item.Peer.PersonalChannel(id: peerId)
            )
            return combineLatest(nativeChannel, VisualGramLocalAppearance.shared.changes)
            |> map { original, _ in
                guard let selected = VisualGramLocalAppearance.shared.profileChannel(accountId: context.account.peerId, targetPeerId: peerId) else {
                    return original
                }
                let count = VisualGramLocalAppearance.shared.visualChannel(accountId: context.account.peerId, sourcePeerId: selected)?.subscriberCountOverride
                return .known(TelegramPersonalChannel(peerId: selected, subscriberCount: count, topMessageId: nil))
            }
""")
    replace(data, """                if let participantCount {
                    mappedParticipantCount = participantCount
""", """                if let override = VisualGramLocalAppearance.shared.visualChannel(accountId: context.account.peerId, sourcePeerId: channelPeer.id)?.subscriberCountOverride {
                    mappedParticipantCount = Int(override)
                } else if let participantCount {
                    mappedParticipantCount = participantCount
""")

    # A channel selected on another device may have no local Postbox record yet.
    replace(data, """        return context.engine.data.subscribe(
            TelegramEngine.EngineData.Item.Peer.RenderedPeer(id: personalChannelValue.peerId),
            TelegramEngine.EngineData.Item.Peer.ParticipantCount(id: personalChannelValue.peerId)
        )
""", """        let channelId = personalChannelValue.peerId
        return context.engine.data.get(TelegramEngine.EngineData.Item.Peer.Peer(id: channelId))
        |> mapToSignal { cached -> Signal<EnginePeer?, NoError> in
            guard cached == nil, VisualGramLocalAppearance.shared.profileChannel(accountId: context.account.peerId, targetPeerId: peerId) == channelId else {
                return .single(cached)
            }
            return context.engine.peers.findChannelById(channelId: channelId.id._internalGetInt64Value())
            |> timeout(10.0, queue: .mainQueue(), alternate: .single(nil))
        }
        |> mapToSignal { _ in
            context.engine.data.subscribe(
                TelegramEngine.EngineData.Item.Peer.RenderedPeer(id: channelId),
                TelegramEngine.EngineData.Item.Peer.ParticipantCount(id: channelId)
            )
        }
""")
    peer_info = root / "submodules/TelegramUI/Components/PeerInfo"
    replace(sources / "ListItems/PeerInfoScreenMemberItem.swift", "peer: item.member.peer, height: itemHeight",
            "peer: VisualGramLocalAppearance.shared.displayPeer(item.member.peer, accountId: item.context.accountPeerId) ?? item.member.peer, height: itemHeight")
    replace(peer_info / "ProfileScreen/Sources/ProfileMemberRowContent.swift", "peer: state.member.peer, height: height",
            "peer: VisualGramLocalAppearance.shared.displayPeer(state.member.peer, accountId: state.context.account.peerId) ?? state.member.peer, height: height", expected=2)
    replace(peer_info / "PeerInfoPanes/Sources/Panes/PeerInfoMembersPane.swift",
            "peer: .peer(peer: member.peer, chatPeer: member.peer),",
            "peer: .peer(peer: VisualGramLocalAppearance.shared.displayPeer(member.peer, accountId: context.account.peerId) ?? member.peer, chatPeer: member.peer),")

    snapshot = peer_info / "ProfileScreen/Sources/ProfileChannelSnapshotAdapter.swift"
    replace(snapshot, "        let channelSnapshot = ProfileChannelSnapshot(", """        let metrics = VisualGramLocalAppearance.shared.visualChannel(accountId: context.account.peerId, sourcePeerId: channel.id)
        var profileStatus = [data.status?.text ?? ""]
        if let boosts = metrics?.boosts { profileStatus.append("Бусты " + String(boosts)) }
        if let level = metrics?.level { profileStatus.append("Уровень " + String(level)) }
        let channelSnapshot = ProfileChannelSnapshot(""")
    replace(snapshot, 'statusText: data.status?.text ?? "",', 'statusText: profileStatus.filter { !$0.isEmpty }.joined(separator: " · "),')
    replace(snapshot, "            memberCount: cachedData?.participantsSummary.memberCount.map(Int.init),",
            "            memberCount: (metrics?.subscriberCountOverride ?? cachedData?.participantsSummary.memberCount).map(Int.init),")
