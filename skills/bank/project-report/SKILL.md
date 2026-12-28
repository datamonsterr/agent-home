---
name: project-report
description: "Read-only roadmap snapshot across all of the owner's GitHub projects, in a fixed per-project format (counts, epics in flight, needs-you, triage, PRs tied to issues, problems, security). Use when asked for a project report, roadmap snapshot, status of all projects, or a weekly product report."
---

# Project report

Read-only. Never comment, label or edit while building it.

## Gather

1. Projects: list the git repositories under `~/dev`; for each path take `git -C <path> remote get-url origin` → `owner/repo`. Skip paths with no GitHub remote.
2. Per repo (run repos in parallel):
   - `gh issue list -R <repo> --state open --limit 200 --json number,title,labels,updatedAt`
   - `gh issue list -R <repo> --state closed --limit 500 --json number --jq length`
   - `gh pr list -R <repo> --state open --limit 50 --json number,title,body,author`
3. Group issues:
   - **Epics in flight**: label `epic`; sub-issues = open issues whose title prefix matches the epic's code (e.g. E21 → KR-*, E18 → E18-*) or that reference the epic.
   - **Needs you**: label `ready-for-human`, or title says "(owner)", "Owner …", "Decide:".
   - **Needs triage**: label `needs-triage` or no labels and no epic.
   - **Problems**: bugs, failing gates, perf regressions.
   - **Security**: label `security`, or rotate/secret/token/CVE/RUSTSEC in title.
   - **PRs tied to issues**: match PR to issue by `#n`/`Closes #n` in body or by matching feature words; mark guesses "likely". Dependency-bot PRs: count only.
4. Omit any empty section. Busiest repo first.

## Output format

Exactly this shape. `---` between projects. Issue refs as `#n`; one short phrase each.

```markdown
## <repo>
<N> open issues · <N> closed · <N> open PRs[ (note, e.g. all dependency bumps)]

**Epics in flight**
| Epic | Sub-issues |
|---|---|
| #443 E21 Knowledge retention | #444–#448 (KR-1…5) |

**Needs you** (`ready-for-human`)
- #357 storage erasure and retention decision

**Needs triage**
- #341 iOS simulator shows "Could not open your account" at launch

**Problems**
- #387 scans take 6–9 s, G6 fails

**Security**
- #59 rotate otel-collector token

**PRs that look tied to open issues**
- #454 tutor guard + teach-back, likely KR-4 #447
- #466 course builder chat redesign, no linked issue found

---

## <next repo>
...
```

If a list hit its `--limit`, write the count as `<limit>+`.
