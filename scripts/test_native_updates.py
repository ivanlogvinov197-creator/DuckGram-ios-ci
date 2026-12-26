"""Exercise the production update policy and the generated Telegram integration."""
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[1]

CASES = r'''
let token = String(repeating: "ab", count: 32)
let root = "https://pay.duckgram.shop/ios-releases/" + token + "/"
let bundle: [String: Any] = ["CFBundleVersion": "1140", "CFBundleIdentifier": "org.example.ios"]
let os = OperatingSystemVersion(majorVersion: 16, minorVersion: 7, patchVersion: 2)
let regular = DuckGramInstalledVersion(info: bundle, os: os)!
assert(regular.build == 1140 && regular.body.count == 4 && regular.body["installation_id"] == nil)
assert(regular.body["os_major"] as? Int == 16 && regular.body["os_minor"] as? Int == 7)
var signed = bundle
signed["DuckGramInstallToken"] = token
assert(DuckGramInstalledVersion(info: signed, os: os)?.body["installation_id"] as? String == token)
signed["DuckGramInstallToken"] = "bad-marker"
assert(DuckGramInstalledVersion(info: signed, os: os) == nil)
assert(DuckGramInstalledVersion(info: [:], os: os) == nil)
var message: [String: Any] = [
    "build": 1141, "required": true, "notes": "  Faster gifts \n", "url": root + "install",
    "channel": "https://t.me/duckgram", "bot": "https://t.me/duckkgrambot?start=update"
]
func decode(_ object: [String: Any]) throws -> DuckGramUpdate? {
    let bytes = try JSONSerialization.data(withJSONObject: object)
    let dict = try JSONSerialization.jsonObject(with: bytes) as! [String: Any]
    return try DuckGramUpdate.decode(dict, installed: regular.build)
}
func reject(_ key: String, _ value: Any) {
    var invalid = message
    invalid[key] = value
    do {
        _ = try decode(invalid)
        assertionFailure("Malformed offer accepted: " + key)
    } catch {}
}
let required = try decode(message)!
assert(required.notes == "Faster gifts" && required.bot != nil && required.required)
assert(required.url.absoluteString == root + "install")
for build in [0,1139,1140] {
    let result = try decode(["build":build])
    assert(result == nil)
}
for link in ["http://pay.duckgram.shop/ios-releases/" + token + "/install",
             "https://pay.duckgram.shop@elsewhere.test/install", "https://pay.duckgram.shop.test/install",
             "https://pay.duckgram.shop/download/ipa", root + "install#other", root + "install?next=test",
             root + "../install", root + "%69nstall", root + "/install", root + "other.ipa"] {
    reject("url", link)
}
for link in ["https://t.me/duckgram/123", "tg://open", "https://t.me/duckgram?start=x", "https://t.me/@user"] {
    reject("channel", link)
}
reject("build", true)
reject("build", -1)
reject("build", 1141.25)
reject("build", "1141")
reject("required", 1)
reject("notes", String(repeating: "a", count: 16385))
message["bot"] = "https://t.me/wrongbot"
message["required"] = false
message["url"] = root + "DuckGram.ipa"
let optional = try decode(message)!
assert(optional.bot == nil && optional.url.lastPathComponent == "DuckGram.ipa" && !optional.required)
var restored = DuckGramUpdateState(postponedBuild: optional.build, postponedAt: 5000)
restored.receive(optional, now: 5010)
assert(restored.offer == nil)
restored.receive(required, now: 5011)
assert(restored.offer == required)
restored.expire(now: 4000)
assert(restored.offer == nil)
restored.receive(optional, now: 4001)
assert(restored.offer == optional)
var policy = DuckGramUpdateState()
assert(policy.begin(now: 0, trigger: .foreground))
assert(!policy.begin(now: 20, trigger: .retry))
policy.failure(now: 21)
assert(policy.offer == nil && policy.failed)
assert(policy.begin(now: 25, trigger: .retry))
policy.receive(optional, now: 26)
assert(!policy.begin(now: 30, trigger: .foreground))
policy.postpone(now: 31)
policy.receive(optional, now: 40)
assert(policy.offer == nil)
policy.receive(required, now: 41)
policy.postpone(now: 42)
assert(policy.offer == required)
assert(policy.begin(now: 150, trigger: .backgroundCheck))
policy.failure(now: 151)
assert(policy.offer == required && policy.failed)
assert(!policy.begin(now: 152, trigger: .retry))
assert(policy.begin(now: 154, trigger: .retry))
policy.receive(nil, now: 155)
assert(policy.offer == nil && !policy.failed)
policy.receive(required, now: 200)
policy.failure(now: 240)
policy.expire(now: 799)
assert(policy.offer != nil)
policy.expire(now: 800)
assert(policy.offer == nil)
policy.receive(optional, now: 86450)
assert(policy.offer == optional)
print("PASS: signed and generic update routes, URL validation, optional/mandatory transitions, retry, expiry and rollback")
'''


def verify(root):
    root = Path(root)
    ui = root / 'submodules/TelegramUI'
    sources = ui / 'Sources'
    for name in ('VisualGramUpdatePolicy.swift', 'VisualGramUpdateScreen.swift'):
        assert (sources / name).read_text(encoding='utf-8') == (ROOT / 'native' / name).read_text(encoding='utf-8')
    assert (ui / 'Images.xcassets/DuckGramUpdate.imageset/DuckGramUpdate.svg').read_text(encoding='utf-8') == (ROOT / 'native/VisualGramLogo.svg').read_text(encoding='utf-8')
    activation = (root / 'submodules/TelegramCore/Sources/VisualGramActivation.swift').read_text(encoding='utf-8')
    assert 'self.cloudRequest("/v2/cloud/ios/update", body: body, completion: completion)' in activation
    controller = (sources / 'TelegramRootController.swift').read_text(encoding='utf-8')
    assert controller.index('DuckGramUpdateCoordinator.shared.attach(') < controller.index('guard !UserDefaults.standard.bool(forKey: Self.duckGramMenuTipSeenKey)')
    screen = (sources / 'VisualGramUpdateScreen.swift').read_text(encoding='utf-8')
    for marker in ('UIApplication.didBecomeActiveNotification', 'VisualGramActivation.changed',
                   'activation.registeredForUpdateChecks', 'UIApplication.shared.open(url',
                   'if !self.offer.required', 'Обновить приложение', 'Перейти в канал', 'Проверить снова'):
        assert marker in screen, marker
    with tempfile.TemporaryDirectory(prefix='duckgram-update-') as directory:
        source = Path(directory) / 'main.swift'
        binary = Path(directory) / 'updates'
        source.write_text((sources / 'VisualGramUpdatePolicy.swift').read_text(encoding='utf-8') + '\n' + CASES,
                          encoding='utf-8')
        swiftc = ['xcrun', 'swiftc'] if sys.platform == 'darwin' else ['swiftc']
        if shutil.which(swiftc[0]):
            subprocess.run(swiftc + ['-warnings-as-errors', str(source), '-o', str(binary)], check=True)
            subprocess.run([str(binary)], check=True)
        elif sys.platform == 'darwin':
            raise RuntimeError('Swift compiler unavailable')
        else:
            print('Update integration checked. Swift policy tests require swiftc.')


if __name__ == '__main__':
    verify(sys.argv[1])
