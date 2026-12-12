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

    def test_live_orca_worker_covers_its_run_family(self):
        text = 'x liveness=live workspace=u::/w/chat host=local\nx liveness=exited workspace=u::/w/old\n'
        runs = [{'path': '/w/ui-worktrees/r-1', 'state': 'running'},
                {'path': '/w/ui-worktrees/r-2', 'state': 'succeeded'}]
        a = dc.Agents(orca_text=text, so_runs=runs)
        self.assertTrue(a.busy('/w/chat'))
        self.assertTrue(a.busy('/w/chat-worktrees/run-1'))
        self.assertTrue(a.busy('/w/ui-worktrees/r-1'))
        self.assertFalse(a.busy('/w/ui-worktrees/r-2'))
        self.assertFalse(a.busy('/w/old'))
        self.assertFalse(a.busy('/w/chatter'))


class Discovery(unittest.TestCase):
    def test_finds_cargo_targets_and_node_modules_without_descending(self):
        with tempfile.TemporaryDirectory() as d:
            root = Path(d)
            cargo_target(root / 'a' / 'engine' / 'target')
            (root / 'a' / 'node_modules' / 'x' / 'node_modules').mkdir(parents=True)
            (root / 'b' / 'target').mkdir(parents=True)  # no CACHEDIR.TAG: not cargo's
            found = sorted((k, p.relative_to(root).as_posix()) for k, p in dc.find_build_dirs([root]))
            self.assertEqual(found, [('cargo', 'a/engine/target'), ('node', 'a/node_modules')])

    def test_merged_branch_is_detected_and_unmerged_is_not(self):
        with tempfile.TemporaryDirectory() as d:
            repo = Path(d) / 'repo'
            repo.mkdir()
            git(repo, 'init', '-q', '-b', 'main')
            git(repo, 'commit', '-q', '--allow-empty', '-m', 'base')
            git(repo, 'branch', 'so/merged')
            git(repo, 'switch', '-q', '-c', 'so/open')
            git(repo, 'commit', '-q', '--allow-empty', '-m', 'work')
            git(repo, 'switch', '-q', 'main')
            self.assertTrue(dc.branch_merged(repo, 'so/merged'))
            self.assertFalse(dc.branch_merged(repo, 'so/open'))

    def test_worktree_command_removes_idle_build_output_only(self):
        with tempfile.TemporaryDirectory() as d:
            wt = Path(d) / 'wt'
            cargo_target(wt / 'target')
            (wt / 'src').mkdir()
            (wt / 'src' / 'main.rs').write_text('fn main(){}')
            dc.Agents.__init__.__defaults__ = ('', [])
            try:
                dc.main(['worktree', str(wt)])
            finally:
                dc.Agents.__init__.__defaults__ = (None, None)
            self.assertFalse((wt / 'target').exists())
            self.assertTrue((wt / 'src' / 'main.rs').exists())


if __name__ == '__main__':
    unittest.main()
