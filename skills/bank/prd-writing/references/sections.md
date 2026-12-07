# PRD sections: what, how, why

Extracted from three reviewed documents (PRD Driver Explanation Agent, PRD B2B Partner Portal, Spec AI Architecture & Evaluation Framework) and the Caller ID / URL recognition PRD outline. All four share one backbone; the differences are variants (below).

## Front matter

| Block | What | How | Why |
|---|---|---|---|
| Thông tin tài liệu | Code, version, status, owner, updated, PRD type, change type, pilot scope | 2×4 key/value table | Reviewer knows in 5 seconds what this is, how ripe it is, who to ask |
| Phân vai và phê duyệt | RACI-style table: PO Responsible, GĐ QLSP Accountable, Tech, Ops, Legal | One row per approver, status + date filled at review | Approval is part of the document; no side email trail |
| Chú thích | [F] fact with source, [A] assumption, [P] proposal, `<PLACEHOLDER>`, P0/P1/P2, acronyms | Table; add every acronym used | Lets the PRD stand alone; marks how much to trust each number |
| Mục lục | Word TOC field (H1–H3) | `{toc}` block; Word updates it on open | Replaces any "how to read" block |

## Body

| # | Section | What | How to write | Why it exists |
|---|---|---|---|---|
| 1 | Tổng quan và phạm vi | TL;DR (Vấn đề, Người dùng, Đề xuất, Thành công khi, MVP & mốc, Cần chốt), milestone table, out of scope | Write last. Each line 1–3 sentences. Milestones have a decision gate. Out of scope lines start with "Không …" and name who owns it | An approver can decide from this page alone; out-of-scope stops scope creep before it starts |
| 2 | Bối cảnh và bài toán | Problem statement in user voice, evidence table, current journey with pain points, options considered | Evidence tagged [F]/[A] with source. Always include "keep as is". PO picks one option and says why | Proves the problem is real and costly, and that the chosen solution beat alternatives |
| 3 | Người dùng mục tiêu | Roles/segments, their job, how many, why it matters | One row per role; counts are [A] with reasoning | Sizes impact; every later story must map to a role here |
| 4 | Mục tiêu và chỉ số | One goal sentence; KPIs split Primary / Secondary / Guardrail with definition, baseline, how measured, target | No baseline → write the plan to measure it. Thresholds as `<MUC_TIEU_A>` until approved | Defines "done" in outcomes, and guardrails stop a win on one metric from hurting users |
| 5 | Vai trò, mức tự chủ, an toàn | Role table, autonomy matrix (machine does / human decides / never), data permissions | Required for AI or automation. "Never" column = hard guardrails | Makes accountability explicit; reviewers (legal, ops) look here first |
| 6 | Giải pháp và luồng | Vision, user benefits, data solution (cold start vs mature), end-to-end flow figure | Benefits say what the user gets. Figure caption states its conclusion | Shared mental model before the detail; data plan shows the product can start with zero data |
| 7 | Đặc tả yêu cầu | Story overview table (from RQM), then per story: story line, figure, FR table (Mã, Ưu tiên, Yêu cầu, Given/When/Then), edge cases | Story titles say the outcome ("KM thấy quỹ còn bao nhiêu"). One FR = one testable behaviour | This is what engineering builds and QA accepts; Given/When/Then turns into test scenarios |
| 8 | NFR, kiểm thử, Go-live | NFR table with "why"; rollout steps with continue-when / stop-when | Each NFR has a number or placeholder; each rollout step has a kill condition | Prevents "works in demo" launches; stop conditions are agreed before launch, not during an incident |
| 9 | Yêu cầu vận hành | Monitoring, support SLA, rollback, who can change config | Drop if no separate ops | Product survives day 2 |
| 10 | Minh họa End-to-End | One realistic case with numbers from start to finish | Assumptions table + timeline table | The single most convincing part for reviewers; exposes gaps the abstract spec hides |
| 11 | Rủi ro, câu hỏi mở, mở rộng | Risk table (launch-blocking / fast-follow / track), open questions (who answers, by when, what if "no"), extensions with trigger conditions | Only questions a reviewer must answer stay here; research questions stay in RQM | Makes unknowns visible and owned; "what if no" shows what each question blocks |
| 12 | Các bên liên quan | Teams, contact, role | Short table | Who to pull in when blocked |
| — | Phụ lục | Glossary, model/rule catalogue, detailed lookup tables | Anything not needed to decide | Keeps the body short |

## Variants

| Variant | Use when | Change |
|---|---|---|
| Feature PRD (default) | New feature or layer on an existing system | All sections; 5 and 9 can be short |
| AI-agent PRD | An agent talks to users or decides | Section 5 mandatory and detailed; add per-story phase rules (what the agent may reveal when); pair with **AI spec** (`templates/ai-spec.json`) |
| Product PRD (B2C, e.g. Caller ID) | New product for end users | Section 3 detailed by segment; section 6 data solution (cold start / mature) mandatory; MVP stories grouped by epic (Setup & permissions, core feature, crowdsourcing, settings, tracking); section 9 ops mandatory |
| AI architecture & evaluation spec | Companion to an AI-agent PRD | Glossary, design principles, architecture, evaluation framework (deterministic / classification / LLM judge / blind review → release gate), golden set & personas, release lifecycle & rollback |

## Writing rules seen in all three documents

- Tables over prose; one idea per paragraph.
- Every number is [F] with a source or [A] with a reason. Unapproved thresholds are placeholders.
- Story = "Là <vai>, tôi cần <việc>, để <kết quả>"; requirement = "Hệ thống phải …"; acceptance = Given/When/Then.
- Figures are PNG at text width; caption "Hình N. <conclusion>".
- Out of scope and "never" lists are explicit.
- The document stands alone: no "see file X"; anything needed is written in.
