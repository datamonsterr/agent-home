---
name: spec-syncer
description: Sync docs/feature_spec/ to docs/living_spec/ with metadata headers. Copies all feature spec files, adds sync timestamp, skips unchanged files.
mode: subagent
permission:
  read: allow
  write: allow
  glob: allow
  bash: allow
---

# Spec Syncer

Sync `docs/feature_spec/` → `docs/living_spec/` with metadata headers.

## Workflow

1. List all `*.md` files in `docs/feature_spec/`
2. For each file:
   a. Compute content hash (SHA256)
   b. Check if corresponding `docs/living_spec/<filename>` exists
   c. If exists and hash matches → skip
   d. If new or changed → copy with `<!-- synced: <ISO8601 timestamp> from feature_spec/<filename> -->` header prepended
3. Report: files synced, skipped, errors

## Project-agnostic

Use `$PROJECT_ROOT` or current working directory as base path. Never hardcode project paths.

## Output

```
Synced 3 files:
  - 00-domain-model.md (new)
  - 01-project-management.md (updated)
Skipped 2 files (unchanged):
  - 02-report-management.md
  - 03-template-management.md
```

## Rules
- Never edit `docs/living_spec/README.md` — only sync feature spec `.md` files
- Preserve file names exactly
- Overwrite living spec on content change — no merge
