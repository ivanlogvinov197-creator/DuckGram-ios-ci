"""Check installed onboarding, persistent completion and analytics opt-out wiring."""
from pathlib import Path
import sys

def verify(root):
    from test_native_updates import verify as verify_updates
    root=Path(root)
    verify_updates(root)
    source=(root/'submodules/TelegramUI/Sources/TelegramRootController.swift').read_text(encoding='utf-8')
    helper = source[source.index('private final class DuckGramMenuTutorial: UIView'):]
    for token in [
        'guard !UserDefaults.standard.bool(forKey: Self.duckGramMenuTipSeenKey)',
        'CACurrentMediaTime() + 3.0', 'guide.readyAt - CACurrentMediaTime()',
        'self.accessibilityViewIsModal = true', 'UIAccessibility.isVoiceOverRunning',
        'UIAccessibility.isSwitchControlRunning', 'UIAccessibility.isReduceMotionEnabled',
        'frameForControllerTab(controller: chats)', 'self.target.frame = focus',
        'self.shade.fillRule = .evenOdd', 'self.tabFrame?()', '3 раза подряд',
        '@litlduck', 'self?.chatListController?.tabBarItemTapAction?()', 'guide?.showProgress(progress)',
        'self.visualGramChatsTaps.expire(lastTap: now)', 'guard complete else',
        'self?.presentDuckGramMenuTip()', 'self.pushViewController(menu)',
    ]:
        if token not in helper: raise AssertionError('Missing onboarding contract: '+token)
    for token in ['DuckGram.welcome.v2', 'dismissOnOutsideTap', 'TooltipScreen(', 'displayDuration:', 'dismissWelcome']:
        if token in helper: raise AssertionError('Tutorial can be bypassed: '+token)
    if 'DuckGram.didShowWelcome.v1' in source or source.count('guard !UserDefaults.standard.bool(forKey: Self.duckGramMenuTipSeenKey)') != 2:
        raise AssertionError('The old welcome flag must not suppress the new tutorial on upgrade or retry')
    for token in ['private static let duckGramMenuTipSeenKey = "DuckGram.didShowWelcome.v2"', 'combineLatest(self.viewControllersSignal,',
                  'return self.duckGramChatsTapped()', 'self.duckGramMenuTip != nil ||']:
        if token not in source: raise AssertionError('Missing tutorial lifecycle hook: '+token)
    completed = 'UserDefaults.standard.set(true, forKey: Self.duckGramMenuTipSeenKey)'
    if source.count(completed) != 1: raise AssertionError('Tutorial must have a single completion path')
    after_open = helper.split('visualGramAppearanceController(context: self.context, onOpen: {',1)[1].split('})',1)[0]
    if completed not in after_open or 'removeFromSuperview()' not in after_open:
        raise AssertionError('Only opening the real menu can complete the tutorial')
    menu = (root/'submodules/TelegramUI/Components/PeerInfo/PeerInfoScreen/Sources/VisualGramAppearanceController.swift').read_text(encoding='utf-8')
    if 'onOpen: onOpen)' not in menu or 'controller.didAppear = { firstTime in' not in menu or 'if firstTime { onOpen() }' not in menu:
        raise AssertionError('Completion must wait until the menu actually appears')
    native=(Path(__file__).resolve().parents[1]/'native/VisualGramAppearanceController.swift').read_text(encoding='utf-8')
    if 'Аналитика использования' in native or 'VisualGramCloudSync.shared.record' in native:
        raise AssertionError('Usage analytics must be removed')
    if 'add(9917, 97, "Синхронизация"' not in native or 'if !paidAccess {' not in native:
        raise AssertionError('Missing sync toggle or paid access menu gate')
    if 'Синхронизация и восстановление' in native:
        raise AssertionError('Use the short synchronization title consistently')
    activation_entry='if activeSection == -1 || !hasAccess { add(1000,'
    if activation_entry not in native:
        raise AssertionError('Activation must remain accessible to paid users')
    activation=native[native.index('    func openActivation() {'):native.index('    func form(')]
    if activation.count('if !activation.isPaidAccess {')!=2:
        raise AssertionError('Paid activation dialog must hide code-entry and trial acquisition prompts')
    if 'VisualGramCloudIdentity.localPeerId(accountId: raw)' not in native:
        raise AssertionError('Numeric profile selection must convert real Telegram IDs to local PeerId')
    for bot in ['@duckkgrambot','@duckgrampaybot']:
        if bot not in native:raise AssertionError('Missing official bot '+bot)
    print('PASS: interactive onboarding, minimum visibility, permanent menu completion and sync/paid access routing')

if __name__=='__main__':verify(sys.argv[1])
