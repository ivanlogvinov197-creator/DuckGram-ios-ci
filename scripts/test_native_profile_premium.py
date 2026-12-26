"""Exercise the actual Premium profile routes and draft persistence without Telegram."""
from pathlib import Path
import argparse
import shutil
import subprocess
import tempfile

PROJECT = Path(__file__).resolve().parent.parent


def source():
    native = (PROJECT / 'native/VisualGramProfilePremium.swift').read_text(encoding='utf-8')
    # The list renderer and reactive signal need Postbox. Their callers are
    # checked against the generated native source in validate_routes.
    draft = native[native.index("public struct VisualGramBusinessDrafts"):native.index("    public func list(accountId:")] + "}\n"
    persistence = native[native.index("public extension VisualGramLocalAppearance"):native.index("    func visualShortcutSignal(")] + "}\n"
    return r"""
import Foundation

public enum EnginePeer {
    public typealias Id = Int64
}
extension Int64 { func toInt64() -> Int64 { self } }

public typealias TelegramBusinessIntro = String
public typealias TelegramBusinessGreetingMessage = AutomaticMessage
public typealias TelegramBusinessAwayMessage = AutomaticMessage
public typealias TelegramAccountConnectedBot = Int64
public typealias TelegramDisallowedGifts = Int32
public struct AutomaticMessage: Codable, Equatable { public let shortcutId: Int32 }
public enum TelegramBusinessChatLinks { public typealias Link = String }
public enum SelectivePrivacySettings: Equatable {
    case enableEveryone(disableFor: [Int64: String])
    case enableContacts(enableFor: [Int64: String], disableFor: [Int64: String], enableForPremium: Bool, enableForBots: Bool)
    case disableEveryone(enableFor: [Int64: String], enableForCloseFriends: Bool, enableForPremium: Bool, enableForBots: Bool)
}
public struct StarsAmount: Equatable { let value: Int64 }
public enum GlobalPrivacySettings {
    public enum NonContactChatsPrivacy: Equatable {
        case everybody
        case requirePremium
        case paidMessages(StarsAmount)
    }
}
public struct VisualGramAppearance: Equatable {
    var enabled = false
    var premium = false
    var premiumBusinessData: Data?
    var peerOverrides: Bool?
    var demoMessageStars: Int64?
    var profileColor: Int32?
}
public final class VisualGramLocalAppearance {
    var values: [String: VisualGramAppearance] = [:]
    var canWrite = true
    func appearance(accountId: Int64) -> VisualGramAppearance {
        return self.values[String(accountId)] ?? VisualGramAppearance()
    }
    func hasVisualPremium(accountId: Int64) -> Bool {
        let profile = self.appearance(accountId: accountId)
        return profile.enabled && profile.premium
    }
    func updateValues(recordOperations: Bool, _ edit: (inout [String: VisualGramAppearance]) -> Void) -> Bool {
        precondition(!recordOperations)
        var copy = self.values
        edit(&copy)
        guard self.canWrite else { return false }
        self.values = copy
        return true
    }
}
""" + draft + persistence + r"""
let store = VisualGramLocalAppearance()
let first: Int64 = 950
let second: Int64 = 951
store.values[String(first)] = VisualGramAppearance(enabled: true, premium: true)
store.values[String(second)] = VisualGramAppearance(enabled: true, premium: false)
assert(store.visualPremiumTarget(accountId: first, realPremium: false) == first)
assert(store.visualPremiumTarget(accountId: first, realPremium: true) == nil)
assert(store.visualPremiumTarget(accountId: second, realPremium: false) == nil)
assert(store.saveVisualProfile(target: first, requiresPremium: true) { $0.profileColor = 12 })
assert(!store.saveVisualProfile(target: second, requiresPremium: true) { $0.profileColor = 12 })
assert(store.appearance(accountId: second).profileColor == nil)
assert(store.saveBusinessDrafts(accountId: first) { draft in
    draft.intro = "Привет"
    draft.bot = 333
    draft.saveReply(shortcut: "hello", text: "Text")
    draft.saveReply(shortcut: "HELLO", text: "Updated")
    draft.saveReply(shortcut: "away", text: "Out")
    draft.saveReply(shortcut: "test", text: "")
    draft.links = ["local"]
    assert(draft.replies.count == 2)
    let hello = draft.replies[0]
    let away = draft.replies[1]
    assert(hello.id < 0 && away.id < 0 && hello.id != away.id)
    assert(hello.text == "Updated")
    draft.greeting = AutomaticMessage(shortcutId: hello.id)
    draft.away = AutomaticMessage(shortcutId: away.id)
    draft.reorderReplies(ids: [away.id, hello.id])
    assert(draft.replies.first?.id == away.id)
    draft.deleteReplies(ids: [hello.id])
    assert(draft.greeting == nil && draft.away != nil)
    draft.archiveIncoming = true
    draft.voiceRule = .init(.enableContacts(enableFor: [10: "never store names"], disableFor: [32: "never store names"], enableForPremium: true, enableForBots: false))
    draft.giftRule = .init(.disableEveryone(enableFor: [:], enableForCloseFriends: true, enableForPremium: false, enableForBots: true))
    draft.giftRestrictions = 3
    draft.hideReadTime = true
})
let restored = store.businessDrafts(accountId: first)
assert(restored.replies.count == 1 && restored.away?.shortcutId == restored.replies[0].id)
assert(restored.voiceRule?.allowed == [10] && restored.voiceRule?.denied == [32])
assert(restored.voiceRule?.setting == .enableContacts(enableFor: [:], disableFor: [:], enableForPremium: true, enableForBots: false))
assert(restored.giftRule?.setting == .disableEveryone(enableFor: [:], enableForCloseFriends: true, enableForPremium: false, enableForBots: true))
assert(!String(decoding: store.appearance(accountId: first).premiumBusinessData!, as: UTF8.self).contains("never store names"))
assert(restored.bot == 333 && restored.links == ["local"] && restored.archiveIncoming == true)
assert(restored.intro == "Привет" && store.appearance(accountId: first).profileColor == 12)
assert(store.businessDrafts(accountId: second) == VisualGramBusinessDrafts())
assert(store.saveVisualIncoming(accountId: first, value: .paidMessages(StarsAmount(value: 1000))))
assert(store.appearance(accountId: first).demoMessageStars == 1000)
assert(store.saveVisualIncoming(accountId: first, value: .requirePremium))
assert(store.appearance(accountId: first).demoMessageStars == nil && store.businessDrafts(accountId: first).requirePremium == true)
assert(store.saveVisualIncoming(accountId: first, value: .everybody))
assert(store.businessDrafts(accountId: first).requirePremium == false)
store.canWrite = false
let before = store.values
assert(!store.saveVisualIncoming(accountId: first, value: .paidMessages(StarsAmount(value: 25))))
assert(!store.saveBusinessDrafts(accountId: first) { $0.intro = "No" })
assert(store.values == before)
store.canWrite = true
store.values[String(first)]?.premium = false
assert(!store.saveVisualProfile(target: first, requiresPremium: true) { $0.profileColor = nil })
assert(!store.saveBusinessDrafts(accountId: first) { $0.replies = [] })
assert(store.businessDrafts(accountId: first) == VisualGramBusinessDrafts())
store.values[String(first)]?.premium = true
assert(store.businessDrafts(accountId: first).replies == restored.replies)
store.values[String(first)]?.premiumBusinessData = Data([0])
assert(!store.saveVisualIncoming(accountId: first, value: .paidMessages(StarsAmount(value: 15))))
assert(store.appearance(accountId: first).premiumBusinessData == Data([0]))
assert(store.appearance(accountId: first).demoMessageStars == nil)
print("Visual profile, Business drafts, private rules, paid-message transitions and write failure checks passed")
"""


