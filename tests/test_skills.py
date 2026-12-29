#!/usr/bin/env python3
"""skills-install and the skill-library script, offline, in a temporary home."""
import json
import os
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent


class Skills(unittest.TestCase):
    def setUp(self):
        self.tmp = Path(tempfile.mkdtemp())
        self.addCleanup(shutil.rmtree, self.tmp)
        self.repo, self.home = self.tmp / 'repo', self.tmp / 'home'
        (self.home / '.goat2').mkdir(parents=True)
        shutil.copytree(REPO / 'skills/core', self.repo / 'skills/core')
        (self.repo / 'bin').mkdir()
        shutil.copy(REPO / 'bin/skills-install', self.repo / 'bin')
        upstream = self.tmp / 'upstream'
        self.skill(upstream / 'pack/remote', 'remote', '>\n  Tune Postgres\n  indexes.')
        (upstream / 'LICENSE').write_text('MIT')
        for args in (['init', '-q'], ['add', '.'], ['-c', 'user.name=t', '-c', 'user.email=t@t', 'commit', '-qm', 'x']):
            subprocess.run(['git', '-C', upstream, *args], check=True)
        ref = subprocess.check_output(['git', '-C', upstream, 'rev-parse', 'HEAD'], text=True).strip()
        self.skill(self.repo / 'skills/bank/local', 'local', 'Write migrations.')
        self.manifest = {'sets': {'db': 'Databases', 'process': 'Work'}, 'core': ['skill-library', 'local'], 'skills': [
            {'name': 'skill-library', 'sets': ['process'], 'path': 'skills/core/skill-library'},
            {'name': 'local', 'sets': ['db'], 'path': 'skills/bank/local'},
            {'name': 'remote', 'sets': ['db'], 'upstream': 'https://example.invalid/up', 'subpath': 'pack/remote', 'ref': ref}]}
        self.env = {'PATH': os.environ['PATH'], 'HOME': str(self.home), 'GIT_CONFIG_COUNT': '1',
                    'GIT_CONFIG_KEY_0': f'url.file://{upstream}.insteadOf', 'GIT_CONFIG_VALUE_0': 'https://example.invalid/up'}

    @staticmethod
    def skill(folder, name, description):
        folder.mkdir(parents=True)
        (folder / 'SKILL.md').write_text(f'---\nname: {name}\ndescription: {description}\n---\nBody of {name}\n')

    def install(self, *args):
        (self.repo / 'skills/manifest.json').write_text(json.dumps(self.manifest))
        return subprocess.run([sys.executable, self.repo / 'bin/skills-install', *args], env=self.env, capture_output=True, text=True)

    def find(self, *args):
        script = self.home / '.goat2/skills/skill-library/scripts/skills.py'
        return subprocess.run([sys.executable, script, *args], env=self.env, capture_output=True, text=True)

    def test_install_search_and_use(self):
        done = self.install()
        self.assertEqual(done.returncode, 0, done.stderr)
        self.assertIn('db (2): Databases', self.find().stdout)
        self.assertIn('remote [db]: Tune Postgres indexes.', self.find('db').stdout)
        self.assertTrue(self.find('migration').stdout.startswith('local'))
        self.assertIn('Body of remote', self.find('use', 'remote').stdout)
        self.assertEqual((self.home / '.local/share/skill-library/skills/remote/LICENSE').read_text(), 'MIT')
        for args in (('use', '../local'), ('use',), ('zzz',)):
            self.assertEqual(self.find(*args).returncode, 1)

    def test_update_prunes_and_keeps_own_skills(self):
        own = self.home / '.goat2/skills/local'
        self.skill(own, 'local', 'Mine.')
        self.assertIn('kept your own', self.install().stdout)
        self.manifest['core'] = ['skill-library']
        self.manifest['skills'].pop()
        self.assertEqual(self.install().returncode, 0)
        self.assertFalse((self.home / '.local/share/skill-library/skills/remote').exists())
        self.assertFalse(own.is_symlink())
        self.assertNotIn('remote', self.find('db').stdout)

    def test_rerun_only_replaces_wrong_links(self):
        self.install()
        good, wrong = (self.home / '.goat2/skills' / name for name in ('skill-library', 'local'))
        target, before = os.readlink(wrong), good.lstat()
        wrong.unlink()
        wrong.symlink_to(self.home / 'missing')
        self.assertEqual(self.install().returncode, 0)
        self.assertEqual((good.lstat().st_ino, good.lstat().st_mtime_ns), (before.st_ino, before.st_mtime_ns))
        self.assertEqual(os.readlink(wrong), target)

    def test_failed_fetch_is_reported(self):
        self.manifest['skills'][2]['ref'] = '0' * 40
        done = self.install()
        self.assertEqual(done.returncode, 1)
        self.assertIn('Could not fetch: remote', done.stderr)
        self.assertIn('local', self.find('db').stdout)

    def test_bad_manifest_changes_nothing(self):
        self.manifest['skills'][1]['sets'] = ['nope']
        self.assertEqual(self.install().returncode, 1)
        self.assertFalse((self.home / '.local').exists())

    def test_repository_manifest_is_valid(self):
        subprocess.run([REPO / 'bin/skills-install', '--check'], check=True, stdout=subprocess.DEVNULL)


if __name__ == '__main__':
    unittest.main()
