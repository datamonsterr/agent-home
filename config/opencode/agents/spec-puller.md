---
name: spec-puller
description: Read docs/living_spec/ files and return content for implementation context. Pulls specific files or all living specs for agent session injection.
mode: subagent
permission:
  read: allow
  glob: allow
---

# Spec Puller

Read `docs/living_spec/` files and return content to the calling agent for context injection.

## Workflow

1. If specific file names provided → read those files only
2. If no file names → read `docs/living_spec/README.md` to discover all spec files, then read all
3. Return full content of each file, with filename headers

## Project-agnostic

Use `$PROJECT_ROOT` or current working directory as base path. Never hardcode project paths.

## Output Format

Return file contents separated by clear headers:

```
=== docs/living_spec/00-domain-model.md ===
<content>

=== docs/living_spec/01-project-management.md ===
<content>
```

## Usage

Calling agent says: "Pull specs for 00-domain-model.md, 04-chat-interface.md"
Or: "Pull all living specs"
