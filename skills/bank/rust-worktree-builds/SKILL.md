---
name: rust-worktree-builds
description: Keep Rust and Cargo builds from accumulating large targets in Git worktrees. Use before building, checking, or testing Rust in an agent worktree, and when reviewing or cleaning Cargo build output.
---

# Rust worktree builds

Before the first Cargo build, find the Git worktree root with `git rev-parse --show-toplevel`. From the directory where builds will run, use `cargo metadata --format-version 1 --no-deps` to verify the effective `target_directory`. Include the same `--manifest-path` or Cargo configuration options as the build if it uses them. Check the intermediate build directory too when `build.build-dir` or `CARGO_BUILD_BUILD_DIR` is configured.

For a disposable worktree on the intended build volume, prefer a worktree-local ignored target when the repository permits it. Use the worktree's existing Cargo configuration or add these keys to its ignored `.cargo/config.toml`, preserving other settings and any checked-in configuration.

```toml
[build]
target-dir = "target"
incremental = false
```

Verify the result from the actual crate directory, especially in a monorepo. Check that both the generated target and any local override are ignored before building. Use the repository's build layout when it specifies one. If that layout puts a target outside the checkout, confirm it belongs to this worktree and record its path for cleanup. Honor the checkout's existing Cargo setup for ordinary development on a primary branch.

Reuse the configured shared `sccache` and the project's normal test and debug settings. During iteration, use `cargo check` and focused tests where they give the required coverage. Run the full checks required by the task or repository.

Worktree-local output follows normal Git worktree cleanup. For an external or retained target, clean only generated files that this run created and verified as disposable, after build commands and any processes using its binaries exit and required review checks finish. Preserve saved reports, user builds, shared Cargo caches, and targets used by detached services or other runs. Report the retained target and reason when cleanup is unsafe or the path is still needed for review.
