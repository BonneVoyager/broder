#!/usr/bin/env python3
"""Original signed CRX3 fixtures. No extension code executes and no profile is used."""
import hashlib
import io
import json
import os
import pathlib
import stat
import struct
import subprocess
import tempfile
import unittest
import zipfile

ROOT = pathlib.Path(__file__).resolve().parents[2]


def varint(value):
    result = bytearray()
    while value > 127:
        result.append((value & 127) | 128)
        value >>= 7
    result.append(value)
    return bytes(result)


def field(number, data):
    return varint(number * 8 + 2) + varint(len(data)) + data


def identifier(key):
    return "".join(chr(ord("a") + n) for b in hashlib.sha256(key).digest()[:16] for n in (b >> 4, b & 15))


def archive(entries=None, manifest=None):
    if manifest is None:
        manifest = {
            "manifest_version": 3, "name": "Original package fixture", "version": "1.2.3",
            "permissions": ["storage", "activeTab"],
            "host_permissions": ["https://example.test/*", "file:///*", "<all_urls>"],
            "optional_permissions": ["nativeMessaging"],
            "optional_host_permissions": ["https://optional.test/*"],
        }
    buffer = io.BytesIO()
    with zipfile.ZipFile(buffer, "w", zipfile.ZIP_DEFLATED) as output:
        output.writestr("manifest.json", json.dumps(manifest))
        for name, value in entries or []:
            output.writestr(name, value)
    return buffer.getvalue()


class PackageTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.owner = tempfile.TemporaryDirectory(prefix="broder-package-tests-")
        cls.directory = pathlib.Path(cls.owner.name)
        cls.binary = cls.directory / "package-test"
        subprocess.run([
            "xcrun", "clang", "-fobjc-arc", "-fblocks", "-mmacosx-version-min=27.0",
            "-Wno-deprecated-declarations", "-DBRODER_EXTENSION_PACKAGE_TESTING=1",
            "-framework", "Foundation", "-framework", "Security", "-framework", "WebKit", "-lz",
            str(ROOT / "src/extension_package.m"), str(ROOT / "src/extension_patterns.m"), str(ROOT / "test/extensions/package_main.m"),
            "-o", str(cls.binary),
        ], check=True)
        cls.keys = {}
        for algorithm in ("rsa", "ec"):
            private = cls.directory / (algorithm + ".pem")
            public = cls.directory / (algorithm + ".der")
            if algorithm == "rsa":
                command = ["/usr/bin/openssl", "genrsa", "-out", str(private), "2048"]
            else:
                command = ["/usr/bin/openssl", "ecparam", "-name", "prime256v1", "-genkey", "-noout", "-out", str(private)]
            subprocess.run(command, check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            subprocess.run(["/usr/bin/openssl", "pkey", "-in", str(private), "-pubout", "-outform", "DER", "-out", str(public)],
                           check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            cls.keys[algorithm] = (private, public.read_bytes())

    @classmethod
    def tearDownClass(cls):
        cls.owner.cleanup()

    def setUp(self):
        self.owner = tempfile.TemporaryDirectory(dir=self.directory)
        self.work = pathlib.Path(self.owner.name)
        self.staging = self.work / "staging"

    def tearDown(self):
        self.owner.cleanup()

    def signed(self, payload=None, algorithm="rsa", claimed=None):
        private, public = self.keys[algorithm]
        signed_header = field(1, claimed if claimed is not None else hashlib.sha256(public).digest()[:16])
        if payload is None:
            payload = archive()
        message = b"CRX3 SignedData\0" + struct.pack("<I", len(signed_header)) + signed_header + payload
        signature = subprocess.run(["/usr/bin/openssl", "dgst", "-sha256", "-sign", str(private)],
                                   input=message, capture_output=True, check=True).stdout
        proof = field(1, public) + field(2, signature)
        header = field(2 if algorithm == "rsa" else 3, proof) + field(10000, signed_header)
        return b"Cr24" + struct.pack("<II", 3, len(header)) + header + payload

    def prepare(self, data, algorithm="rsa", expected=None, publisher=False, staging=None):
        package = self.work / "fixture.crx"
        package.write_bytes(data)
        result = subprocess.run([
            str(self.binary), "--publisher" if publisher else "--fixture", str(package),
            expected or identifier(self.keys[algorithm][1]), str(staging or self.staging),
        ], capture_output=True, text=True, timeout=15)
        self.assertIn(result.returncode, (0, 1), result.stderr)
        return result.returncode, json.loads(result.stdout)

    def rejected(self, data, **kwargs):
        code, result = self.prepare(data, **kwargs)
        self.assertEqual(code, 1, result)
        self.assertIn("error", result)
        self.assertFalse(self.staging.exists() and any(self.staging.iterdir()), result)

    def patterns(self, manifest, **options):
        request = self.work / 'patterns.json'
        request.write_text(json.dumps(dict(manifest=manifest, **options)))
        result = subprocess.run([str(self.binary), '--patterns', str(request)], capture_output=True, text=True, timeout=10)
        self.assertIn(result.returncode, (0, 1), result.stderr)
        return result.returncode, json.loads(result.stdout)

    def test_patterns_normalize_and_match_identically_during_review_and_restore(self):
        cases = [
            (['<all_urls>'], ['http://*/*', 'https://*/*'], ['http://example.test/', 'https://other.test/a', 'file:///secret', 'broder://settings/'], [True, True, False, False]),
            (['*://*.EXAMPLE.test/a*'], ['http://*.example.test/a*', 'https://*.example.test/a*'], ['https://example.test/abc', 'http://sub.example.test/a/b', 'https://example.test/other', 'https://example.test.evil/a'], [True, True, False, False]),
            (['https://BÜCHER.de/*', 'https://xn--bcher-kva.de/*'], ['https://xn--bcher-kva.de/*'], ['https://bücher.de/a', 'https://xn--bcher-kva.de/a', 'https://books.de/'], [True, True, False]),
            (['http://[::1]/*'], ['http://[::1]/*'], ['http://[::1]:8000/a', 'http://[::2]/a'], [True, False]),
            (['https://example.test/%2F*'], ['https://example.test/%2F*'], ['https://example.test/%2Ffile', 'https://example.test/elsewhere'], [True, False]),
        ]
        for raw, normalized, urls, matches in cases:
            with self.subTest(patterns=raw):
                manifest = {'host_permissions': raw}
                for background in (False, True):
                    code, result = self.patterns(manifest, reviewed=raw, urls=urls, background=background)
                    self.assertEqual(code, 0, result)
                    metadata = result['metadata']
                    self.assertEqual(metadata['grants'], normalized)
                    self.assertEqual(metadata['resolved'], normalized)
                    self.assertEqual(metadata['matches'], matches)

    def test_optional_excluded_and_non_web_patterns_never_become_grants(self):
        manifest = {
            'permissions': ['storage', 'https://legacy.test/*'],
            'host_permissions': ['file:///*', 'ftp://files.test/*'],
            'optional_permissions': ['https://optional-legacy.test/*'],
            'optional_host_permissions': ['https://optional.test/*'],
            'content_scripts': [{'matches': ['https://content.test/*'], 'exclude_matches': ['https://content.test/private/*']}],
        }
        code, result = self.patterns(manifest)
        self.assertEqual(code, 0, result)
        self.assertEqual(result['metadata']['grants'], ['https://legacy.test/*', 'https://content.test/*'])
        self.assertEqual(set(result['metadata']['optional']), {'https://optional.test/*', 'https://optional-legacy.test/*'})
        self.assertEqual(len(result['metadata']['warnings']), 2)
        for grants in (['file:///*'], ['ftp://files.test/*'], ['https://optional.test/*'], ['https://optional-legacy.test/*'], ['https://unrequested.test/*'], ['<all_urls>']):
            with self.subTest(reviewed=grants):
                code, result = self.patterns(manifest, reviewed=grants)
                self.assertEqual(code, 1, result)
                self.assertIn('error', result)

    def test_malformed_patterns_are_rejected_at_every_pattern_boundary(self):
        invalid = ['', 'https://example.test', 'https://user@example.test/*', 'https://example.test:443/*',
                   'https://bad*host/*', 'https://exa%6dple.test/*', 'https://example.test?query/*',
                   'https://example.test#fragment/*', 'https://example.test/\x00*',
                   'https://example.test/\n*', 'file://missing-path', 'broder://settings/*',
                   'https://' + 'a' * 1024 + '/*', True, None, {}]
        for pattern in invalid:
            variants = [
                {'host_permissions': [pattern]},
                {'optional_host_permissions': [pattern]},
                {'content_scripts': [{'matches': [pattern]}]},
                {'content_scripts': [{'matches': ['https://example.test/*'], 'exclude_matches': [pattern]}]},
            ]
            for manifest in variants:
                with self.subTest(manifest=manifest):
                    code, result = self.patterns(manifest)
                    self.assertEqual(code, 1, result)
                    self.assertIn('error', result)
            code, result = self.patterns({'host_permissions': ['https://example.test/*']}, reviewed=['https://example.test/*', pattern])
            self.assertEqual(code, 1, result)
            self.assertIn('error', result)
        for value in (None, {}, 'https://example.test/*', ['https://example.test/*'] * 2049):
            code, result = self.patterns({'host_permissions': value})
            self.assertEqual(code, 1, result)

    def test_signed_package_uses_the_shared_pattern_validation_and_normalization(self):
        manifest = {'manifest_version': 3, 'name': 'Patterns', 'version': '1',
                    'host_permissions': ['*://BÜCHER.de/*', 'https://xn--bcher-kva.de/*']}
        code, result = self.prepare(self.signed(archive(manifest=manifest)))
        self.assertEqual(code, 0, result)
        self.assertEqual(result['metadata']['grantableHostPermissions'], ['http://xn--bcher-kva.de/*', 'https://xn--bcher-kva.de/*'])
        import shutil
        shutil.rmtree(self.staging)
        manifest['optional_host_permissions'] = ['https://bad*host/*']
        self.rejected(self.signed(archive(manifest=manifest)))

    def test_rsa_and_ec_developer_proofs_extract_and_enumerate_permissions(self):
        for algorithm in ("rsa", "ec"):
            code, result = self.prepare(self.signed(algorithm=algorithm), algorithm=algorithm)
            self.assertEqual(code, 0, result)
            metadata = result["metadata"]
            self.assertEqual(metadata["id"], identifier(self.keys[algorithm][1]))
            self.assertFalse(metadata["publisherVerified"])
            self.assertEqual(metadata["permissions"], ["storage", "activeTab"])
            self.assertEqual(metadata["optionalPermissions"], ["nativeMessaging"])
            self.assertEqual(set(metadata["grantableHostPermissions"]),
                             {"https://example.test/*", "http://*/*", "https://*/*"})
            self.assertNotIn("https://optional.test/*", metadata["grantableHostPermissions"])
            self.assertTrue(any("file://" in warning for warning in metadata["warnings"]))
            self.assertTrue(any("nativeMessaging" in warning for warning in metadata["warnings"]))
            self.assertEqual(len(metadata["packageSHA256"]), 64)
            extracted = pathlib.Path(result["directory"])
            self.assertTrue(extracted.is_relative_to(self.staging))
            self.assertEqual(json.loads((extracted / "manifest.json").read_text())["manifest_version"], 3)

    def test_production_requires_store_publisher_even_with_valid_developer(self):
        self.rejected(self.signed(), publisher=True)

    def test_tampering_wrong_identity_unsigned_and_corrupt_headers(self):
        valid = self.signed()
        self.rejected(valid[:-1] + bytes([valid[-1] ^ 1]))
        self.rejected(valid, expected="a" * 32)
        self.rejected(self.signed(claimed=bytes(16)), expected="a" * 32)
        self.rejected(b"Cr24" + struct.pack("<II", 3, 0) + archive())
        self.rejected(b"Cr24" + struct.pack("<II", 2, 0) + archive())
        self.rejected(b"Cr24" + struct.pack("<II", 3, 0xffffffff) + archive())
        self.rejected(b"PK" + valid[2:])

    def test_signed_path_traversal_absolute_backslashes_and_symlinks(self):
        for path in ("../escaped", "/absolute", "dir/../../escaped", "dir\\escaped", "dir//empty", "./dot", "file:scheme"):
            self.rejected(self.signed(archive([(path, b"unsafe")])))
        symlink = zipfile.ZipInfo("link")
        symlink.create_system = 3
        symlink.external_attr = (stat.S_IFLNK | 0o777) << 16
        self.rejected(self.signed(archive([(symlink, b"../../escaped")])))
        self.assertFalse((self.work / "escaped").exists())

    def test_duplicate_case_collisions_and_parent_file_conflicts(self):
        self.rejected(self.signed(archive([("Name.js", b"a"), ("name.js", b"b")])))
        self.rejected(self.signed(archive([("dir", b"file"), ("dir/child.js", b"child")])))
        self.rejected(self.signed(archive([("same.js", b"a"), ("same.js", b"b")])))

    def test_encryption_crc_disagreement_truncation_and_expansion_limits(self):
        payload = bytearray(archive())
        central = payload.index(b"PK\x01\x02")
        payload[6:8] = struct.pack("<H", struct.unpack_from("<H", payload, 6)[0] | 1)
        payload[central+8:central+10] = struct.pack("<H", struct.unpack_from("<H", payload, central+8)[0] | 1)
        self.rejected(self.signed(bytes(payload)))
        payload = bytearray(archive())
        payload[14] ^= 1
        self.rejected(self.signed(bytes(payload)))
        payload = bytearray(archive())
        central = payload.index(b"PK\x01\x02")
        payload[14] ^= 1
        payload[central+16] ^= 1
        self.rejected(self.signed(bytes(payload)))
        self.rejected(self.signed(archive()[:-8]))
        self.rejected(self.signed(archive([("bomb.txt", b"0" * (2 * 1024 * 1024))])))
        self.rejected(self.signed(archive([(f"entries/{index}", b"") for index in range(8193)])))

    def test_manifest_version_permissions_and_resources_are_validated(self):
        for manifest in (
            {"manifest_version": 2, "name": "Old", "version": "1"},
            {"manifest_version": True, "name": "Boolean", "version": "1"},
            {"manifest_version": 3, "name": "Version", "version": "01.0"},
            {"manifest_version": 3, "name": "Permission", "version": "1", "permissions": [True]},
            {"manifest_version": 3, "name": "Worker", "version": "1", "background": {"service_worker": "../worker.js"}},
            {"manifest_version": 3, "name": "Missing", "version": "1", "background": {"service_worker": "missing.js"}},
            {"manifest_version": 3, "name": "Host", "version": "1", "host_permissions": ["https://user@example.test/*"]},
        ):
            self.rejected(self.signed(archive(manifest=manifest)))

    def test_localized_metadata_and_unknown_permission_warning(self):
        manifest = {"manifest_version": 3, "name": "__MSG_name__", "version": "1", "description": "__MSG_description__",
                    "default_locale": "en", "permissions": ["fontSettings"], "action": {"default_popup": ""}}
        messages = {"Name": {"message": "Localized fixture"}, "description": {"message": "Localized description"}}
        code, result = self.prepare(self.signed(archive([("_locales/en/messages.json", json.dumps(messages)), ("assets/żółw.txt", "utf8")], manifest)))
        self.assertEqual(code, 0, result)
        self.assertEqual(result["metadata"]["name"], "Localized fixture")
        self.assertEqual(result["metadata"]["description"], "Localized description")
        self.assertTrue(any("fontSettings" in warning for warning in result["metadata"]["warnings"]))
        import shutil
        shutil.rmtree(self.staging)
        self.rejected(self.signed(archive(manifest=manifest)))
        manifest["default_locale"] = "../en"
        self.rejected(self.signed(archive(manifest=manifest)))
        manifest.update(name="Fixture", description="")
        code, result = self.prepare(self.signed(archive(manifest=manifest)))
        self.assertEqual(code, 0, result)
        self.assertEqual(result["metadata"]["description"], "")

    def test_stage_root_symlink_and_world_writable_are_refused(self):
        real = self.work / "real"
        real.mkdir()
        linked = self.work / "linked"
        linked.symlink_to(real, target_is_directory=True)
        self.rejected(self.signed(), staging=linked)
        os.chmod(real, 0o777)
        self.rejected(self.signed(), staging=real)
        self.assertEqual(list(real.iterdir()), [])

    def test_store_listing_and_redirect_allowlists(self):
        extension_id = identifier(self.keys["rsa"][1])
        valid = (
            extension_id,
            f"https://chromewebstore.google.com/detail/original-fixture/{extension_id}",
            f"https://chromewebstore.google.com/detail/original-fixture/{extension_id}?hl=en",
            f"https://chrome.google.com/webstore/detail/original-fixture/{extension_id}",
        )
        for source in valid:
            result = subprocess.run([str(self.binary), "--id", source], capture_output=True, text=True, check=True)
            self.assertEqual(result.stdout.strip(), extension_id)
        for source in (
            extension_id.upper(), "z" * 32,
            f"http://chromewebstore.google.com/detail/name/{extension_id}",
            f"https://chromewebstore.google.com.evil.test/detail/name/{extension_id}",
            f"https://user@chromewebstore.google.com/detail/name/{extension_id}",
            f"https://chromewebstore.google.com:444/detail/name/{extension_id}",
            f"https://chromewebstore.google.com/detail/name/{extension_id}/extra",
            f"https://chromewebstore.google.com/detail/name/{extension_id}#fragment",
            f"https://chromewebstore.google.com/detail/%2f../{extension_id}",
            f"https://chromewebstore.google.com/detail/../{extension_id}",
            f"https://chromewebstore.google.com/detail/./{extension_id}",
        ):
            self.assertEqual(subprocess.run([str(self.binary), "--id", source], capture_output=True).returncode, 1)
        allowed = ("https://clients2.google.com/service/update2/crx?x=sample",
                   "https://clients2.googleusercontent.com/crx/blobs/example/package.crx")
        refused = ("http://clients2.google.com/service/update2/crx",
                   "https://clients2.google.com.evil.test/service/update2/crx",
                   "https://evil.googleusercontent.com/crx/blobs/package.crx",
                   "https://user@clients2.googleusercontent.com/crx/blobs/package.crx",
                   "https://clients2.googleusercontent.com/other/package.crx")
        for source in allowed:
            self.assertEqual(subprocess.run([str(self.binary), "--download-url", source], capture_output=True).returncode, 0)
        for source in refused:
            self.assertEqual(subprocess.run([str(self.binary), "--download-url", source], capture_output=True).returncode, 1)

    def test_unicode_listing_names_preserve_strict_origin_and_path_boundaries(self):
        extension_id = "nmgcefdhjpjefhgcpocffdlibknajbmj"
        from urllib.parse import quote
        for slug in ("mymind-—-an-extension-for", "żółw-日本語", "cafe\u0301", "bookmark-🧠"):
            for name in (slug, quote(slug, safe="-")):
                for base in ("https://chromewebstore.google.com/detail", "https://chrome.google.com/webstore/detail"):
                    with self.subTest(slug=name, base=base):
                        result = subprocess.run([str(self.binary), "--id", f"{base}/{name}/{extension_id}?hl=en-US"], capture_output=True, text=True)
                        self.assertEqual(result.returncode, 0, result.stderr)
                        self.assertEqual(result.stdout.strip(), extension_id)
        for name in ("%2F", "%5C", "%252F", "%2E", "%2E%2E", "%00", "%0A", "%C0%AF", "%FF", "%GG", "name%3Fquery", "name%23fragment", "name%20space"):
            with self.subTest(rejected=name):
                result = subprocess.run([str(self.binary), "--id", f"https://chromewebstore.google.com/detail/{name}/{extension_id}"], capture_output=True)
                self.assertEqual(result.returncode, 1)

    def test_cancellation_finishes_once_without_staging_package(self):
        result = subprocess.run([str(self.binary), "--cancel", "eimadpbcbfnmbkopoojfekhnkhdbieeh", str(self.staging)],
                                capture_output=True, text=True, timeout=15)
        self.assertEqual(result.returncode, 1, result.stderr)
        self.assertEqual(len(result.stdout.splitlines()), 1)
        self.assertIn("cancel", json.loads(result.stdout)["error"].lower())
        self.assertFalse(self.staging.exists() and any(self.staging.iterdir()))


if __name__ == "__main__":
    unittest.main()
