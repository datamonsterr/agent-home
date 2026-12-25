---
name: optimize-pr-cycle
description: Analyze or shorten development lead time from implementation request to PR merge. Use to investigate agent and worktree throughput, CI/CD runtime, or resource bottlenecks. Skip routine PR status and check requests.
---

# Optimize PR cycle time

## Establish the baseline

Define the cohort and selection window. Link each PR to its originating task. Record UTC timestamps with evidence for the first instruction to implement that change, GitHub `createdAt`, and `mergedAt`. Follow child assignments back to the original instruction. Leave missing starts unknown instead of substituting first commit time.

For merged PRs with verified, ordered timestamps, calculate elapsed time before PR creation (creation minus instruction), after creation (merge minus creation), and total (merge minus instruction). Include all waits. Report arithmetic means over the same cohort, sample size, and units. List open, closed unmerged, and unknown or inconsistent records separately with reasons.

Count each task once. Treat retries, publication approvals, and follow-up PRs for the same task as part of that sample. Measure from the original instruction through the final required merge, using first PR creation to split the interval. For ambiguous starts, show how plausible alternatives change reported lead times.

## Locate delays

Align parent and child agent spans, tool calls, build locks, CI runs, reviews, and approvals on one timeline. Use the union of overlapping intervals for elapsed activity. Count concurrent work separately for resource cost. Label unexplained gaps.

Trace dependencies backward from merge readiness through required jobs, queues, retries, and setup. At parallel joins, identify which branch delayed the next step. Separate cache hits from misses and include restore and save costs. Report post-merge deployment time separately.

## Test improvements

Prioritize measurable delays on the critical path. Iterate with targeted checks, then run one integrated full gate on the combined revision when repository requirements allow. Honor required checks and reruns. Preserve coverage. Never merge without approval.

Coordinate heavy builds across worktrees. Reuse compatible artifacts safely, isolate conflicting outputs, and tune concurrent worktrees and workers to measured CPU, memory, and disk capacity. Partition parallel tests deterministically, isolate shared state, and verify every expected test ran.

Acquire repository serialization locks before taking scarce machine build slots. Direct and wrapped invocations must share the same lock. Hold it for the entire wrapper run. Test both paths concurrently in linked worktrees and verify mutual exclusion and propagation of failure exit codes.

Compare equivalent workloads before and after under comparable cache conditions. Report validation wall time, total runner time, peak memory, throughput, and failures or retries alongside lead time. Distinguish estimates from observed savings and flag costs shifted to other agents.
