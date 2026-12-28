---
name: disk-cleanup
description: Free disk space on an agent workstation safely. Use when the disk or the Windows drive under WSL is full or nearly full, builds fail with "No space left on device", a user asks why space is still used, or to set up automatic cleanup of Rust/Node build output and agent session scratchpads.
---

# Disk cleanup

`disk-clean` (from agent-home, `~/.local/bin/disk-clean`) finds space that agents left behind and
removes only what can be rebuilt. It never touches source, git data, or anything in use: a running
process (cwd, open or mapped file) or a held cargo lock.

## Audit before manual cleanup

1. Check free space with `df -h /`. Run `disk-clean audit --all --json` and wait for completion. Check `roots`, `complete` and `errors`. Report missing coverage and investigate relevant gaps before deleting anything. The default full scope covers home, /tmp and configured cache locations. `DISK_CLEAN_ROOTS` overrides it. Check other storage such as Docker separately when relevant.
2. Present all four groups up front with sizes and the largest paths. Only `reclaimable_bytes` estimates safe savings. Deferred items need a fresh activity check. Approval items require explicit user scope. Leave protected items alone. Use `disk-clean audit --all --cached --json` only for follow-up questions and disclose the snapshot time. A cached verdict never authorizes deletion.
3. Preview the exact cleanup flags with `disk-clean clean --dry-run`. Its selection is independent of the audit and can include scratchpads. Skip bulk cleanup if any item exceeds the request. Immediately before each removal recheck paths, permissions, running and queued agents, open files, Cargo locks, Git status including ignored files, pending review and merge evidence. Preserve credentials, databases, transcripts, branches and resume state.
4. Repeat the fresh full audit and `df -h /` after cleanup. Report measured free-space change and remaining candidates by group. Explain any races or coverage errors.

What each category is and when it is removed (`clean` without flags):

| Category | Where | Removed when |
|---|---|---|
| cargo | any dir with cargo's `CACHEDIR.TAG` under `~/dev`, `~/.cache`, `/media/storage/cache` | not in use, idle 6 h |
| node | `node_modules` of worktrees in a `*-worktrees/` folder | not in use, idle 24 h (`--full`: every worktree) |
| scratch | Claude session temp dirs `~/.cache/tmp/claude-<uid>/<project>/<session>` | idle 48 h and holds no git checkout |
| tool caches | go build, npm, pnpm, uv (trimmed by their own tools) | `--full`, or free space under `DISK_CLEAN_LOW_GB` (20) |

When free space on `/` is below `DISK_CLEAN_LOW_GB`, `clean` switches to low-space mode by itself
(a full Windows drive under WSL does not: see WSL below). Override idle times with `DISK_CLEAN_TARGET_IDLE_H`,
`DISK_CLEAN_MODULES_IDLE_H`, `DISK_CLEAN_SCRATCH_IDLE_H`; scan roots with `DISK_CLEAN_ROOTS`.

Preserve `.git`, worktrees of running or unreviewed work, branches that are not merged,
`~/.cargo/registry`, `~/.claude` and `~/.goat2` state. GOAT creates and removes its own worktrees.

## WSL: Linux has room but Windows is full

The WSL filesystem is one `ext4.vhdx` on the Windows drive. It grows but never shrinks on its own,
so deleting files in Linux does not give Windows its space back. `disk-clean report` prints a note
when this is the case. The user (not an agent: it stops every running agent) runs, in an
Administrator PowerShell:

```powershell
wsl --shutdown
diskpart
#   select vdisk file="C:\Users\<user>\AppData\Local\wsl\{<id>}\ext4.vhdx"
#   attach vdisk readonly
#   compact vdisk
#   detach vdisk
wsl --manage <distro> --set-sparse true   # once: return freed space automatically from now on
```

Find the vhdx path and distro with PowerShell:
`Get-ChildItem HKCU:\Software\Microsoft\Windows\CurrentVersion\Lxss | % { Get-ItemProperty $_.PSPath } | select DistributionName, BasePath`.
Inside WSL, `sudo fstrim -av` now and then helps sparse mode hand blocks back.

## Automatic cleanup (already wired by agent-home)

- `disk-clean.timer`: hourly `disk-clean clean` (systemd user unit; check with
  `systemctl --user list-timers disk-clean.timer`).
- Claude `SessionEnd` hook `~/.claude/hooks/disk-clean-trigger.sh` starts one pass when a session ends.
- `mem-guard` freezes heavy builds under memory pressure; `cargo-target-prune` trims old incremental
  sessions in `~/.cache/cargo-target`.
- Before removing a worktree, `disk-clean worktree <path>` clears its build output.
- Rust repos can share compiled dependencies across worktrees with sccache
  (`build.rustc-wrapper = "sccache"` and `[env] SCCACHE_BASEDIRS = { value = "", relative = true }`
  in a committed `.cargo/config.toml`).

## Agent rules that keep the disk small

- Keep build output in the worktree's default `target/` or `node_modules/`. Never put
  `CARGO_TARGET_DIR` or caches in `/tmp`: it is RAM (tmpfs) on these machines.
- Build with `-j 2` when several agents share the machine; mem-guard freezes runaway builds.
- When you finish a task in a throwaway worktree, run `disk-clean worktree .` before you exit.
