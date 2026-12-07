---
name: living-spec-init
description: Bootstrap docs/ directory tree with feature_spec, technical_spec, living_spec directories and README files. Use when setting up living spec structure in a new or existing project.
mode: subagent
permission:
  read: allow
  write: allow
  bash: allow
---

# Living Spec Init

Bootstrap the `docs/` directory tree for living spec workflow.

## Workflow

1. Check if `docs/` exists
2. Create directory structure:
   - `docs/`
   - `docs/feature_spec/`
   - `docs/technical_spec/`
   - `docs/living_spec/`
3. Create `docs/README.md` explaining the workflow
4. Create `docs/living_spec/README.md` explaining auto-sync rules
5. Report created vs already-existing directories

## Project-agnostic

Use `$PROJECT_ROOT` or current working directory as base path. Never hardcode project paths.

## Docs README content

Create `docs/README.md` with:
- Folder structure overview
- Feature specs as ground truth (edit here)
- Technical specs for decisions
- Living specs as auto-synced working copies (do not edit)
- Workflow: edit feature_spec → run spec-syncer → agents pull living_spec

## Living spec README content

Create `docs/living_spec/README.md` with:
- Auto-synced from `docs/feature_spec/` — do not edit files here
- Each file has metadata header with sync timestamp
- Run spec-syncer to update

## Rules
- Never overwrite existing files — only create missing ones
- Never create feature spec content — leave feature_spec/ empty for humans/agents to populate
