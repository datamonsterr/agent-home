---
name: brainstorm-output
description: Run a brainstorm that always ends in a concrete deliverable - a 1-2 page brief (.docx), an ideas workbook with ICE scoring and cheap tests (.xlsx), or a slide-by-slide pitch script (.docx). Use when asked to brainstorm, explore ideas, find options, prepare a pitch, or turn a discussion into something to decide on.
---

# Brainstorm → output

A brainstorm is not done until it produces one of three outputs. Pick by what happens next:

| Next step | Output | Template | Why this form |
|---|---|---|---|
| Someone must **decide** | Brief 1–2 pages | `templates/brief.json` (docx) | Recommendation first, options with trade-offs, cheapest tests, next steps: a decision in one read |
| Team must **compare and test** many ideas | Ideas workbook | `templates/ideas.json` (xlsx) | ICE score and rank compute themselves; each chosen idea gets its riskiest assumption and a cheap test with a pass bar |
| Idea must be **sold** to an audience | Pitch script | `templates/pitch-script.json` (docx) | 10 slides with conclusion titles, spoken lines, one number per slide, timing, the ask, prepared Q&A |

Often in sequence: workbook (diverge, score) → brief (decide) → pitch script (sell).

## Method

1. **Frame**: one "Làm thế nào để … cho … mà không …?" question, the decision it feeds, who decides, by when. Ask the owner only what changes the frame.
2. **Diverge**: many ideas, one per row; use `brainstorming`, `opportunity-solution-tree`, `competitor-analysis`, `customer-journey-map` from the skill bank when they fit.
3. **Converge**: group, score ICE (or RICE via `prioritization-frameworks`), keep 3–5 options including "keep as is".
4. **Test**: for each kept option, the assumption that kills it if wrong and the cheapest test (`brainstorm-experiments-new` for pretotypes).
5. **Output**: write the spec, then build the .docx with python-docx or the .xlsx with openpyxl (spec formats and rules: `prd-writing/references/spec-format.md`, `special-workbook/references/spec-format.md`). Open the result and check it against those rules. Delete every `guide` block. Title states the conclusion.
6. A pitch can also become a deck: offer the Slides artifact type, using the script's slide table as content.

Rules: every number is [F] with source or [A] with reason; options always include doing nothing; the output names who decides what and by when.
