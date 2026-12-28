---
name: special-workbook
description: "Design and build a purpose-made Excel workbook (assessment / evaluation framework, policy or behaviour declaration matrix, tracker) in the owner's sheet format, from a JSON spec. Use when asked for a workbook, framework sheet, policy list, scoring sheet, golden set, or any xlsx deliverable that is not the RQM."
---

# Special workbook

Two archetypes, extracted from the owner's examples. Pick one, or combine.

| Archetype | Example | Shape | Use for |
|---|---|---|---|
| **Assessment chain** (`templates/assessment-chain.json`) | AI Triage Agent Evaluation Workbook | Glossary + Tổng quan, then one sheet per link of a chain: đối tượng → bảng tra → thông tin cần thu → decision table → tiêu chuẩn → golden set; auto counts flag missing links | Evaluation frameworks, AI agent skills, rule/decision catalogues, test design |
| **Policy matrix** (`templates/policy-matrix.json`) | Risk & Policy Declaration Matrix Workbook | One wide declaration sheet with coloured bands (định danh, áp dụng cho with `x` columns, thông tin chung, hành động, điều kiện, đánh giá), child sheet keyed by code | Policy lists, behaviour/violation catalogues, feature × segment applicability, vendor or option comparison |

Why each part exists:
- **Start sheet** (status, 3–4 steps with links, auto KPIs, legend): a reviewer knows what to look at in 30 seconds.
- **Glossary**: one name per thing, shared with PRD, spec and code.
- **Numbered sheets with nav links**: the order is the workflow; each sheet is one decision.
- **Danh_muc** as the only source for dropdowns: values stay consistent and colour rules work.
- **Auto count columns** (e.g. "Ca chuẩn" = 0): gaps show up without reading every row.
- **Bands**: wide matrices stay readable; band "Chỉ điền khi…" says when a column applies.

## Workflow

1. Sketch sheets and columns: name, kind (input / list / check / date / auto / link), width, which are required. Show the sketch to the owner if the shape is new.
2. Copy the closest template JSON to the project folder, edit, build: `node "$DOC_TOOLS"/xl_build.mjs <spec.json> <out.xlsx>`. Spec format: `references/spec-format.md`. `$DOC_TOOLS` is the owner's folder of builder scripts, not part of the skill bank: if it is unset, ask for its path.
3. Seed rows: put real data in `rows` (or fill the built file afterwards). If the owner has hand-edited the xlsx, edit that file instead of rebuilding.
4. Check with `python3 "$DOC_TOOLS"/xlsx_outline.py <out.xlsx> 6`: every sheet, freeze, dropdown and formula present; codes referenced across sheets exist.
5. Deliver the xlsx. No real detection thresholds: use `<NGUONG_X>` placeholders.

## Rules (owner's sheet format)

The house sheet-format rules apply: one table per sheet, header row 4, dropdowns not free text, < 10 colours, clickable navigation, frozen key columns, autofilter, readable formulas only, no macros.
