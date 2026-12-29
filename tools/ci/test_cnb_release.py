"""Offline CNB release tests; no external Git, credentials or network."""
import hashlib
from io import BytesIO
import json
from pathlib import Path
import tempfile
import unittest
from unittest.mock import Mock, patch
from urllib.error import HTTPError

import cnb_release as cnb


COMMIT = "a" * 40
TAG = "switch-v0.1.8"
PACKAGE = "OpenPAL4-Switch-0.1.8.nro"
PAYLOAD = b"test package"
INFO = dict(platform="switch", versionName="0.1.8", tag=TAG, file=PACKAGE,
            size=len(PAYLOAD), sha256=hashlib.sha256(PAYLOAD).hexdigest())
INDEX = json.dumps(INFO).encode()


class CNBTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.index = Path(temp.name) / "latest.json"
        self.index.write_bytes(INDEX)
        self.file = self.index.with_name(PACKAGE)
        self.file.write_bytes(PAYLOAD)
        self.client = cnb.Client("offline")
        self.open = self.client.opener.open = Mock()
        self.tag = dict(name=TAG, commit=dict(sha=COMMIT))
        self.release = dict(tag_name=TAG, id="42", draft=False, prerelease=False,
                            assets=[dict(name=PACKAGE, size=len(PAYLOAD))])
        self.url = cnb.API + "releases/42/asset-upload-confirmation/key/token?ttl=0"
        self.signed = dict(upload_url="https://storage.invalid/put?secret", verify_url=self.url)

    def replay(self, *responses):
        self.open.side_effect = [BytesIO(json.dumps(r).encode()) if isinstance(r, dict)
                                 else BytesIO(r) if isinstance(r, bytes) else r for r in responses]

    def publish(self, **kwargs):
        return cnb.publish_channel(self.client, "switch", self.index, COMMIT, **kwargs)

    @patch.object(cnb, "_advance")
    def test_create_upload_public_verify_then_advance(self, advance):
        missing = lambda: HTTPError("", 404, "", {}, None)
        redirect = HTTPError("", 302, "", {"Location": "https://storage.invalid/get"}, None)
        self.replay(missing(), missing(), dict(self.release, assets=[]), self.tag,
                    self.signed, b"", b"", self.release, redirect, PAYLOAD, self.tag)
        self.assertEqual(self.publish(promote=True), self.release)
        advance.assert_called_once_with(self.client, "switch", INDEX)
        reqs = [call.args[0] for call in self.open.call_args_list]
        self.assertEqual(json.loads(reqs[2].data)["target_commitish"], COMMIT)
        self.assertEqual(json.loads(reqs[4].data), dict(asset_name=PACKAGE, size=len(PAYLOAD),
                                                       overwrite=False, ttl=0))
        self.assertEqual(reqs[5].get_method(), "PUT")
        self.assertEqual(reqs[5].get_header("Content-length"), str(len(PAYLOAD)))
        self.assertEqual(reqs[6].full_url, self.url)
        self.assertEqual(reqs[6].get_method(), "POST")
        self.assertEqual(reqs[8].full_url, cnb.PUBLIC + f"releases/download/{TAG}/{PACKAGE}")
        for i, request in enumerate(reqs):
            self.assertEqual(request.get_header("Authorization"),
                             None if i in (5, 8, 9) else "Bearer offline")

    @patch.object(cnb, "_advance")
    def test_existing_bytes_idempotent(self, advance):
        self.replay(self.tag, self.release, self.tag, PAYLOAD, self.release, self.tag)
        self.publish()
        self.assertTrue(all(call.args[0].get_method() == "GET" for call in self.open.call_args_list))
        advance.assert_not_called()

    @patch.object(cnb, "_advance")
    def test_conflict_prevents_any_upload(self, advance):
        self.replay(self.tag, self.release, self.tag, b"x" * len(PAYLOAD))
        with self.assertRaisesRegex(ValueError, "Anonymous"):
            self.publish(assets=[self.index], promote=True)
        self.assertEqual(self.open.call_count, 4)
        advance.assert_not_called()

    @patch.object(cnb, "_advance")
    def test_failed_new_public_download_does_not_promote(self, advance):
        self.replay(self.tag, dict(self.release, assets=[]), self.tag, self.signed,
                    b"", b"", self.release, HTTPError("secret", 403, "secret", {}, None))
        with self.assertRaisesRegex(RuntimeError, "^CNB GET: HTTP 403$"):
            self.publish(promote=True)
        advance.assert_not_called()

    def test_mismatched_tag(self):
        self.replay(dict(self.tag, commit=dict(sha="b" * 40)))
        with self.assertRaisesRegex(ValueError, "tag"):
            self.publish()
        self.assertEqual(self.open.call_count, 1)

    def test_untrusted_confirmation_and_redirect(self):
        self.replay(dict(self.signed, verify_url="https://other.invalid/secret"))
        with self.assertRaisesRegex(ValueError, "confirmation"):
            self.client.upload("42", self.file, 12)
        self.assertEqual(self.open.call_count, 1)
        self.replay(HTTPError("", 302, "", {"Location": "https://other.invalid"}, None))
        with self.assertRaisesRegex(RuntimeError, "302"):
            self.client.api("releases")
        self.assertEqual(self.open.call_count, 2)

    def test_bad_inputs_before_network(self):
        with self.assertRaises(ValueError):
            self.publish(assets=[self.file, self.file])
        with self.assertRaises(ValueError):
            cnb.publish_release(self.client, TAG, "main", [self.file])
        with self.assertRaises(ValueError):
            cnb.manifest("switch", b'{"tag":"x",' + INDEX[1:])
        self.file.write_bytes(b"broken")
        with self.assertRaisesRegex(ValueError, "package"):
            self.publish()
        self.open.assert_not_called()

    @patch.object(cnb, "git")
    def test_updates_uses_own_tree_and_fast_forward(self, git):
        head, new = "1" * 40, "2" * 40
        ref = lambda sha: (sha + "\t" + cnb.REF + "\n").encode()
        git.side_effect = [b"", b"", head.encode(), b"", b"", b"blob", b"",
                           b"tree", new.encode(), ref(head), b"", ref(new)]
        self.replay(INDEX)
        cnb._advance(self.client, "switch", INDEX)
        commands = [call.args[1:] for call in git.call_args_list]
        self.assertIn(("read-tree", head), commands)
        self.assertIn(("update-index", "--add", "--cacheinfo", "100644,blob,switch.json"), commands)
        self.assertIn(("push", "--no-follow-tags", cnb.REMOTE, new + ":" + cnb.REF), commands)
        self.assertEqual(self.open.call_args.args[0].full_url, cnb.PUBLIC + "git/raw/updates/switch.json")
        self.assertFalse(self.open.call_args.args[0].has_header("Authorization"))

    @patch.object(cnb, "git")
    def test_no_downgrade_or_replacement(self, git):
        for version in ("0.1.8", "0.1.9"):
            old = dict(INFO, versionName=version, tag="switch-v" + version,
                       file=f"OpenPAL4-Switch-{version}.nro", sha256="f" * 64)
            git.side_effect = [b"", b"", b"head", b"100644 blob abcd\tswitch.json",
                               b"200", json.dumps(old).encode()]
            with self.assertRaisesRegex(ValueError, "downgrade"):
                cnb._advance(self.client, "switch", INDEX)
        self.open.assert_not_called()

    @patch.object(cnb, "git")
    def test_racing_branch_stops_before_push(self, git):
        git.side_effect = [b"", b"", b"head", b"", b"", b"blob", b"",
                           b"tree", b"new", b"other\trefs/heads/updates"]
        with self.assertRaisesRegex(RuntimeError, "Concurrent"):
            cnb._advance(self.client, "switch", INDEX)
        self.assertFalse(any(call.args[1] == "push" for call in git.call_args_list))
        self.open.assert_not_called()

    @patch.object(cnb, "git")
    def test_existing_branch_verifies_original_format_without_push(self, git):
        original = json.dumps(INFO, indent=2).encode() + b"\n"
        git.side_effect = [b"", b"", b"head", b"100644 blob abcd\tswitch.json",
                           str(len(original)).encode(), original, b"head\trefs/heads/updates"]
        self.replay(original)
        cnb._advance(self.client, "switch", INDEX)
        self.assertFalse(any(call.args[1] == "push" for call in git.call_args_list))
        self.open.assert_called_once()


