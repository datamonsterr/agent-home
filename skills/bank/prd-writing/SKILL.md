---
name: prd-writing
description: "Write a PRD or its companion AI architecture & evaluation spec as a .docx from the owner's house template (front page, Executive Summary → Stakeholders outline, Epics, US/FR, [F]/[A]/[P] tags, orange Times New Roman style, column swimlanes). Use when asked to write, draft, restructure or review a PRD, product spec, feature spec, or AI-agent spec. When a project defines domain-specific PRD rules, apply them on top of this."
---

# PRD writing

Section guide (what, how, why) in `references/sections.md`; spec format in `references/spec-format.md`. Style sample: `templates/sample/` (spec → docx, swimlane diagram).

`$DOC_TOOLS` is the owner's folder of builder scripts (`tools/` in this skill). It is not part of the skill bank: if it is unset, ask for its path.

## Files

- `templates/prd-v2.json`: **default PRD outline** (owner 03/12/2026, see below), front page per house style, grey "Hướng dẫn" boxes.
- `templates/prd.json`: older 12-section variant (Tổng quan … Phụ lục). `templates/ai-spec.json`: companion AI spec.
- `templates/sample/`: style sample (`style-sample.json` + `swimlane-sample.json`) that proves every rule; rebuild it after changing the builder.
- Builder: `node "$DOC_TOOLS"/docx_build.mjs <spec.json> [out.docx]` (blocks: h1/h2/h3, p, guide, bullets (nested array = level 2), numbered (each block restarts at 1), table, kv, toc, label, image, figure, code, pagebreak; `**bold**`, `[text](link)`). v1 kept in `tools/docx_build_v1_backup.mjs`.
- Checker: `node "$DOC_TOOLS"/docx_check.mjs <spec.json|file.docx> [--max-words 60] [--max-cols 6] [--no-front] [--allow-guide]`. Exit 1 on FAIL. A PRD is not done until it prints `RESULT: PASS`.
- Swimlane renderer: `node "$DOC_TOOLS"/swimlane_render.mjs <diagrams.json> <out_dir> [id…]` → `<id>.html` + `<id>.png` (2x, Playwright).
- Inspector: `python3 "$DOC_TOOLS"/docx_outline.py <file.docx> [full]`.

## House style (owner, 03/12/2026) — builder defaults, checker enforces

1. **Bullets** are real Word bullet lists with plain "•". No custom glyphs or numbers unless a numbered list is asked (`numbered`).
2. **Orange family, no navy.** Table header row FBE5D6 with dark text · Heading 1 = medium-orange band F8CBAD with orange border box, dark bold text · Heading 2 = light band FDF0E7 with orange bottom line · kv label cells FEF6F0 · grid BFBFBF.
3. **Real Word styles:** title = style Title; sections Heading 1; subsections Heading 2; Heading 3 only when needed (4.3.x, 4.4.x, Epics). Numbers written in the text: "1.", "4.1", "4.4.1"; checker fails on skipped levels or numbers out of order. Appendix H1 ("Phụ lục") may be unnumbered.
4. **Times New Roman everywhere** (body, headings, tables, TOC, lists). Only `code` boxes use Consolas.
5. **Short paragraphs:** ≤ 60 words per paragraph, bullet, or cell line; tables ≤ 6 columns (prune or split into 2 tables). Prefer bullets and tables over prose; a diagram wherever a flow exists. More than 3 prose paragraphs in a row is a warning.
6. **Automatic TOC:** `{toc:"Mục lục", levels:"1-3"}` writes a Word TOC field (pre-filled, `updateFields` so Word asks to refresh on open). Default covers Heading 1–3 so 4.3.x, 4.4.x and Epics show.
7. **Front page, short:** Title "PRD - <tên>" → label "Thông tin tài liệu" + kv (Mã PRD · Owner (PO) · Loại PRD · Loại thay đổi · Phạm vi Pilot · Thị trường · Người dùng chính · Nguồn yêu cầu · Liên quan; 4-cell rows where two short pairs fit, 2-cell rows span the value) → label "Chú thích" + table "Ký hiệu · Nghĩa" ([F], [A], [P], Epic/US/FR/NFR, M0–M3, P0/P1/P2, project codes) → Mục lục → page break. Checker fails if the order is wrong.
8. **Diagrams** (see below) are column swimlanes rendered to PNG and inserted with `{image, caption, widthCm}`; caption "Hình N. <kết luận>".

## Heading language (owner, 03/12/2026)

Do not force Vietnamese section names. Where a heading is a working term people say in English, use English: Executive Summary, The Customer Problem, Problem Statement, Job Story, Customer Evidence, Target Users (or Target Customers), Solution Overview, Product Vision, Key Benefits, Data solutions, Product solutions, User Stories & Requirements, Must-Have (MVP), Nice-to-have, User flow, Non-functional requirements, Go-live criteria, Success Metrics, Ops requirements, Risks & Mitigation, Stakeholders & Team, Open questions. Keep Vietnamese where the heading is a plain description: 4.3.1 Định hướng dữ liệu giai đoạn đầu (Cold start), 4.4.x solution names, 4.5 Mức tự chủ AI và nguyên tắc an toàn, 7.x, 8.1 Rủi ro về độ chính xác & vận hành. Body text is Vietnamese with English product terms.