def validate_routes(root):
    modules = root / "submodules"
    ui = modules / "TelegramUI"
    components = ui / "Components"
    settings = components / "Settings"
    privacy = modules / "SettingsUI/Sources/Privacy and Security"

    def read(path):
        return path.read_text(encoding="utf-8")

    color = read(settings / "PeerNameColorScreen/Sources/UserApperanceScreen.swift")
    assert color.index("let saved = VisualGramLocalAppearance.shared.saveVisualProfile") < color.index("self.commitBuy()")
    assert "self.visualGramTarget = visualGramTarget ?? VisualGramLocalAppearance.shared.visualPremiumTarget" in color
    assert "guard saved else" in color
    picker = read(components / "EmojiStatusSelectionComponent/Sources/EmojiStatusSelectionComponent.swift")
    assert picker.count("if self.visualStatus {") == 2
    assert "self.visualStatus = VisualGramLocalAppearance.shared.hasVisualPremium(accountId: context.account.peerId)" in picker
    assert "if (!self.context.isPremium || count < 3), !self.visualStatus" in picker
    quick = read(ui / "Sources/ChatControllerOpenAttachmentMenu.swift")
    assert quick.index("if shortcutId < 0 {") < quick.index(".sendShortcut(shortcutId)")
    assert "current.replacingFlatRange" in quick
    for name in ("QuickReplySetupScreen", "AutomaticBusinessMessageSetupScreen", "BusinessLinksSetupScreen"):
        screen = read(settings / "AutomaticBusinessMessageSetupScreen/Sources" / (name + ".swift"))
        assert "visualBusiness: visualBusiness" in screen and "component.visualBusiness" in screen
    incoming = read(privacy / "IncomingMessagePrivacyScreen.swift")
    assert incoming.index("return store.saveVisualIncoming") < incoming.index("update(updatedValue)")
    selective = read(privacy / "SelectivePrivacySettingsController.swift")
    assert selective.index("if visualPrivacy, kind == .voiceMessages || kind == .giftsAutoSave") < selective.index("let updateSettingsSignal = context.engine.privacy")
    assert "if !visualPrivacy, let _ = arguments.updateHideReadTime" in selective
    print("Generated native Premium profile routes passed")


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("root", nargs="?", type=Path)
    args = parser.parse_args()
    if args.root:
        validate_routes(args.root)
    with tempfile.TemporaryDirectory() as tmp:
        swift = Path(tmp) / 'VisualProfilePremiumTests.swift'
        swift.write_text(source(), encoding='utf-8')
        exe = swift.with_suffix('')
        compiler = ["xcrun", "swiftc"] if shutil.which("xcrun") else ["swiftc"]
        subprocess.run([*compiler, "-swift-version", "5", "-warnings-as-errors", str(swift), "-o", str(exe)], check=True)
        subprocess.run([str(exe)], check=True)