class DualScreenTests(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.root = Path(directory.name)
        self.client = cnb.AndroidDsClient("offline")
        self.info = dict(INFO, platform="android-ds", versionName="0.2.0", versionCode=44,
                         tag="android-ds-v0.2.0-c44", file="OpenPAL4-Android-DS-0.2.0-c44.apk")
        self.index = self.root / "latest.json"
        self.index.write_bytes(json.dumps(self.info).encode())
        (self.root / self.info["file"]).write_bytes(PAYLOAD)

    def test_separate_routes_and_channel(self):
        self.assertEqual(self.client.remote, "https://cnb.cool/PalmMuse/OpenPAL4DS.git")
        self.assertEqual(self.client.api_root, "https://api.cnb.cool/PalmMuse/OpenPAL4DS/-/")
        self.assertEqual(self.client.public_root, "https://cnb.cool/PalmMuse/OpenPAL4DS/-/")
        for client, channel in [(self.client, "android"), (cnb.Client("offline"), "android-ds")]:
            with self.assertRaisesRegex(ValueError, "repository"):
                cnb.publish_channel(client, channel, self.index, COMMIT)
        for bad in [dict(platform="android"), dict(tag="android-v0.2.0-c44"),
                    dict(file="OpenPAL4-Android-0.2.0-arm64-update.apk")]:
            with self.assertRaises(ValueError):
                cnb.manifest("android-ds", json.dumps(dict(self.info, **bad)).encode())

    def test_bootstrap_and_advance_only_after_verified_download(self):
        # Exercise real Git against an empty local bare repo, never CNB.
        repo = self.root / "remote.git"
        cnb.git(self.root, "init", "--bare", str(repo))
        self.client.remote = str(repo)
        self.client.api = Mock()
        self.client.upload = Mock()
        self.client.verify = Mock()
        tag = dict(name=self.info["tag"], commit=dict(sha=COMMIT))
        release = dict(tag_name=tag["name"], id="42", draft=False, prerelease=False, assets=[])
        attachments = [self.index, self.root / self.info["file"]]
        final = dict(release, assets=[dict(name=p.name, size=p.stat().st_size) for p in attachments])

        def publish():
            return cnb.publish_channel(self.client, "android-ds", self.index, COMMIT, [self.index], promote=True)

        self.client.api.side_effect = [None, None, release, tag, final]
        self.client.verify.side_effect = ValueError("bad download")
        with self.assertRaisesRegex(ValueError, "bad download"):
            publish()
        self.assertEqual(cnb.git(repo, "for-each-ref", cnb.REF), b"")
        self.assertEqual(self.client.api.call_args_list[2].args[1]["target_commitish"], COMMIT)
        self.assertEqual(self.client.upload.call_count, 2)
        self.client.verify.side_effect = None
        self.client.api.side_effect = [tag, final, tag, final, tag]
        publish()
        self.assertEqual(cnb.git(repo, "ls-tree", "--name-only", cnb.REF), b"android-ds.json\n")
        self.assertEqual(cnb.git(repo, "show", cnb.REF + ":android-ds.json"), self.index.read_bytes())
        self.assertEqual(self.client.verify.call_args.args[0], "git/raw/updates/android-ds.json")
        self.client.api.reset_mock()
        self.index.write_text(json.dumps(dict(self.info, releaseNotes="changed")))
        with self.assertRaisesRegex(ValueError, "same-version"):
            publish()
        self.client.api.assert_not_called()
        newer = dict(self.info, versionCode=45, tag="android-ds-v0.2.0-c45",
                     file="OpenPAL4-Android-DS-0.2.0-c45.apk")
        data = json.dumps(newer).encode()
        cnb._advance(self.client, "android-ds", data)
        self.assertEqual(cnb.git(repo, "show", cnb.REF + ":android-ds.json"), data)
        self.assertEqual(cnb.git(repo, "rev-list", "--count", cnb.REF).strip(), b"2")
        with self.assertRaisesRegex(ValueError, "downgrade"):
            cnb._advance(self.client, "android-ds", json.dumps(self.info).encode())


if __name__ == "__main__":
    unittest.main()
