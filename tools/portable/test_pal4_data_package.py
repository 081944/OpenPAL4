import hashlib
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch
import zipfile
import pal4_data_package
from pal4_data_package import DIRS, UI_PREFIX, UI_REQUIRED, build, verify

# Fixed one-member archives, not hashes derived from the writer under test.
TEST_AUDIO = {
    'gamedata/music.cpk': 'be021a1ae699063e5fd5d80e73941eca4fb2f42b932d3d1975271b20fe2c1396',
    'gamedata/palsound.cpk': '81a3b829dd36877a4c0a07370ddc3c92d6184a43fff2a83c3ec36a49a5234091',
}


class StockManifest(unittest.TestCase):
    def test_original_manifest_has_85_canonical_sha256_entries(self):
        manifest = pal4_data_package.ORIGINAL_CPK_SHA256
        self.assertEqual([sum(n.count('/') == depth for n in manifest) for depth in (1, 2, 3)],
                         [12, 34, 39])
        for name, digest in manifest.items():
            self.assertRegex(name, r'^gamedata/(?:palworld/(?:combatworld/)?)?[a-z0-9]+\.cpk$')
            self.assertRegex(digest, r'^[0-9a-f]{64}$')
        self.assertEqual(pal4_data_package.AUDIO_CPK_SHA256.keys(), TEST_AUDIO.keys())
        self.assertTrue(manifest.keys().isdisjoint(TEST_AUDIO))


def fixture_path(game, relative):
    if relative.count('/') == 1:
        return game / 'gamedata' / Path(relative).name.upper()
    return game / relative.replace('/palworld/', '/PALWorld/').replace('/combatworld/', '/CombatWorld/')


