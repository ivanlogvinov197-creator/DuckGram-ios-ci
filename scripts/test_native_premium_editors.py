"""Run against the prepared Telegram 13.5 tree, without an iOS build."""

import argparse
from pathlib import Path
import shutil
import subprocess
import tempfile

import apply_native_premium_editors as patch


def section(text, start, end):
    i = text.index(start)
    return text[i:text.index(end, i)]


def validate(root):
    def read(name):
        return (root / "submodules" / name).read_text(encoding="utf-8")

    avatar = read(patch.AVATAR)
    preview = section(avatar, "if useStillPhoto {", "if entity.isAnimated {")
    assert "controller.imageCompletion(combinedImage" in preview
    assert "UIAlertAction" in preview and "videoCompletion" not in preview
    assert "UploadPeerPhotoMarkup" not in preview
    qr = read(patch.QR + "QrStudioScreen.swift")
    push = section(qr, "private func pushShareThemeIfNeeded()", "context.engine.peers.setShareTheme(")
    assert "!settings.customFileIds.isEmpty" in push
    assert "settings.serverLook(hasPremium: context.isPremium)" in push

    for name, count in patch.QUALITY.items():
        source = read(name)
        assert source.count("return setting && (isPremium || VisualGramLocalAppearance") == count
    story = read(patch.STORIES + "StoryItemSetContainerComponent.swift")
    protected = section(story, "else if !component.slice.item.storyItem.isForwardingDisabled {", "self.presentSaveUpgradeScreen()")
    assert "VisualGramLocalAppearance.shared.hasVisualPremium" in protected
    assert "if accountUser.isPremium {\n                                self.sendMessageContext.requestStealthMode" in story
    assert "!message.isCopyProtected() && !message.containsSecretMedia && !item.peerIsCopyProtected && message.paidContent == nil" in read(patch.VIDEO)
    media = read(patch.EDITOR + "MediaEditorStoryCompletion.swift")
    assert media.count("self.duckGramStoryArea(entity, existing: mediaAreas)") == 3
    assert media.count("self.duckGramStoryCaption(") == 3
    assert media.count("self.duckGramIncludeSticker(file.media)") == 4
    assert "options: self.state.privacy" in media
    effect = read(patch.EFFECTS)
    assert effect.count("self.sendableMessageEffect.flatMap") == 7
    assert "self.selectedMessageEffect.flatMap" not in effect
    assert "isSendEnabled && !isSendRichFormattingLocked" in read(patch.RICH)
    assert "self?.complete(withoutFormatting: true)" in read(patch.RICH)
    assert "if isLocked {\n            self.menu = []" in read(patch.PEEK)
    assert "item: .pack(fileReference.media), menu: []" in read(patch.CHAT + "ChatController.swift")
    assert "!strongSelf.context.isPremium" in read(patch.WALLPAPER + "WallpaperGalleryController.swift")
    assert "forBoth && (strongSelf.context.isPremium || !" in read(patch.ACCENT)
    assert "if duckGramCanTranslateOnDevice(context)" in read(patch.TRANSLATION)
    translations = read(patch.TEXT)
    local = section(translations, "private func duckGramTranslationParts", "func _internal_translateRichMessages(")
    assert "service.translate(texts: inputs" in local
    assert "duckGramTranslationParts(original) == source" in local
    assert ".network" not in local and "Api.functions" not in local
    speech = read(patch.DICTATION)
    assert "DictationDeviceCapability.supportsTinyASR" in speech
    assert "context.getAppConfigValue(ChatInputDictationModels.killswitchKey) == nil" in speech

    # Compile the actual Swift filtering methods, with small substitutes for
    # Telegram's media types. No mock client talks to Telegram or the network.
    return """
import Foundation
struct TelegramMediaFile { let isPremiumSticker: Bool; let isPremiumEmoji: Bool }
enum MediaArea: Equatable { case link, reaction(Int, Kind, Int), location
    enum Kind: Equatable { case custom(Int), builtin(String) }
}
struct CodableDrawingEntity { let mediaArea: MediaArea? }
struct Limits { let maxStoriesSuggestedReactions: Int32 = 1 }
struct Context { var userLimits = Limits(); var isPremium = false }
func convertMarkdownToAttributes(_ s: NSAttributedString) -> NSAttributedString { s }
enum AvailableMessageEffects {
    struct MessageEffect { var isPremium: Bool }
}
struct Component { let context: Context }
struct Subject {
    var context = Context()
    var duckGramVisualStory = true
    var component: Component? = Component(context: Context())
    var selectedMessageEffect: AvailableMessageEffects.MessageEffect?
""" + section(media, "    private func duckGramStoryArea", "    func requestStoryCompletion").replace("private func", "func") + section(effect, "        private var sendableMessageEffect", "        private var standaloneReactionAnimation").replace("private var", "var") + """
}
struct Message { var attributes: [Any] = []; var media: [Any] = []; var text = "" }
struct TelegramMediaPoll {
    struct Item { let text: String }
    struct Results { let solution: Item? }
    let text: String
    let options: [Item]
    let results: Results
}
struct RichTextMessageAttribute {}
struct AudioTranscriptionMessageAttribute { let isPending: Bool; let text: String }
""" + section(local, "private func duckGramTranslationParts", "public extension TelegramEngine.Messages") + read(patch.C + "Chat/ChatInputDictationEngine/Sources/SpeechToTextGate.swift") + """
var editor = Subject()
let link = CodableDrawingEntity(mediaArea: .link)
let custom = CodableDrawingEntity(mediaArea: .reaction(0, .custom(4), 0))
let ordinary = CodableDrawingEntity(mediaArea: .reaction(0, .builtin("A"), 0))
precondition(editor.duckGramStoryArea(link, existing: []) == nil)
precondition(editor.duckGramStoryArea(custom, existing: []) == nil)
precondition(editor.duckGramStoryArea(ordinary, existing: []) == ordinary.mediaArea)
precondition(editor.duckGramStoryArea(ordinary, existing: [ordinary.mediaArea!]) == nil)
precondition(editor.duckGramStoryArea(CodableDrawingEntity(mediaArea: .location), existing: []) == .location)
precondition(!editor.duckGramIncludeSticker(TelegramMediaFile(isPremiumSticker: true, isPremiumEmoji: false)))
precondition(!editor.duckGramIncludeSticker(TelegramMediaFile(isPremiumSticker: false, isPremiumEmoji: true)))
precondition(editor.duckGramIncludeSticker(TelegramMediaFile(isPremiumSticker: false, isPremiumEmoji: false)))
let caption = NSAttributedString(string: "text", attributes: [NSAttributedString.Key("mock"): "attribute"])
let fallback = editor.duckGramStoryCaption(caption)
precondition(fallback.string == caption.string && fallback.attributes(at: 0, effectiveRange: nil).isEmpty)
editor.duckGramVisualStory = false
precondition(editor.duckGramStoryArea(link, existing: []) == .link)
precondition(editor.duckGramStoryArea(custom, existing: []) == custom.mediaArea)
precondition(editor.duckGramStoryCaption(caption) == caption)
editor.selectedMessageEffect = .init(isPremium: false)
precondition(editor.sendableMessageEffect != nil)
editor.selectedMessageEffect = .init(isPremium: true)
precondition(editor.sendableMessageEffect == nil)
editor.component = Component(context: Context(isPremium: true))
precondition(editor.sendableMessageEffect != nil)
let poll = TelegramMediaPoll(text: "q", options: [.init(text: "a"), .init(text: "b")], results: .init(solution: .init(text: "s")))
precondition(duckGramTranslationParts(Message(media: [poll])) == ["q", "a", "b", "s"])
precondition(duckGramTranslationParts(Message(text: "hello")) == ["hello"])
precondition(duckGramTranslationParts(Message(attributes: [AudioTranscriptionMessageAttribute(isPending: false, text: "voice")])) == ["voice"])
precondition(duckGramTranslationParts(Message(attributes: [AudioTranscriptionMessageAttribute(isPending: true, text: "pending")])).isEmpty)
precondition(duckGramTranslationParts(Message(attributes: [RichTextMessageAttribute()], text: "rich")).isEmpty)
precondition(!SpeechToTextGate(appConfigValue: "disabled").allows(isPremium: true))
precondition(!SpeechToTextGate(appConfigValue: "unknown").allows(isPremium: true))
precondition(SpeechToTextGate(appConfigValue: "premium").allows(isPremium: true))
precondition(!SpeechToTextGate(appConfigValue: "premium").allows(isPremium: false))
print("Premium editor policies passed")
"""


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("root", type=Path)
    parser.add_argument("--emit", type=Path)
    args = parser.parse_args()
    code = validate(args.root)
    if args.emit:
        args.emit.write_text(code, encoding="utf-8", newline="\n")
    else:
        with tempfile.TemporaryDirectory() as directory:
            source = Path(directory) / "main.swift"
            source.write_text(code, encoding="utf-8")
            binary = Path(directory) / "premium-editor-tests"
            compiler = ["swiftc"] if shutil.which("swiftc") else ["xcrun", "swiftc"]
            subprocess.run([*compiler, str(source), "-o", str(binary)], check=True)
            subprocess.run([str(binary)], check=True)
