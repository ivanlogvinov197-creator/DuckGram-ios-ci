"""Prepare the pinned official Telegram source for a standalone signed build."""
import argparse
import json
import os
from pathlib import Path
import re

UPSTREAM_REVISION = "4334a025cfdfcbf10ed5d98d5f07914797e7c19f"


def replace(path, old, new, expected=1):
    source = path.read_text(encoding="utf-8")
    if source.count(old) != expected:
        raise ValueError(f"Unsupported source layout: {path}: expected {expected}, found {source.count(old)} for {old[:160]!r}")
    path.write_text(source.replace(old, new), encoding="utf-8", newline="\n")


def prepare(root):
    if json.loads((root / "versions.json").read_text(encoding="utf-8")).get("app") != "13.5":
        raise ValueError("DuckGram patches require the pinned Telegram 13.5 source")
    # A single ad-hoc profile cannot sign Telegram's separate extension targets.
    replace(root / "Telegram/BUILD",
            'name = "disableExtensions",\n    build_setting_default = False,',
            'name = "disableExtensions",\n    build_setting_default = True,')
    # Use the private app sandbox. Never borrow another app's provisioned group.
    replace(root / "Telegram/BUILD",
            '<string>group.{telegram_bundle_id}</string>',
            '', expected=2)
    delegate = root / "submodules/TelegramUI/Sources/AppDelegate.swift"
    replace(delegate, 'configuration.sharedContainerIdentifier = appGroupName',
            'configuration.sharedContainerIdentifier = nil')
    replace(delegate,
            '        let baseAppBundleId = Bundle.main.bundleIdentifier!\n        let appGroupName = "group.\\(baseAppBundleId)"\n\n        let configuration = URLSessionConfiguration.background',
            '        let configuration = URLSessionConfiguration.background')
    replace(delegate,
            'let maybeAppGroupUrl = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroupName)',
            'let maybeAppGroupUrl = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first')
    replace(delegate, '        if !isUITest {\n            performAppGroupUpgrades',
            '        try? FileManager.default.createDirectory(atPath: rootPath, withIntermediateDirectories: true, attributes: nil)\n        if !isUITest {\n            performAppGroupUpgrades')
    replace(delegate, '            performAppGroupUpgrades(appGroupPath: appGroupUrl.path, rootPath: rootPath)',
            '            var backupUrl = URL(fileURLWithPath: rootPath)\n            var backupValues = URLResourceValues()\n            backupValues.isExcludedFromBackup = true\n            try? backupUrl.setResourceValues(backupValues)')
    # Credentials are bundled on the owner's computer just before device signing.
    replace(root / "submodules/BuildConfig/Sources/BuildConfig.m",
            """        _apiId = APP_CONFIG_API_ID;
        _apiHash = @(APP_CONFIG_API_HASH);""",
            """        NSURL *clientURL = [NSBundle.mainBundle URLForResource:@"DuckGramClient" withExtension:@"plist"];
        NSData *clientData = clientURL ? [NSData dataWithContentsOfURL:clientURL] : nil;
        NSDictionary *client = clientData ? [NSPropertyListSerialization propertyListWithData:clientData options:NSPropertyListImmutable format:NULL error:NULL] : nil;
        _apiId = [client[@"id"] intValue];
        _apiHash = client[@"hash"] ?: @"";""")
    # Bound concurrent compiler processes to standard hosted runner memory.
    with (root / ".bazelrc").open("a", encoding="utf-8", newline="\n") as output:
        output.write("\n# VisualGram hosted build\nbuild --jobs=2\n")


def configuration(output):
    # Only a non-installable staging archive is produced on a public worker.
    api_id, api_hash = "0", "0" * 32
    data = dict(bundle_id=os.environ["APP_BUNDLE_ID"], api_id=api_id,
                api_hash=api_hash, team_id=os.environ["SIGNING_TEAM"],
                app_center_id="0", is_internal_build="false",
                is_appstore_build="false", appstore_id="0",
                app_specific_url_scheme="visualgram", premium_iap_product_id="",
                enable_siri=False, enable_icloud=False)
    output.write_text(json.dumps(data), encoding="utf-8")
    output.chmod(0o600)


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("source", type=Path)
    parser.add_argument("--configuration", type=Path)
    args = parser.parse_args()
    prepare(args.source)
    if args.configuration:
        configuration(args.configuration)
    print("Native Telegram source prepared; credentials were not printed.")
