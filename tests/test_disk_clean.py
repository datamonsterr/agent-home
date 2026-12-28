"""Unit tests for bin/disk-clean selection logic. Run: python3 -m unittest tests/test_disk_clean.py"""

import importlib.machinery
import importlib.util
import os
from pathlib import Path
import subprocess
import tempfile
import time
import unittest

ROOT = Path(__file__).resolve().parent.parent
_loader = importlib.machinery.SourceFileLoader('disk_clean', str(ROOT / 'bin' / 'disk-clean'))
_spec = importlib.util.spec_from_loader('disk_clean', _loader)
dc = importlib.util.module_from_spec(_spec)
_loader.exec_module(dc)

TAG = b'Signature: 8a477f597d28d172789f06886806bc55\n'


def cargo_target(d):
    d.mkdir(parents=True)
    (d / 'CACHEDIR.TAG').write_bytes(TAG)
    (d / 'debug').mkdir()
    (d / 'debug' / 'blob').write_bytes(b'x' * 10000)
    return d


def git(cwd, *args):
    subprocess.run(['git', *args], cwd=cwd, check=True, capture_output=True,
                   env={**os.environ, 'GIT_AUTHOR_NAME': 't', 'GIT_AUTHOR_EMAIL': 't@t',
                        'GIT_COMMITTER_NAME': 't', 'GIT_COMMITTER_EMAIL': 't@t'})


class Decide(unittest.TestCase):
    def item(self, age_h):
        it = dc.Item('cargo', '/x/target')
        it.mtime = 1_000_000 - age_h * 3600
        return it

    def test_idle_is_removed(self):
        self.assertEqual(dc.decide(self.item(7), 1_000_000, 6, False)[0], 'remove')

    def test_recent_is_kept(self):
        self.assertEqual(dc.decide(self.item(5), 1_000_000, 6, False)[0], 'keep')

    def test_in_use_always_wins(self):
        self.assertEqual(dc.decide(self.item(1000), 1_000_000, 6, True), ('keep', 'in use'))


class InUse(unittest.TestCase):
    def test_prefix_matching_is_per_path_component(self):
        paths = {'/w/a/target/debug/x.so'}
        self.assertTrue(dc.uses(paths, '/w/a'))
        self.assertFalse(dc.uses(paths, '/w/ab'))

    def test_process_scan_sees_an_open_file_of_another_process(self):
        with tempfile.TemporaryDirectory() as d:
            held = Path(d) / 'held'
            held.write_text('x')
            proc = subprocess.Popen(['sleep', '30'], cwd=d)
            try:
                time.sleep(0.2)
                self.assertTrue(dc.uses(dc.process_paths(), Path(d).resolve()))
            finally:
                proc.kill()
                proc.wait()

    def test_held_cargo_lock_is_busy(self):
        import fcntl
        with tempfile.TemporaryDirectory() as d:
            t = cargo_target(Path(d) / 'target')
            lock = t / 'debug' / '.cargo-lock'
            lock.write_text('')
            self.assertFalse(dc.cargo_lock_busy(t))
            with open(lock) as f:
                fcntl.flock(f, fcntl.LOCK_EX)
                self.assertTrue(dc.cargo_lock_busy(t))


class Discovery(unittest.TestCase):
    def test_finds_cargo_targets_and_node_modules_without_descending(self):
        with tempfile.TemporaryDirectory() as d:
            root = Path(d)
            cargo_target(root / 'a' / 'engine' / 'target')
            (root / 'a' / 'node_modules' / 'x' / 'node_modules').mkdir(parents=True)
            (root / 'b' / 'target').mkdir(parents=True)  # no CACHEDIR.TAG: not cargo's
            found = sorted((k, p.relative_to(root).as_posix()) for k, p in dc.find_build_dirs([root]))
            self.assertEqual(found, [('cargo', 'a/engine/target'), ('node', 'a/node_modules')])

    def test_worktree_command_removes_idle_build_output_only(self):
        with tempfile.TemporaryDirectory() as d:
            wt = Path(d) / 'wt'
            cargo_target(wt / 'target')
            (wt / 'src').mkdir()
            (wt / 'src' / 'main.rs').write_text('fn main(){}')
            dc.main(['worktree', str(wt)])
            self.assertFalse((wt / 'target').exists())
            self.assertTrue((wt / 'src' / 'main.rs').exists())


    def test_only_worktree_folders_lose_node_modules_without_full(self):
        from argparse import Namespace
        from unittest.mock import patch
        with tempfile.TemporaryDirectory() as d:
            root = Path(d)
            for checkout in ('app', 'app-worktrees/fix'):
                (root / checkout / '.git').mkdir(parents=True)
                (root / checkout / 'node_modules').mkdir()
            with patch.dict(os.environ, DISK_CLEAN_ROOTS=d, XDG_CACHE_HOME=str(root / 'cache')):
                def found(full):
                    items = dc.collect(Namespace(full=full), set(), time.time(), False)
                    return sorted(i.path.parent.relative_to(root).as_posix() for i in items)
                self.assertEqual(found(False), ['app-worktrees/fix'])
                self.assertEqual(found(True), ['app', 'app-worktrees/fix'])


