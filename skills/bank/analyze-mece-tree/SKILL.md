---
name: analyze-mece-tree
description: "Build a MECE issue tree, question tree or QnA workbook from first principles. Support plain text or XLSX with a 5W frame, 5M and 5 Why analysis. Phân tích vấn đề, cây câu hỏi, cây kịch bản, bảng QnA."
---

# Analyze with a MECE question tree (QnA tree as a sheet)

Turns a messy problem into one root question, a tree of questions whose answers are mutually exclusive and collectively exhaustive (MECE), leaves with a verdict and decisive evidence, and a QnA list of everything still unknown. Reference shape: `templates/Example-mece-tree.xlsx` (sheet `Cây`: "answer + Hỏi tiếp: next question", merged branches, leaf code, verdict, evidence, open-question count; sheet `QnA`).

Use `first-principles` for step 2 and the local checks in step 5. For a text-only issue tree, identify the decision, population, timeframe and evidence available. Ask only for missing constraints that change the split. Use the [tree template](templates/issue-tree.md), [patterns](references/issue-tree-patterns.md) and [example](examples/issue-tree-example.md). Skip workbook generation for this mode. When a project defines domain-specific risk or stress-test skills, apply those conventions on top of this builder.

## Steps

**1 · 5W: facts before splitting.** What, Who, When, Where, Why (+ How). One row each: current answer, confidence `✓ Đã xác nhận` / `~ Suy luận` / `? Chưa biết`, source code. Every `?` gets a QnA code. Do not split anything yet.

**2 · First principles: keep or drop.** List every claim treated as true ("every completed order had an independent buyer", "delivery proof exists for every order"). Type it: `Vật lý / toán`, `Quy định / hợp đồng`, `Số đo có nguồn` (keep as primitives) or `Thói quen / so sánh`, `Giả định` (drop, or `Cần kiểm` with the cheapest kill test). Then write the **root question** from primitives only: one closed question whose answer is the decision (e.g. "Đơn hàng áp mã này có người mua độc lập thực sự nhận hàng không?", not "Is this account a fraudster?").

**3 · 5M × 5Why: the lenses.** Owner's 5M: **Man** (who gains, who must cooperate, who loses) · **Method** (record lies, or reality staged so the record is true) · **Machine** (which source records the fact, which tool bends it) · **Measure** (which independent second source can check it; "none" = blind spot) · **Milieu** (channel, time, zone that makes it cheapest). Classic Ishikawa `Material` is in the list when a physical input matters. For each M ask why up to 5 times until you hit a primitive from step 2; ask why about the gap (why was it possible, why not caught), never about the person. Each M names the tree question it splits (`Tách ở câu`).

**4 · Build the question tree.** Rules:
- Every node is a question; every child is an answer to it. A cell reads `answer` + newline + `Hỏi tiếp: next question`.
- One lens per question: never mix who / how / where in one split (level integrity).
- ≥ 2 options per question. Prefer splits that are exhaustive by logic: yes / no, before / during / after, a physical state set, a rule's own list. Write `ce` (why nothing else exists) for every question.
- When two options can both be true, write the tie rule in `me` ("several wrong: take the first in order 1 → 4"). Never leave an "other" bucket unless it is a named residual flagged for review.
- Each option has `test`: how a reader decides from data, without your head.
- Leaves: `code` (short, branch-prefixed: N1a, R2b), `name`, `verdict` from the verdict list, `evidence` (the one fact that decides). Include innocent leaves (controls), so the tree does not push clean cases into a bad branch.
- Unknown at a node or leaf = a QnA row (`leaves` = codes it affects), never a guess.

**5 · MECE gates** (`references/mece-checks.md`): exclusivity (one case, two siblings?), exhaustiveness (a case with no option?), level integrity, clarity (two readers same branch?), usefulness (a data path per leaf?). Walk 5–10 invented cases through the tree using only the sheet text; a case that fits zero or two options is a break: fix the question, not the case.

**6 · Build the sheet.** Write the tree JSON (format: `references/tree-format.md`; worked synthetic example `templates/example-promo-abuse.json` → `templates/Example-mece-tree.xlsx`) in the scratchpad or the project's source folder, then:

```bash
node "$DOC_TOOLS"/mece_tree_build.mjs <tree.json> <out.xlsx>
python3 "$DOC_TOOLS"/xlsx_outline.py <out.xlsx> 6
```

`$DOC_TOOLS` is the owner's folder of builder scripts (`tools/` in this skill). It is not part of the skill bank: if it is unset, ask for its path.

The builder refuses to write on: < 2 options, option with neither next question nor leaf, duplicate leaf or QnA codes, verdict not in the list, QnA leaf code not on the tree. It warns on missing `ce` / `lens` and unknown source codes. Fix all errors; fix warnings unless there is a reason.

Sheets: `Tổng quan` (purpose, root question, 7 steps with links, auto KPIs) · `5W` · `Nguyên lý gốc` · `5M × 5Why` · `Câu hỏi` (one row per node: lens, options + tests, CE, ME, leaves below) · `Cây` (merged branches, tinted per top branch, verdict / review dropdowns, `Câu hỏi mở` counted from QnA) · `QnA` (who to ask, priority, what we know, what the answer changes, KB1–KB6, answer + evidence + source + confirmer, auto status 0–3) · `Nguồn` · `Kiểm tra` (6 structural checks must be OK, 4 work counts) · `Danh mục` (all dropdowns).

**7 · Report.** Lead with counts: questions, leaves by verdict, open QnA, structural errors (must be 0). Then the top 3 unknowns that would change the tree most, each with who to ask. Hypotheses stay labelled `~` or `?`. Deliver the .xlsx only.

## Updating

- Answers, verdicts, review status, notes: edit the xlsx directly (QnA columns O–S, Cây verdict / Duyệt). Counts and status recompute on open.
- Structure (add / move a question or leaf): edit the JSON and rebuild; never insert rows by hand in `Cây`. If the owner hand-edited the xlsx, copy those edits into the JSON first.

## Rules

- House format (`special-workbook`): header row 4, dropdowns not free text, < 10 colours, nav links, frozen keys, readable formulas, no macros.
- Vietnamese labels when the owner writes Vietnamese; same glossary as PRD and RQM.
- No real thresholds (`<NGUONG_X>`), no real personal data; detection and analysis only, decisions belong to their owners.
