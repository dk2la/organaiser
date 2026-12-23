"""Tests for mac_signing.py. They run the command as the Release workflow does, on made-up
profiles and apps; `security` and `codesign` are replaced by scripts that print plain plists."""

import datetime
import hashlib
import os
import plistlib
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
TEAM = "TEAM123456"
CERTIFICATE = b"the certificate"
SHA1 = hashlib.sha1(CERTIFICATE).hexdigest().upper()
SECRET_NAME = "A profile name nobody should see"

APP_ID = "com.apple.application-identifier"
APS = "com.apple.developer.aps-environment"
CONTAINERS = "com.apple.developer.icloud-container-identifiers"
ENVIRONMENT = "com.apple.developer.icloud-container-environment"

FAKE_SECURITY = '#!/bin/sh\n# security cms -D -i <profile>\ngrep -q "<plist" "$4" && cat "$4"\n'
FAKE_CODESIGN = '#!/bin/sh\nfor app; do :; done\ncat "$app/signature.plist" 2>/dev/null\n'


def profile(**changes):
    """A Developer ID profile that covers the release build."""
    now = datetime.datetime.now()
    content = {
        "Name": SECRET_NAME,
        "UUID": "11111111-2222-3333-4444-555555555555",
        "Platform": ["OSX"],
        "ProvisionsAllDevices": True,
        "TeamIdentifier": [TEAM],
        "ExpirationDate": now + datetime.timedelta(days=6000),
        "DeveloperCertificates": [CERTIFICATE],
        "Entitlements": {
            "com.apple.application-identifier": f"{TEAM}.com.dk2la.organaiser",
            "com.apple.developer.team-identifier": TEAM,
            "com.apple.developer.aps-environment": "production",
            "com.apple.developer.icloud-container-environment": ["Production", "Development"],
            "com.apple.developer.icloud-container-identifiers": ["iCloud.com.dk2la.organaiser"],
            "com.apple.developer.icloud-services": "*",
            "keychain-access-groups": [f"{TEAM}.*"],
        },
    }
    content.update(changes)
    return content


def replacing(entitlements, changes):
    """The entitlements with some values replaced; None removes one."""
    return {key: value for key, value in {**entitlements, **changes}.items() if value is not None}


def profile_allowing(changes):
    return profile(Entitlements=replacing(profile()["Entitlements"], changes))


