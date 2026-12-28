---
name: rqm-sheet
description: "Create or update a Requirement Management (RQM) workbook: requirements/job stories with priority, status, milestone, acceptance criteria and issue links; open questions with owner, due date and impact; change log; auto KPIs. Use when asked for an RQM, requirement sheet, backlog sheet, requirement tracking, or before writing a PRD."
---

# RQM sheet

The RQM is the single source for requirements. Order of work: research → **RQM** → PRD → tickets → acceptance.

## Template

`templates/rqm.json` → build: `node "$DOC_TOOLS"/xl_build.mjs templates/rqm.json <out>/RQM-<CODE>.xlsx`. A blank built copy is `templates/RQM-template.xlsx`. `$DOC_TOOLS` is the owner's folder of builder scripts, not part of the skill bank: if it is unset, ask for its path.

| Sheet | Holds | Why |
|---|---|---|
| 0_Bat_dau | Status, how to use in 4 steps, KPIs (total, P0 not settled, settled/in progress, accepted, open questions, overdue) | One glance tells whether the PRD is ready to write |
| 1_Yeu_cau | One row per job/requirement: Mã, Nhóm/PRD, Epic, Vai trò, Job story, Loại (FR/NFR/Data/Ops/Pháp lý), Ưu tiên (P0–P2), Trạng thái, Mốc, Nguồn [F]/[A], Given/When/Then, Câu hỏi mở (auto), Issue, Owner, Cập nhật | Stable codes connect PRD section 7, GitHub issues and acceptance |
| 2_QnA | One row per open question: requirement link, who answers, due, status, "if the answer is no", overdue flag (auto), decision | Unknowns are owned and dated; "if no" shows what each question blocks |
| 3_Thay_doi | Change log after a requirement is settled: what, why, who decided, impact | Basis for acceptance and for explaining scope changes |
| Danh_muc | All dropdown values and colours | Consistency |

Status flow: Mới → Đang làm rõ → Đã chốt (needs Given/When/Then and 0 open questions) → Trong PRD → Đang làm → Đã nghiệm thu; or Hoãn / Bỏ.

## Workflow

1. Gather: interviews, docs, issues. One row per job; write "Khi…, tôi muốn…, để…" or "Là…, tôi cần…, để…" (`user-story-ac-writer` skill for INVEST checks).
2. Every gap becomes a QnA row with an owner and due date (`grilling` with `domain-modeling` to find gaps).
3. Prioritise P0/P1/P2 with a named framework (`prioritization-frameworks`), milestones M0/M1/M2.
4. Settle: acceptance criteria written, open-question count 0.
5. Sync: PRD story table and open-question table copy from here with the same codes; GitHub issues link back in the Issue column. Never create or edit issues without the owner's go-ahead.
6. For an existing RQM the owner edited by hand, edit that file (openpyxl not installed; use exceljs via a small node script in tools/) instead of rebuilding.

When a project defines its own RQM conventions and existing tracker, those project conventions win over this template.
