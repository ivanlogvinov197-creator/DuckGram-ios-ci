"""Create short-lived, non-installable profiles from Telegram's public CI fixtures."""
import datetime as dt
import hashlib
import os
from pathlib import Path
import plistlib
import ssl
import subprocess
import sys
import tempfile
import uuid


TEAM = "C67CF9S4VU"
BUNDLE = "ph.telegra.Telegraph"
IDENTITY = "Apple Distribution: Telegram FZ-LLC (C67CF9S4VU)"
# The public OU=SELFSIGNED certificate embedded in the pinned upstream fixtures.
CERT_SHA256 = "eccdeb43dd50f4abdadf0dc6204c314298c16005567fcbf5d0a20a5761a93ba4"
SUFFIXES = {
    "Telegram": "", "Intents": ".SiriIntents", "NotificationContent": ".NotificationContent",
    "NotificationService": ".NotificationService", "Share": ".Share",
    "WatchApp": ".watchkitapp", "WatchExtension": ".watchkitapp.watchkitextension",
    "Widget": ".Widget", "BroadcastUpload": ".BroadcastUpload",
}


def checked(condition, message):
    if not condition:
        raise RuntimeError(message)


def now_utc():
    # plistlib stores unzoned UTC datetimes at one-second precision.
    return dt.datetime.now(dt.timezone.utc).replace(tzinfo=None, microsecond=0)


def test_cert(pem):
    checked(pem.count(b"-----BEGIN CERTIFICATE-----") == 1, "Expected one test certificate")
    der = ssl.PEM_cert_to_DER_cert(pem.decode("ascii"))
    checked(hashlib.sha256(der).hexdigest() == CERT_SHA256, "Unexpected profile signer")
    return der


def read_signed(path, scratch, openssl="/usr/bin/openssl"):
    signer = scratch / (path.stem + ".pem")
    # Verify the CMS signature, pinning the self-signed leaf instead of an Apple CA.
    data = subprocess.check_output([openssl, "smime", "-verify", "-inform", "DER",
                                    "-noverify", "-in", path, "-signer", signer])
    profile = plistlib.loads(data)
    checked(profile.get("DeveloperCertificates") == [test_cert(signer.read_bytes())],
            "The embedded certificate must match the public test signer")
    checked(profile["TeamIdentifier"] == [TEAM] and
            profile["Entitlements"]["application-identifier"] == TEAM + "." + BUNDLE + SUFFIXES[path.stem],
            "Unexpected team or bundle identifier")
    checked(not profile.get("ProvisionedDevices") and not profile.get("ProvisionsAllDevices")
            and "DER-Encoded-Profile" not in profile, "Expected a device-free upstream CI fixture")
    return profile


def make_fixture(template, name, now):
    checked(template["ExpirationDate"] <= now, "Expected an expired test fixture at the pinned revision")
    result = dict(template)
    result.update(Name="DuckGram CI test " + name, UUID=str(uuid.uuid4()).upper(),
                  CreationDate=now, ExpirationDate=now + dt.timedelta(days=1), TimeToLive=1)
    return result


def check_fixture(template, fixture, now):
    checked(fixture["CreationDate"] <= now < fixture["ExpirationDate"]
            and fixture["ExpirationDate"] - fixture["CreationDate"] == dt.timedelta(days=1)
            and fixture["TimeToLive"] == 1, "Invalid CI profile lifetime")
    checked(uuid.UUID(fixture["UUID"]).version == 4 and fixture["UUID"] != template["UUID"],
            "Expected a new UUID")
    changed = {"UUID", "CreationDate", "ExpirationDate", "TimeToLive", "Name"}
    checked({k: v for k, v in fixture.items() if k not in changed} ==
            {k: v for k, v in template.items() if k not in changed},
            "The test profile must preserve all original entitlements and identifiers")


def validate_configuration(root, destination, scratch, aps):
    sys.path.insert(0, str(root / "build-system/Make"))
    from BuildConfiguration import DirectoryCodesigningSource
    settings = DirectoryCodesigningSource(str(destination), TEAM, BUNDLE)
    mapped = scratch / "mapped"
    mapped.mkdir()
    settings.copy_profiles_to_destination(str(mapped))
    checked(settings.resolve_aps_environment() == aps, "Unexpected aps-environment")
    for name in SUFFIXES:
        filename = name + ".mobileprovision"
        checked((mapped / filename).read_bytes() == (destination / "profiles" / filename).read_bytes(),
                "BuildConfiguration profile mapping failed: " + name)


def main():
    checked(sys.platform == "darwin" and os.getenv("GITHUB_ACTIONS") == "true",
            "Use the disposable macOS Actions runner")
    root = Path.cwd()
    source = root / "build-system/fake-codesigning/profiles"
    checked({p.stem for p in source.glob("*.mobileprovision")} == set(SUFFIXES),
            "The upstream test profile inventory changed")
    temp = Path(os.environ["RUNNER_TEMP"]).resolve(strict=True)
    destination = temp / "native-signing"
    destination.mkdir(mode=0o700)
    profiles = destination / "profiles"
    profiles.mkdir()
    security = "/usr/bin/security"
    test_cert(subprocess.check_output([security, "find-certificate", "-c", IDENTITY,
                                      "-p", "temp.keychain"]))
    now = now_utc()
    with tempfile.TemporaryDirectory(dir=temp) as folder:
        scratch = Path(folder)
        for name in SUFFIXES:
            template = read_signed(source / (name + ".mobileprovision"), scratch)
            fixture = make_fixture(template, name, now)
            xml = scratch / (name + ".plist")
            xml.write_bytes(plistlib.dumps(fixture))
            signed = profiles / (name + ".mobileprovision")
            subprocess.run([security, "cms", "-S", "-k", "temp.keychain", "-N", IDENTITY,
                            "-i", xml, "-o", signed], check=True)
            verified = read_signed(signed, scratch)
            decoded = plistlib.loads(subprocess.check_output([security, "cms", "-D", "-i", signed]))
            checked(verified == decoded == fixture, "CMS content mismatch: " + name)
            check_fixture(template, verified, now_utc())
            if name == "Telegram":
                aps = template["Entitlements"]["aps-environment"]
        validate_configuration(root, destination, scratch, aps)
    print(f"Validated {len(SUFFIXES)} non-installable CI profiles for 24 hours")


if __name__ == "__main__":
    main()