class Case(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.folder = Path(folder.name)
        for name, script in {"security": FAKE_SECURITY, "codesign": FAKE_CODESIGN}.items():
            self.script(self.folder / "bin" / name, script)

    def script(self, path, content):
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(content)
        path.chmod(0o755)

    def plist(self, path, content):
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(plistlib.dumps(content))
        return path

    def run_tool(self, *arguments):
        environment = dict(os.environ, PATH=f"{self.folder / 'bin'}:{os.environ['PATH']}")
        environment.pop("GITHUB_ACTIONS", None)
        return subprocess.run([sys.executable, str(ROOT / "Tools/mac_signing.py"), *map(str, arguments)],
                              env=environment, capture_output=True, text=True)

    def assert_refused(self, result, message):
        self.assertEqual(result.returncode, 1, result.stdout + result.stderr)
        self.assertIn(message, result.stderr)
        self.assertNotIn(SECRET_NAME, result.stdout + result.stderr)


class ProfileTests(Case):
    def check(self, content, *certificates):
        path = self.plist(self.folder / "downloaded.provisionprofile", content)
        return self.run_tool("profile", path, "--team", TEAM, "--certificate", *(certificates or [SHA1]))

    def test_prints_only_the_uuid_of_a_good_profile(self):
        result = self.check(profile())
        self.assertEqual((result.returncode, result.stdout, result.stderr),
                         (0, "11111111-2222-3333-4444-555555555555\n", ""))

    def test_accepts_any_of_several_certificates(self):
        self.assertEqual(self.check(profile(), "0" * 40, SHA1).returncode, 0)

    def test_refuses_a_missing_profile(self):
        result = self.run_tool("profile", self.folder / "none", "--team", TEAM, "--certificate", SHA1)
        self.assert_refused(result, "no provisioning profile")

    def test_refuses_a_file_that_is_not_a_profile(self):
        path = self.folder / "garbage"
        path.write_text("not a profile")
        result = self.run_tool("profile", path, "--team", TEAM, "--certificate", SHA1)
        self.assert_refused(result, "not a provisioning profile")

    def test_refuses_a_profile_that_is_not_for_developer_id(self):
        content = profile()
        del content["ProvisionsAllDevices"]
        self.assert_refused(self.check(content), "not a Developer ID profile")

    def test_refuses_an_expired_profile(self):
        content = profile(ExpirationDate=datetime.datetime(2020, 1, 1))
        self.assert_refused(self.check(content), "expired")

    def test_refuses_a_profile_of_another_team(self):
        self.assert_refused(self.check(profile(TeamIdentifier=["OTHER"])), "another team")

    def test_refuses_a_profile_made_with_another_certificate(self):
        self.assert_refused(self.check(profile(), "0" * 40), "certificate")

    def test_names_every_capability_the_app_id_lacks(self):
        result = self.check(profile_allowing({APS: None, CONTAINERS: []}))
        self.assert_refused(result, APS)
        self.assert_refused(result, CONTAINERS)

    def test_refuses_a_profile_for_another_app(self):
        result = self.check(profile_allowing({APP_ID: f"{TEAM}.com.example.other"}))
        self.assert_refused(result, APP_ID)


class AppTests(Case):
    def check(self, changes=None, embedded=None):
        """Checks an app signed with the repository's Release entitlements plus what Xcode adds."""
        app = self.folder / "Organaiser.app"
        entitlements = plistlib.loads((ROOT / "Config/OrganaiserMac-Release.entitlements").read_bytes())
        entitlements[APP_ID] = f"{TEAM}.com.dk2la.organaiser"
        entitlements["com.apple.developer.team-identifier"] = TEAM
        self.plist(app / "signature.plist", replacing(entitlements, changes or {}))
        self.plist(app / "Contents/embedded.provisionprofile", embedded or profile())
        return self.run_tool("app", app, "--team", TEAM)

    def test_accepts_the_release_entitlements(self):
        result = self.check()
        self.assertEqual((result.returncode, result.stderr), (0, ""))

    def test_refuses_an_app_without_an_embedded_profile(self):
        app = self.folder / "Organaiser.app"
        self.check()
        (app / "Contents/embedded.provisionprofile").unlink()
        self.assert_refused(self.run_tool("app", app, "--team", TEAM), "no provisioning profile")

    def test_refuses_an_app_without_entitlements(self):
        app = self.folder / "Organaiser.app"
        self.check()
        (app / "signature.plist").unlink()
        self.assert_refused(self.run_tool("app", app, "--team", TEAM), "no entitlements")

    def test_refuses_development_values(self):
        result = self.check({APS: "development", ENVIRONMENT: "Development"})
        self.assert_refused(result, f"{APS} is development, not production")
        self.assert_refused(result, f"{ENVIRONMENT} is Development, not Production")

    def test_refuses_missing_entitlements(self):
        for key in [APP_ID, APS, ENVIRONMENT, CONTAINERS, "com.apple.developer.icloud-services",
                    "com.apple.security.device.audio-input", "com.apple.security.personal-information.calendars"]:
            with self.subTest(key):
                self.assert_refused(self.check({key: None}), f"{key} is missing")

    def test_refuses_an_entitlement_the_embedded_profile_does_not_allow(self):
        self.assert_refused(self.check({"com.apple.developer.healthkit": True}), "com.apple.developer.healthkit")
        self.assert_refused(self.check(embedded=profile_allowing({APS: "development"})), APS)

    def test_refuses_a_debuggable_app(self):
        self.assert_refused(self.check({"com.apple.security.get-task-allow": True}), "get-task-allow")


class StartTests(Case):
    def start(self, script):
        app = self.folder / "Organaiser.app"
        self.plist(app / "Contents/Info.plist", {"CFBundleExecutable": "Organaiser"})
        self.script(app / "Contents/MacOS/Organaiser", "#!/bin/sh\n" + script)
        return self.run_tool("start", app, "--seconds", "1")

    def test_accepts_an_app_that_stays_running_and_stops_it(self):
        pid = self.folder / "pid"
        result = self.start(f"echo $$ > '{pid}'\nexec sleep 30\n")
        self.assertEqual((result.returncode, result.stderr), (0, ""))
        with self.assertRaises(ProcessLookupError):
            os.kill(int(pid.read_text()), 0)

    def test_refuses_an_app_that_macos_kills(self):
        self.assert_refused(self.start("kill -9 $$\n"), "killed by SIGKILL")

    def test_refuses_an_app_that_quits(self):
        self.assert_refused(self.start("exit 0\n"), "quit with status 0")


if __name__ == "__main__":
    unittest.main()
