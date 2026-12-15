---
name: verify-and-stop
description: "Verify completion, fixes, release readiness and acceptance criteria with current evidence. Run focused checks and report blockers without expanding scope."
---

# Verify and stop

Translate acceptance conditions into smallest sufficient proof set.

- Inspect the real artifact or observable behavior. Check that the observation distinguishes failure from success.
- Match evidence to the current revision, inputs and environment. Rerun stale checks. Read the output and exit status before claiming success. Capture the command or a small reproducible check.
- Run focused checks before wider gates.
- Distinguish pass, fail, unavailable, and blocked exactly.
- Do not edit product code unless verification request includes fixes.
- Do not add polish, cleanup, or unrelated tests after criteria pass.

Stop immediately when acceptance proof is complete. Report commands, results, and unresolved risk only.
