# Worker Quality Gates

Paste the block below into worker specs. Gates and adoption steps: `skills/bank/quality-gates/SKILL.md`.

```text
Quality gates (required before you report done):
- Money, credits, pricing, scoring, or auth code: mutation gate green, score >= threshold (default 80) on changed critical files; list remaining survivors in the PR.
- Any UI change: screens sweep green at 360x800, 768x1024, 1280x800, 1920x1080; attach the contact sheet / screenshots to the PR.
- A new test counts only after it has caught a planted bug: break the code, watch the test fail, restore.
- Do not lower thresholds, widen ignore lists, or drop paths from `critical` to go green; ignores need a one-line reason in the PR.
- Report the mutation score and sweep result (pass, or findings + issue links) in your final report.
```
