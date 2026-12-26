import CoreFoundation
import Foundation

/// A request is signed by VisualGramActivation. Only signed installations
/// created by our installer include an opaque installation marker.
struct DuckGramInstalledVersion {
    let build: Int
    let bundleId: String
    let marker: String?
    let os: OperatingSystemVersion

    init?(info: [String: Any], os: OperatingSystemVersion) {
        guard let version = info["CFBundleVersion"] as? String,
              let build = Int(version), build > 0,
              let bundleId = info["CFBundleIdentifier"] as? String, !bundleId.isEmpty else { return nil }
        var marker: String?
        if let value = info["DuckGramInstallToken"] {
            guard let value = value as? String, DuckGramUpdate.isToken(value) else { return nil }
            marker = value
        }
        self.build = build
        self.bundleId = bundleId
        self.marker = marker
        self.os = os
    }

    var body: [String: Any] {
        var result: [String: Any] = [
            "build": self.build, "bundle_id": self.bundleId,
            "os_major": self.os.majorVersion, "os_minor": self.os.minorVersion
        ]
        if let marker = self.marker { result["installation_id"] = marker }
        return result
    }
}

struct DuckGramUpdate: Equatable {
    let build: Int
    let required: Bool
    let notes: String
    let url: URL
    let channel: URL
    let bot: URL?

    static func isToken(_ value: String) -> Bool {
        value.utf8.count == 64 && value.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) }
    }

    /// Validate the original string, including the path, before creating a URL.
    /// This also rejects escaped separators, redirects via query items and userinfo.
    private static func downloadURL(_ value: String) -> URL? {
        let prefix = "https://pay.duckgram.shop/ios-releases/"
        guard value.hasPrefix(prefix) else { return nil }
        let parts = value.dropFirst(prefix.count).split(separator: "/", omittingEmptySubsequences: false)
        guard parts.count == 2, isToken(String(parts[0])), parts[1] == "install" || parts[1] == "DuckGram.ipa" else { return nil }
        return URL(string: value)
    }

    private static func channelURL(_ value: String) -> URL? {
        let prefix = "https://t.me/"
        guard value.hasPrefix(prefix) else { return nil }
        let username = value.dropFirst(prefix.count)
        guard (4...32).contains(username.utf8.count), username.utf8.allSatisfy({
            (65...90).contains($0) || (97...122).contains($0) || (48...57).contains($0) || $0 == 95
        }) else { return nil }
        return URL(string: value)
    }

    enum Invalid: Error { case response }

    static func decode(_ data: [String: Any], installed: Int) throws -> DuckGramUpdate? {
        guard let number = data["build"] as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID(),
              let build = Int(number.stringValue), build >= 0 else { throw Invalid.response }
        guard build > installed else { return nil }
        guard let force = data["required"] as? NSNumber, CFGetTypeID(force) == CFBooleanGetTypeID(),
              let notes = data["notes"] as? String, notes.utf8.count <= 16384,
              let web = data["url"] as? String, let url = downloadURL(web),
              let name = data["channel"] as? String, let channel = channelURL(name) else { throw Invalid.response }
        var bot: URL?
        if let link = data["bot"] as? String, link == "https://t.me/duckkgrambot?start=update" {
            bot = URL(string: link)
        }
        return DuckGramUpdate(build: build, required: force.boolValue, notes: notes.trimmingCharacters(in: .whitespacesAndNewlines), url: url, channel: channel, bot: bot)
    }
}

/// Never persist a forced state or a bearer URL. A short outage keeps the current
/// prompt, while a server rollback or an expired offline grace period removes it.
struct DuckGramUpdateState {
    enum Trigger { case backgroundCheck, foreground, retry }

    private(set) var offer: DuckGramUpdate?
    private(set) var checking = false
    private(set) var failed = false
    private var lastSuccess: TimeInterval?
    private var lastAttempt: TimeInterval?
    private var postponedBuild: Int?
    private var postponedAt: TimeInterval?

    init(postponedBuild: Int? = nil, postponedAt: TimeInterval? = nil) {
        self.postponedBuild = postponedBuild
        self.postponedAt = postponedAt
    }

    mutating func begin(now: TimeInterval, trigger: Trigger) -> Bool {
        guard !self.checking else { return false }
        let interval: TimeInterval
        switch trigger {
        case .retry: interval = 3
        case .foreground: interval = 15
        case .backgroundCheck: interval = self.failed ? 60 : (self.offer?.required == true ? 120 : 300)
        }
        if let previous = self.lastAttempt, now >= previous, now - previous < interval { return false }
        self.lastAttempt = now
        self.checking = true
        return true
    }

    mutating func receive(_ release: DuckGramUpdate?, now: TimeInterval) {
        self.checking = false
        self.failed = false
        self.lastSuccess = now
        if let release, !release.required, release.build == self.postponedBuild,
           let previous = self.postponedAt, now >= previous, now - previous < 86400 {
            self.offer = nil
        } else {
            self.offer = release
        }
    }

    mutating func failure(now: TimeInterval) {
        self.checking = false
        self.failed = true
        self.expire(now: now)
    }

    mutating func expire(now: TimeInterval) {
        if let previous = self.lastSuccess, now < previous || now - previous >= 600 {
            self.offer = nil
        }
    }

    mutating func postpone(now: TimeInterval) {
        guard let offer = self.offer, !offer.required else { return }
        self.postponedBuild = offer.build
        self.postponedAt = now
        self.offer = nil
    }
}
