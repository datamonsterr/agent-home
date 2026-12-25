---
name: machine-cleanup
description: "Recover disk space on Linux or WSL, audit build outputs and idle worktrees, and diagnose a full Windows host drive. Check authorization before cleanup."
---

# Machine cleanup (multi-agent workstation)

This workstation runs many parallel agent sessions (Claude Code, Codex, SO workers). They leave behind worktrees, scratchpads, build output and Docker data that fill the root disk quickly. The job is to reclaim space from things that are **regenerable or finished**, while never touching unfinished work or real data.

## Machine facts that change the usual approach

- Check `df -h` first to identify the root disk vs any secondary storage mount (e.g. `/media/storage`).
- **Shared Cargo target dir**: if `~/.cargo/config.toml` sets a shared `target-dir` (e.g. on a secondary disk), running `cargo clean` in *any* project wipes the build cache of *every* Rust project and does not free root-disk space. Only run it when the user asks for cargo clean, and say what it does. Worktrees that predate that config may still have a local `target/` — those live on root and are the real wins; remove them with `cargo clean --manifest-path <wt>/Cargo.toml --target-dir <wt>/target` or `rm -rf <wt>/target`.
- Claude scratchpads: `~/.cache/tmp/claude-<uid>/<project-slug>/<session-uuid>/`. The session transcript is `~/.claude/projects/<project-slug>/<session-uuid>.jsonl`. Project slugs start with `-`, so always pass `--` to `rm`, `du`, `basename`, `stat`.
- Worktrees: `~/dev/<repo>/.claude/worktrees/<name>` and nested `<name>-worktrees/<sub>` (SO workers), plus sibling `~/dev/<repo>-worktrees/` — `git worktree list` covers all of them.
- Some `node_modules` in worktrees contain **root-owned** build files (from Docker builds). Plain `rm` fails with "Permission denied". Remove them through a throwaway container, then delete the image:
  `docker run --rm -v "<worktree>:/w" alpine:3.20 rm -rf /w/node_modules && docker rmi alpine:3.20`
- Keep running application Docker stacks and named data volumes (`*_postgres_data`, `*_storage_data`, `*_pgdata`, etc.). Regenerable build-cache volumes (e.g. Gradle/SDK caches) can be removed when unused and the user wants space.

## Low disk space and WSL

Check `df -h /` and, on WSL, `df -h /mnt/c`. Follow the full audit workflow below. Review candidates and authorization before cleaning. Protect active, dirty, unmerged and pending-review work, repository metadata, credentials and agent state. For critical space pressure, review the shorter idle windows in low-space mode before using them. Recheck free space after cleanup.

WSL guest space and host space differ. Deleting guest files may leave the host VHDX unchanged. Do not compact a mounted disk. See [disk recovery and automation](disk-recovery.md) for host checks and maintenance options.

## Audit before manual cleanup

1. Check free space with `df -h /`. Run `disk-clean audit --all --json` and wait for completion. Check `roots`, `complete` and `errors`. Report missing coverage and investigate relevant gaps before deleting anything. The default full scope covers home, /tmp and configured cache locations. `DISK_CLEAN_ROOTS` overrides it. Check other storage such as Docker separately when relevant.
2. Present all four groups up front with sizes and the largest paths. Only `reclaimable_bytes` estimates safe savings. Deferred items need a fresh activity check. Approval items require explicit user scope. Leave protected items alone. Use `disk-clean audit --all --cached --json` only for follow-up questions and disclose the snapshot time. A cached verdict never authorizes deletion.
3. Preview the exact cleanup flags with `disk-clean clean --dry-run`. Its selection is independent of the audit and can include scratchpads, worktrees and branch deletion. Skip bulk cleanup if any item exceeds the request. Immediately before each removal recheck paths, permissions, running and queued agents, open files, Cargo locks, Git status including ignored files, pending review and merge evidence. Preserve credentials, databases, transcripts, branches and resume state.
4. Repeat the fresh full audit and `df -h /` after cleanup. Report measured free-space change and remaining candidates by group. Explain any races or coverage errors.

## Fallback and removal rules

If the audit command is unavailable, run both `scripts/report.sh` and `scripts/audit.sh <private-output-dir>` through completion. Check their scope and supplement missing categories. Missing transcripts or an idle timestamp alone cannot prove a session is finished.

1. **Pick a tier and confirm.** Show the user what you plan to delete with sizes, grouped:
   - *Safe, regenerable* (do without further asking once the user asked to free space): Docker build cache (`docker builder prune -af`), unused images (`docker image prune -af`), anonymous dangling volumes (`docker volume ls -qf dangling=true -f label=com.docker.volume.anonymous`), `uv cache prune`, `pnpm store prune`, local `target/` dirs inside worktrees, `node_modules` inside worktrees.
   - *Needs the user's explicit OK* (state it in one line, then act if they already said so): other sessions' scratchpads, removing worktrees, named Docker volumes, stopped containers, `cargo clean` of the shared target dir, `uv cache clean`.
   - *Never*: worktrees with `dirty_files > 0`, worktrees with `merged=n`, worktrees with `busy=y` (an open agent session lives there; removing it breaks that session), named data volumes listed above, anything under `~/.claude/projects` (transcripts), secrets, `~/dotfiles`.
2. **Delete.** Use `git -C <repo> worktree remove <path>` (not `rm -rf`) so git metadata stays consistent, then `git worktree prune -v` per repo to drop entries whose folders are gone. Keep branches. For finished sessions remove only the authorized scratchpad after rechecking transcript activity and nested repositories. Keep task and resume files.
3. **Report.** `df -h /` before and after, what was removed per group with sizes, what was kept and why (counts per reason), and what the user must do to rebuild (`pnpm install` in a worktree, `cargo build`, etc.).

Auto mode may refuse a bulk delete of other sessions' scratchpads ("Shared Scratch Sweep"). If so, do not try to work around it — finish the rest and give the user the exact `! rm -rf -- <path>` command for the big ones.

## Local Postgres ("clean my db")

Agents often create throwaway test/eval databases (`*_test`, `seed_*`, etc.) inside local Docker Postgres containers. Inspect running Postgres containers with `docker ps`, then ask which container and whether to (a) drop leftover test databases only, (b) wipe the main dev DB, or (c) both — this is irreversible. Then:

```bash
C=<postgres-container>
U=<pg-user>
MAIN=<main-db>
docker exec "$C" psql -U "$U" -d postgres -Atc "select datname from pg_database where not datistemplate and datname not in ('postgres','$MAIN')"
docker exec "$C" psql -U "$U" -d postgres -qc 'DROP DATABASE "<name>" WITH (FORCE)'   # per database
# wipe main: DROP DATABASE "<main>" WITH (FORCE); CREATE DATABASE "<main>" OWNER "<user>";
```

Check whether the project runs migrations automatically on startup or needs a migration/seed command, and mention any local object storage (e.g. MinIO/rustfs) whose rows were dropped without deleting blobs unless asked.