class Smoke(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.base = Path(self.tmp.name)
        self.game = self.base / 'original'
        self.data = self.game / 'gamedata'
        self.data.mkdir(parents=True)
        for name in (*DIRS, 'PALSound'):
            (self.data / name).mkdir()
            leaf = {'Music': 'ok.smp', 'PALSound': 'ok.wav'}.get(name, 'ok.bin')
            (self.data / name / leaf).write_bytes(name.encode())
        audio = patch.dict(pal4_data_package.AUDIO_CPK_SHA256, TEST_AUDIO, clear=True)
        audio.start()
        self.addCleanup(audio.stop)
        # Keep the production path set intact, replacing only the hashes with
        # hashes of tiny fixtures. This exercises every required CPK path.
        fixture_hashes = {}
        for relative in pal4_data_package.ORIGINAL_CPK_SHA256:
            path = fixture_path(self.game, relative)
            path.parent.mkdir(parents=True, exist_ok=True)
            payload = relative.encode('utf-8')
            path.write_bytes(payload)
            fixture_hashes[relative] = hashlib.sha256(payload).hexdigest()
        self.hash_patch = patch.dict(pal4_data_package.ORIGINAL_CPK_SHA256, fixture_hashes, clear=True)
        self.hash_patch.start()
        self.addCleanup(self.hash_patch.stop)
        s = self.game / 'save'
        s.mkdir()
        (s / '0.DAT').write_bytes(b'an actual game save fixture')
        (s / '0.PNG').write_bytes(b'paired preview')
        (s / '1.PNG').write_bytes(b'unpaired preview')
        (s / 'password.txt').write_text('must not include')
        self.pack = self.base / 'test.pal4data'

    def test_default_is_resource_only(self):
        count, saves = build(self.game, self.pack)
        self.assertEqual(saves, 0)
        self.assertEqual(verify(self.pack), (count, 0))
        with zipfile.ZipFile(self.pack) as z:
            self.assertEqual(z.namelist()[0], 'manifest.tsv')
            self.assertTrue(all(not n.startswith('save/') for n in z.namelist()))
            self.assertTrue(all(m.compress_type == zipfile.ZIP_STORED for m in z.infolist()))
            for folder in ('Music', 'PALSound'):
                name = 'gamedata/' + folder
                self.assertFalse(any(n.startswith(name + '/') for n in z.namelist()))
                self.assertEqual(hashlib.sha256(z.read(name+'.cpk')).hexdigest(), TEST_AUDIO[name.lower()+'.cpk'])
                self.assertTrue((self.data / folder).is_dir())
                self.assertFalse((self.data / (folder+'.cpk')).exists())

    def test_canonical_archives_can_be_repacked_but_not_modified(self):
        build(self.game, self.pack)
        extracted = self.base / 'extracted'
        verify(self.pack, extracted)
        # Old Android roots retain loose files and precreated empty directories.
        for family in ('Music', 'PALSound'):
            (extracted / 'gamedata' / family).mkdir(exist_ok=True)
        (extracted / 'gamedata/Music/untouched.smp').write_bytes(b'old')
        copy = self.base / 'copy.pal4data'
        build(extracted, copy)
        self.assertEqual((extracted / 'gamedata/Music/untouched.smp').read_bytes(), b'old')
        with zipfile.ZipFile(copy) as z:
            self.assertFalse(any(n.startswith(('gamedata/Music/', 'gamedata/PALSound/')) for n in z.namelist()))
        with zipfile.ZipFile(copy) as z:
            for key, expected in TEST_AUDIO.items():
                name = next(n for n in z.namelist() if n.casefold() == key)
                self.assertEqual(hashlib.sha256(z.read(name)).hexdigest(), expected)
        target = extracted / 'gamedata/Music.cpk'
        target.write_bytes(b'not the canonical archive')
        with self.assertRaisesRegex(ValueError, 'SHA-256.*Music.cpk'):
            build(extracted, self.base / 'tampered.pal4data')

    def test_audio_tamper_rejected_even_with_fresh_manifest(self):
        build(self.game, self.pack)
        with zipfile.ZipFile(self.pack) as z:
            entries = [(n, z.read(n)) for n in z.namelist()[1:]]
        self.write_legacy([(n, b'changed' if n == 'gamedata/Music.cpk' else b) for n,b in entries])
        with self.assertRaisesRegex(ValueError, 'SHA-256.*Music.cpk'):
            verify(self.base / 'legacy.pal4data')
        (self.data / 'Music/ok.smp').write_bytes(b'music')
        self.pack.unlink()
        self.assert_rejected('gamedata/Music.cpk', hash_failure=True)

    def test_cancel_during_audio_readback_removes_private_stage(self):
        def cancel(label, *_):
            if 'PALSound.cpk（2/2）' in label:
                raise InterruptedError('cancelled')
        with self.assertRaises(InterruptedError):
            build(self.game, self.pack, progress=cancel)
        self.assertFalse(self.pack.exists())
        self.assertEqual(list(self.base.glob('.openpal4-*')), [])

    def test_gamepatch_palsound_fallback_uses_the_same_archive(self):
        patch_dir = self.game / 'gamepatch/gamedata'
        patch_dir.mkdir(parents=True)
        (self.data/'PALSound').rename(patch_dir/'PALSound')
        count, _ = build(self.game, self.pack)
        self.assertEqual(verify(self.pack), (count, 0))

    def test_opt_in_and_local_extraction_requires_separate_opt_in(self):
        count, saves = build(self.game, self.pack, True)
        self.assertEqual(saves, 1)
        out = self.base / 'PAL4'
        self.assertEqual(verify(self.pack, out), (count, 1))
        self.assertFalse((out / 'save').exists())
        with self.assertRaises(FileExistsError):
            verify(self.pack, out)
        out = self.base / 'PAL4-2'
        verify(self.pack, out, True)
        self.assertEqual((out / 'save' / '0.dat').read_bytes(), (self.game / 'save' / '0.DAT').read_bytes())
        self.assertEqual({p.name for p in (out / 'save').iterdir()}, {'0.dat', '0.png'})

    def test_explicit_custom_save_directory(self):
        custom = self.base / 'portable-save'
        custom.mkdir()
        (custom / '5.dat').write_bytes(b'custom')
        build(self.game, self.pack, True, custom)
        with zipfile.ZipFile(self.pack) as z:
            self.assertEqual(z.read('save/5.dat'), b'custom')
            self.assertNotIn('save/0.dat', z.namelist())

    def test_save_only_from_game_root_without_resources_and_extract(self):
        import shutil
        shutil.rmtree(self.data)
        package = self.base / 'only.pal4save'
        self.assertEqual(pal4_data_package.build_saves(self.game, package), (2, 1))
        with zipfile.ZipFile(package) as z:
            self.assertEqual(z.namelist(), ['manifest.tsv', 'save/0.dat', 'save/0.png'])
            self.assertTrue(z.read('manifest.tsv').startswith(b'OPENPAL4-SAVE-1\n'))
            self.assertTrue(all(m.compress_type == zipfile.ZIP_STORED for m in z.infolist()))
        out = self.base / 'save-extract'
        self.assertEqual(verify(package, out), (2, 1))
        self.assertEqual((out / 'save/0.dat').read_bytes(), b'an actual game save fixture')

    def test_save_only_numeric_slot_pairing_and_duplicate_rejection(self):
        folder = self.base / 'custom'
        folder.mkdir()
        (folder / '001.dat').write_bytes(b'save')
        (folder / '1.png').write_bytes(b'preview')
        output = self.base / 'custom.pal4save'
        self.assertEqual(pal4_data_package.build_saves(folder, output), (2, 1))
        self.assertEqual(verify(output), (2, 1))
        with zipfile.ZipFile(output) as z:
            self.assertEqual(z.namelist(), ['manifest.tsv', 'save/1.dat', 'save/1.png'])
        (folder / '1.dat').write_bytes(b'duplicate')
        with self.assertRaisesRegex(ValueError, '编号重复'):
            pal4_data_package.build_saves(folder, self.base / 'duplicate.pal4save')
        (folder / '1.dat').unlink()
        (folder / '001.dat').write_bytes(b'')
        with self.assertRaisesRegex(ValueError, '文件大小'):
            pal4_data_package.build_saves(folder, self.base / 'empty.pal4save')

    def test_full_package_pairs_numeric_slots_and_writes_canonical_names(self):
        folder = self.game / 'save'
        (folder / '0001.DAT').write_bytes(b'one')
        (folder / '01.BMP').write_bytes(b'bitmap')
        (folder / '009.png').write_bytes(b'unpaired')
        count, saves = build(self.game, self.pack, True)
        self.assertEqual(saves, 2)
        self.assertEqual(verify(self.pack), (count, saves))
        with zipfile.ZipFile(self.pack) as z:
            self.assertEqual([n for n in z.namelist() if n.startswith('save/')],
                             ['save/0.dat', 'save/0.png', 'save/1.bmp', 'save/1.dat', 'save/1.png'])
            self.assertEqual(z.read('save/1.dat'), b'one')
            self.assertEqual(z.read('save/1.png'), b'unpaired preview')
        self.assertTrue((folder / '0001.DAT').exists())

    def test_full_package_rejects_ambiguous_slots_and_empty_saves(self):
        folder = self.game / 'save'
        for filename in ('00.dat', '000.png'):
            with self.subTest(filename=filename):
                alias = folder / filename
                alias.write_bytes(b'duplicate')
                with self.assertRaisesRegex(ValueError, '编号重复'):
                    build(self.game, self.pack, True)
                self.assertFalse(self.pack.exists())
                alias.unlink()
        (folder / '0002.dat').write_bytes(b'')
        with self.assertRaisesRegex(ValueError, '文件大小'):
            build(self.game, self.pack, True)
        self.assertFalse(self.pack.exists())

    def test_full_package_validation_accepts_legacy_padding_but_not_duplicate_aliases(self):
        names = [n for n, _, _ in pal4_data_package.source_files(self.game)]
        names.extend(['save/0002.dat', 'save/2.png'])
        pal4_data_package.validate_names(names)
        for alias in ('save/02.dat', 'save/002.png'):
            with self.subTest(alias=alias), self.assertRaisesRegex(ValueError, '编号重复'):
                pal4_data_package.validate_names(names + [alias])

    def test_legacy_packed_sound_package_remains_extractable(self):
        entries = [(n, p.read_bytes()) for n,p,_ in pal4_data_package.source_files(self.game)
                   if not n.casefold().startswith('gamedata/palsound/')]
        entries.append(('gamedata/PALSound.cpk', b'packed'))
        legacy = self.write_legacy(entries)
        out = self.base / 'legacy-output'
        self.assertEqual(verify(legacy, out), (len(entries), 0))
        self.assertEqual((out / 'gamedata' / 'PALSound.cpk').read_bytes(), b'packed')

    def test_loose_audio_still_extracts_and_mixed_duplicates_are_rejected(self):
        entries = [(n, p.read_bytes()) for n,p,_ in pal4_data_package.source_files(self.game)]
        out = self.base / 'legacy-output'
        self.assertEqual(verify(self.write_legacy(entries), out), (len(entries), 0))
        self.assertEqual((out / 'gamedata/Music/ok.smp').read_bytes(), b'Music')
        self.assertEqual((out / 'gamedata/PALSound/ok.wav').read_bytes(), b'PALSound')
        for key in ('Music','PALSound'):
            with self.assertRaisesRegex(ValueError, key):
                verify(self.write_legacy(entries + [('gamedata/'+key+'.cpk',b'duplicate')]))

    def write_legacy(self, entries):
        legacy = self.base / 'legacy.pal4data'
        manifest = 'OPENPAL4-DATA-1\n' + ''.join(
            f'{len(data)}\t{hashlib.sha256(data).hexdigest()}\t{name}\n'
            for name, data in entries)
        with zipfile.ZipFile(legacy, 'w', compression=zipfile.ZIP_STORED) as z:
            z.writestr('manifest.tsv', manifest)
            for name, data in entries:
                z.writestr(name, data)
        return legacy

    def test_corrupt_payload_hash_and_no_leftover(self):
        build(self.game, self.pack)
        corrupt = self.base / 'corrupt.pal4data'
        with zipfile.ZipFile(self.pack) as old, zipfile.ZipFile(corrupt, 'w') as new:
            for n in old.namelist():
                b = old.read(n)
                new.writestr(n, b'0' * len(b) if n == 'gamedata/ui.cpk' else b)
        out = self.base / 'output'
        with self.assertRaisesRegex(ValueError, 'SHA-256'):
            verify(corrupt, out)
        self.assertFalse(out.exists())
        self.assertEqual(list(self.base.glob('.openpal4-*')), [])

    def test_missing_resource_output_untouched(self):
        (self.data / 'UI.CPK').unlink()
        self.assert_rejected('gamedata/ui.cpk')

    def assert_rejected(self, relative, *, hash_failure=False):
        with self.assertRaises(ValueError) as caught:
            build(self.game, self.pack)
        message = str(caught.exception).casefold().replace('\\', '/')
        self.assertIn(relative.casefold(), message)
        for term in ('steam', 'wegame', '方块游戏', '修复'):
            self.assertIn(term, message)
        if hash_failure:
            self.assertIn('sha-256', message)
        self.assertFalse(self.pack.exists())
        self.assertEqual(list(self.base.glob('.openpal4-*')), [])

    def test_missing_nested_cpk_is_rejected(self):
        relative = next(n for n in pal4_data_package.ORIGINAL_CPK_SHA256
                        if n.count('/') > 1)
        fixture_path(self.game, relative).unlink()
        self.assert_rejected(relative)

    def test_extra_cpk_is_rejected(self):
        for relative in ('gamedata/extra.cpk', 'gamedata/palsound.cpk',
                         'gamedata/palworld/extra.cpk', 'gamedata/mods/extra.CPK'):
            with self.subTest(relative=relative):
                path = fixture_path(self.game, relative)
                path.parent.mkdir(parents=True, exist_ok=True)
                path.write_bytes(b'extra')
                try:
                    self.assert_rejected(relative)
                finally:
                    path.unlink()

    def test_same_size_tampering_is_rejected(self):
        paths = pal4_data_package.ORIGINAL_CPK_SHA256
        for relative in (next(n for n in paths if n.count('/') == depth) for depth in (1, 2, 3)):
            with self.subTest(relative=relative):
                path = fixture_path(self.game, relative)
                original = path.read_bytes()
                path.write_bytes(bytes([original[0] ^ 1]) + original[1:])
                try:
                    self.assert_rejected(relative, hash_failure=True)
                finally:
                    path.write_bytes(original)

    def test_cpk_changed_after_first_pass_cannot_be_published(self):
        target = self.data / 'UI.CPK'
        changed = False

        def mutate(label, done, total):
            nonlocal changed
            if not changed and done > total // 2:
                target.write_bytes(b'x' * target.stat().st_size)
                changed = True

        with self.assertRaisesRegex(ValueError, 'SHA-256.*ui.cpk'):
            build(self.game, self.pack, progress=mutate)
        self.assertFalse(self.pack.exists())
        self.assertEqual(list(self.base.glob('.openpal4-*')), [])

    def test_no_overwrite_existing_archive(self):
        self.pack.write_bytes(b'prior')
        with self.assertRaises(FileExistsError):
            build(self.game, self.pack)
        self.assertEqual(self.pack.read_bytes(), b'prior')

    def test_generated_ui_is_optional_but_must_be_complete_if_present(self):
        ui = self.base / 'deployed-ui'
        ui.mkdir()
        (ui / 'sprites.txt').write_text('incomplete')
        with self.assertRaisesRegex(ValueError, 'MainWindow'):
            build(self.game, self.pack, ui_dir=ui)
        for member in UI_REQUIRED:
            file = ui / member
            file.parent.mkdir(parents=True, exist_ok=True)
            file.write_bytes(member.encode())
        count, saves = build(self.game, self.pack, ui_dir=ui)
        with zipfile.ZipFile(self.pack) as z:
            self.assertEqual(z.read(UI_PREFIX+'layouts/MainWindow.rml'), b'layouts/MainWindow.rml')
        self.assertEqual(verify(self.pack), (count, 0))

    def test_reject_traversal_zip(self):
        zpath = self.base / 'bad.pal4data'
        name = 'gamedata/PALWorld/../../save/0.dat'
        payload = b'a'
        with zipfile.ZipFile(zpath, 'w') as z:
            z.writestr('manifest.tsv', f'OPENPAL4-DATA-1\n1\t{hashlib.sha256(payload).hexdigest()}\t{name}\n')
            z.writestr(name, payload)
        with self.assertRaises(ValueError):
            verify(zpath)


if __name__ == '__main__':
    unittest.main()