class Audit(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        from unittest.mock import patch
        self.enterContext(patch.object(dc, 'HOME', self.root))

    def rows(self, processes=None):
        errors = []
        items = dc.audit_inventory([self.root], errors)
        self.assertEqual(errors, [])
        rows = dc.audit_rows(items, processes or {}, time.time() + 86400)
        return {Path(row['path']): row for row in rows}

    def test_build_and_activity(self):
        git(self.root, 'init')
        (self.root / '.gitignore').write_text('target/\n')
        target = cargo_target(self.root / 'target')
        row = self.rows()[target]
        self.assertEqual(row['verdict'], 'safe')
        self.assertGreater(row['reclaimable_bytes'], 0)
        row = self.rows({str(target / 'debug/blob'): {42}})[target]
        self.assertEqual((row['pids'], row['verdict']), ([42], 'deferred'))
        (target / 'nested/.git').mkdir(parents=True)
        self.assertEqual(self.rows()[target]['verdict'], 'protected')

    def test_nested_data_and_hardlinks(self):
        d = self.root / 'android/app/build'
        d.mkdir(parents=True)
        nested = self.root / 'node_modules/a/node_modules'
        nested.mkdir(parents=True)
        blob = d / 'blob'
        blob.write_bytes(b'x' * 8192)
        os.link(blob, d / 'alias')
        (self.root / 'cycle').symlink_to(self.root)
        rows = self.rows()
        self.assertNotIn(nested, rows)
        self.assertEqual(rows[d]['kind'], 'android')
        self.assertEqual(rows[d]['bytes'], (d.stat().st_blocks + blob.stat().st_blocks) * 512)
        self.assertEqual(rows[d]['verdict'], 'approval')
        self.assertEqual(sum(r['reclaimable_bytes'] for r in rows.values()), 0)

    def test_history_and_credentials_never_safe(self):
        history = self.root / '.claude/projects'
        secret = self.root / '.ssh'
        history.mkdir(parents=True)
        secret.mkdir()
        cargo_target(history / 'target')
        rows = self.rows()
        self.assertEqual(rows[secret]['verdict'], 'protected')
        self.assertEqual(rows[history]['verdict'], 'approval')
        self.assertNotIn(history / 'target', rows)

    def test_private_cache_scope_and_refresh(self):
        import json
        env = dict(os.environ, XDG_CACHE_HOME=str(self.root / 'cache'),
                   DISK_CLEAN_ROOTS=os.pathsep.join(map(str, [self.root, self.root / 'nested'])),
                   PATH='/nonexistent')
        cmd = [os.sys.executable, str(ROOT / 'bin/disk-clean'), 'audit', '--all', '--json']
        def read(*args):
            return json.loads(subprocess.check_output(cmd + list(args), env=env))
        first = read()
        self.assertEqual(first['roots'], [str(self.root)])
        self.assertEqual((first['complete'], first['errors']), (True, []))
        self.assertFalse(first['cached'])
        self.assertEqual((self.root / 'cache/disk-clean-audit.json').stat().st_mode & 0o777, 0o600)
        cargo_target(self.root / 'target')
        snap = read('--cached')
        self.assertTrue(snap['cached'])
        self.assertEqual(snap['items'], first['items'])
        self.assertIn('cargo', [r['kind'] for r in read()['items']])
        env['DISK_CLEAN_ROOTS'] = str(self.root / 'target')
        self.assertNotEqual(subprocess.run(cmd + ['--cached'], env=env, capture_output=True).returncode, 0)


if __name__ == '__main__':
    unittest.main()