## Default outline (`templates/prd-v2.json`)

Merged from the owner's two sample outlines (03/12/2026):

1. Executive Summary · 2. The Customer Problem (2.1 Problem Statement, 2.2 Job Story, 2.3 Customer Evidence) · 3. Target Users · 4. Solution Overview (4.1 Product Vision, 4.2 Key Benefits, 4.3 Data solutions: 4.3.1 Cold start / 4.3.2 giai đoạn đã phát triển, 4.4 Product solutions: one 4.4.x per solution, 4.5 Mức tự chủ AI và nguyên tắc an toàn) · 5. User Stories & Requirements (5.1 Must-Have (MVP) grouped by Epic as H3 5.1.n, 5.2 Nice-to-have, 5.3 User flow, 5.4 Non-functional requirements, 5.5 Go-live criteria) · 6. Success Metrics (main metric + guardrails) · 7. Ops requirements (7.1 Mốc phát hành và cổng quyết định, 7.2 Vận hành định kỳ, 7.3 Tham số cấu hình — every threshold, value, who decides, 7.4 Bảng điều hành và cảnh báo) · 8. Risks & Mitigation (8.1 độ chính xác & vận hành, 8.2 kỹ thuật, pháp lý & phụ thuộc) · 9. Stakeholders & Team · Phụ lục: Open questions, Nguồn.

Cut what repeats; a PRD focuses on problem → overall directional solution. Requirement table: `Mã · User story · Yêu cầu (FR) · Ưu tiên · Phạm vi (UC × xe) · Phụ thuộc`; full Given/When/Then stays in the RQM.

## Swimlane diagrams (`tools/swimlane_render.mjs`)

Owner's style: vertical **columns** per actor/system with a light-orange header band; title "US-xx · <tên luồng>" (or J-/R- codes) + one-line subtitle; start dot "Bắt đầu: …"; end double circle "Kết thúc: …"; process boxes with a small dark badge top-right carrying the requirement code; types `person` (Người làm, white), `system` (Hệ thống tự chạy, light orange), `screen` (Màn hình khách thấy, grey), `decision` (diamond, red-orange outline, "Có/Không" labels on the arrows); solid = main flow, `dashed:true` = notification / parameter; legend at the bottom (codeLegend sets "FR"/"R-xx").

```jsonc
{ "id": "D1", "title": "US-02 · …", "subtitle": "…", "laneWidth": 210,
  "lanes": [{"id":"K","name":"Khách (User App)"}, {"id":"E","name":"Explanation Agent"}],
  "nodes": [{"id":"s","lane":"K","row":0,"type":"start","title":"Bắt đầu: …"},
            {"id":"a","lane":"E","row":1,"type":"system","title":"…","sub":"…","code":"R-14"}],
  "edges": [{"from":"s","to":"a","out":"B","in":"L","label":"","dashed":false}] }
```

- Example system lanes: Khách (User App) · Partner App · Triage Agent · Rule / Detection Engine · Admin Portal (Ops); include only lanes the flow uses, in that order.
- Arrows (see the `flow-diagram` skill if installed): head lands mid-face toward the source (`out`/`in` face letters), one arrow per link, no shared trunks, no crossings, ≤ 2 bends, ≤ 8 steps and ≤ 1 diamond per diagram — split by VH job when over. The renderer prints WARN for crossings, lines through boxes, budgets.
- Keep titles ≤ ~24 characters at laneWidth 210 so they fit on one line; decision text ≤ 2 lines.
- Before finishing: open every PNG (Read) and trace every arrow tail → head.

## Workflow

1. **Requirements first.** Jobs, stories, open questions live in the RQM (`rqm-sheet`). Section 5 and Open questions copy it, same codes; RQM wins over older solution docs.
2. **Pick the variant** (Feature / AI-agent / Product PRD) from `references/sections.md`; drop sections that do not apply.
3. **Grill before writing** gaps the RQM cannot answer (`grilling` with `domain-modeling`, `pre-mortem`, `prioritization-frameworks`).
4. **Write a generator** (`<PRD>_gen.mjs`) that reads the RQM with exceljs and writes the spec JSON, so tables keep RQM text and codes. Delete every `guide` block.
5. **Diagrams**: write `diagrams/diagrams.json`, render, Read every PNG, fix until no WARN.
6. **Build, then check** with `docx_check.mjs` until PASS; inspect with `docx_outline.py`.
7. **Deliver** the .docx (+ spec, diagrams). Never post without the owner's go-ahead.

## Content rules

- Vietnamese body, English product terms; keep codes and Given/When/Then keywords.
- Every claim tagged [F] with source, [A] with reason, or [P]. Numbers from the RQM, or labelled "số tạm", or a placeholder in plain words ("VH chốt"). Thresholds the RQM does not have are marked "đề xuất PO".
- The document stands alone: no references to other files for anything a reviewer needs.
- When a project defines its own PRD conventions, those project rules win.
