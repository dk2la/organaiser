"""Checks the signing of the Mac release build. Used by .github/workflows/release.yml.

  mac_signing.py profile <file> --team <id> --certificate <sha1>...
        check the Developer ID provisioning profile before the build and print its UUID
  mac_signing.py app <Organaiser.app> --team <id>
        check that the exported app has the entitlements of the release build and an
        embedded profile that allows them; macOS does not start the app otherwise
  mac_signing.py start <Organaiser.app> [--seconds <n>]
        start the app, check that it is still running after n seconds, and stop it

Prints what is wrong, one error per problem, and exits 1. The content of a profile is
never printed, only the names of the entitlements it lacks.
"""

import argparse
import datetime
import hashlib
import os
import plistlib
import signal
import subprocess
import sys
from pathlib import Path

BUNDLE_ID = "com.dk2la.organaiser"
APP_ID = "com.apple.application-identifier"


def restricted_entitlements(team):
    """The entitlements the release build needs that only a provisioning profile can allow.

    The application identifier is also the app's Keychain access group: without it the app
    cannot save API keys.
    """
    return {
        APP_ID: f"{team}.{BUNDLE_ID}",
        "com.apple.developer.aps-environment": "production",
        "com.apple.developer.icloud-container-environment": "Production",
        "com.apple.developer.icloud-container-identifiers": ["iCloud.com.dk2la.organaiser"],
        "com.apple.developer.icloud-services": ["CloudKit"],
    }


# Needed too, but no profile has to allow them.
UNRESTRICTED_ENTITLEMENTS = {
    "com.apple.security.device.audio-input": True,
    "com.apple.security.personal-information.calendars": True,
}


def read_profile(path):
    """The plist inside a signed provisioning profile, or an error message."""
    if not path.is_file():
        return None, f"There is no provisioning profile at {path}"
    decoded = subprocess.run(["security", "cms", "-D", "-i", str(path)], capture_output=True)
    try:
        return plistlib.loads(decoded.stdout), None
    except (plistlib.InvalidFileException, ValueError):
        return None, f"{path} is not a provisioning profile"


def as_list(value):
    return value if isinstance(value, list) else [value]


def allows(allowed, value):
    """Whether a profile's entitlement value covers the value an app is signed with."""
    def matches(pattern, item):
        if isinstance(pattern, str) and isinstance(item, str) and pattern.endswith("*"):
            return item.startswith(pattern[:-1])
        return pattern == item

    return all(any(matches(pattern, item) for pattern in as_list(allowed)) for item in as_list(value))


def not_covered(profile, entitlements):
    allowed = profile.get("Entitlements", {})
    return [key for key, value in entitlements.items() if key not in allowed or not allows(allowed[key], value)]


def check_profile(path, team, certificates):
    profile, error = read_profile(path)
    if error:
        return [error]
    errors = []
    if not profile.get("ProvisionsAllDevices") or "OSX" not in profile.get("Platform", []):
        errors.append("The provisioning profile is not a Developer ID profile for macOS")
    if team not in profile.get("TeamIdentifier", []):
        errors.append(f"The provisioning profile belongs to another team than {team}")
    expires = profile.get("ExpirationDate")
    # plistlib reads dates as UTC without a time zone.
    if expires is None or expires <= datetime.datetime.now(datetime.timezone.utc).replace(tzinfo=None):
        errors.append("The provisioning profile has expired")
    included = {hashlib.sha1(data).hexdigest() for data in profile.get("DeveloperCertificates", [])}
    if included.isdisjoint(certificate.lower() for certificate in certificates):
        errors.append("The provisioning profile was made with another certificate than the one in the .p12")
    errors += [f"The provisioning profile does not allow {key} as the release build needs it; "
               "check the capabilities of the App ID and create the profile again"
               for key in not_covered(profile, restricted_entitlements(team))]
    if not errors:
        print(profile["UUID"])
    return errors


def read_entitlements(app):
    """The entitlements the app is signed with; empty when there are none."""
    printed = subprocess.run(["codesign", "-d", "--entitlements", "-", "--xml", str(app)], capture_output=True)
    return plistlib.loads(printed.stdout) if printed.stdout.strip() else {}


def text(value):
    return ", ".join(map(str, as_list(value)))


def check_app(app, team):
    signed = read_entitlements(app)
    if not signed:
        return [f"{app} is signed with no entitlements"]
    errors = []
    for key, value in {**restricted_entitlements(team), **UNRESTRICTED_ENTITLEMENTS}.items():
        if key not in signed:
            errors.append(f"The entitlement {key} is missing")
        elif signed[key] != value:
            errors.append(f"The entitlement {key} is {text(signed[key])}, not {text(value)}")
    if signed.get("com.apple.security.get-task-allow"):
        errors.append("The app is signed for debugging (com.apple.security.get-task-allow)")

    profile, error = read_profile(app / "Contents/embedded.provisionprofile")
    if error:
        return errors + [error]
    restricted = {key: value for key, value in signed.items()
                  if key.startswith("com.apple.developer.") or key in (APP_ID, "keychain-access-groups")}
    return errors + [f"The embedded provisioning profile does not allow the entitlement {key}"
                     for key in not_covered(profile, restricted)]


def check_start(app, seconds):
    info = plistlib.loads((app / "Contents/Info.plist").read_bytes())
    # The workflow's environment holds the signing secrets; the app gets none of it.
    environment = {name: os.environ[name] for name in ("HOME", "PATH", "TMPDIR", "USER") if name in os.environ}
    process = subprocess.Popen([str(app / "Contents/MacOS" / info["CFBundleExecutable"])], env=environment)
    try:
        status = process.wait(timeout=seconds)
    except subprocess.TimeoutExpired:
        process.kill()
        process.wait()
        return []
    how = f"was killed by {signal.Signals(-status).name}" if status < 0 else f"quit with status {status}"
    hint = "; macOS kills an app whose entitlements its profile does not allow" if status == -signal.SIGKILL else ""
    return [f"{app.name} did not stay running for {seconds} seconds: it {how}{hint}"]


def main():
    parser = argparse.ArgumentParser(description="Check the signing of the Mac release build.")
    commands = parser.add_subparsers(dest="command", required=True)
    command = commands.add_parser("profile")
    command.add_argument("path", type=Path)
    command.add_argument("--team", required=True)
    command.add_argument("--certificate", nargs="+", required=True)
    command = commands.add_parser("app")
    command.add_argument("path", type=Path)
    command.add_argument("--team", required=True)
    command = commands.add_parser("start")
    command.add_argument("path", type=Path)
    command.add_argument("--seconds", type=int, default=20)
    options = parser.parse_args()

    if options.command == "profile":
        errors = check_profile(options.path, options.team, options.certificate)
    elif options.command == "app":
        errors = check_app(options.path, options.team)
    else:
        errors = check_start(options.path, options.seconds)
    prefix = "::error::" if os.environ.get("GITHUB_ACTIONS") else "error: "
    for error in errors:
        print(prefix + error, file=sys.stderr)
    return 1 if errors else 0


if __name__ == "__main__":
    sys.exit(main())
