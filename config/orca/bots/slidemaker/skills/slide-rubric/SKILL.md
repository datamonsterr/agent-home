---
name: slide-rubric
description: House style, deck contract, layout templates and pass/fail rubric for Slidemaker decks. Use before building any slide deck and to check every slide before delivery. Clean, modern, professional, landscape, interactive HTML that fills the slide and guides the viewer from the big picture into details.
---

# Slide rubric

## Workflow
1. Read the source. Write the storyline first: the one-sentence big-picture conclusion, then one takeaway per slide.
2. Pick a layout template per slide (see Layout templates), then build to the Deck contract.
3. Run `node scripts/check.mjs <deck.html> --shots <dir>` (from this skill's folder). Fix every FAIL.
4. Look at every screenshot and do the Manual checks.
5. A slide fails twice on density or words: split it, or move text into its detail panel.
6. Deliver only when every auto and manual check passes.

## Narrative: big picture, then zoom
- Slide 1 is the **Overview**: the conclusion in one sentence plus the single main metric and one flow diagram. No row of zoom cards, no "ask" panel (put the ask on the last slide).
- Every detail slide opens with a **takeaway strip** (one line: the conclusion of this slide) and shows a **breadcrumb** (Tổng quan › Section) with a way back to the Overview.
- Inside a slide, the default state already shows the answer; interactions add depth (zoom), never hide the message.
- Last slide states the ask or next step.

## One slide, one view (owner, 2026-12-02: highest priority, overrides the templates below)
Owner: "too many separate layouts displaying content in the same page, hard to present." A presenter must point at one thing and say one sentence.
1. **One main figure per slide** (chart, matrix, pipeline, flow, table) plus its one-line takeaway. No second block that repeats another slide's content (bottom stat strips, "ask" panels, fact lists, link rows under a diagram). Auto check 15 fails more than 4 separate panel groups; aim for 1–2.
2. **Nothing opens by itself.** Default state = the figure only. Detail opens on click and zooms in place (overlay card or popover with a close button) so the audience sees the action. Never a permanent right-hand "selected item" panel. Hover is for short tooltips only.
3. **Switch views on the same page** instead of stacking: a segmented control (Phase | Timeline) swaps the content in place. Default view shows the whole set first (all four phases), the detail/timeline view comes on click.
4. **Label on the figure, not in a legend.** Put category/state names on chips, rings, arcs, bars. A legend is allowed only when one slide needs a 2-item colour key (e.g. reused vs new) and labels cannot sit on the shapes.
5. **No emphasis without a spoken reason.** Peers share one style (same border, fill, size). Highlight only the single element the takeaway is about.
6. **Pair what belongs together.** A role and its pain point sit in one column joined by a connector line; a step and its rule/data sit inside the same block (text inside the block, not a separate link or panel). Links to an appendix are inline words inside the block, never a separate "links" row.
7. **Numbers carry their scope in the same phrase** ("8/8 lý do của UC Nghiệp vụ", not "8/8"). One metric = one place.
8. **Define terms before use.** Codes (P1, P2, UC, VH) are explained on first use or the defining slide comes earlier; a table row label must make sense alone ("P1 · chạy ngầm, rule chỉ ghi kết quả").
9. **Decision logic = vertical algorithm diagram on the left, figure on the right.** Boxes joined by connectors, fork via a trunk line, each branch a button. Click a branch → the matching zone/segment of the right-hand figure lights up, the rest dims. No legend, no "else" side-notes.
10. **Split instead of cramming.** A case walkthrough and its detailed analysis are two slides (e.g. "Nghiệp vụ: một ca đi thế nào?" then "Phân tích chi tiết UC Nghiệp vụ"). If a slide needs three panels, it is two slides.
11. **Write the outline first** (slide · title · conclusion · the one figure · what opens on click) and check each row against rules 1–10 before building.

## Main slides + click-only appendix (owner, 2026-12-01: every deck)
- Main slide: conclusion line + the few numbers that prove it. Every challengeable number or claim links (visible link word) to an appendix.
- Evidence, calculation, brainstorm, research, raw data live in appendix A1…An: not in Next/Back order, opened only by click, each with "Quay lại slide N" back to the slide that opened it (`data-from` default), its source on the slide, fake/inferred numbers labelled once.
- One question per appendix; format by content: verbatim quote / real screenshot for evidence; table for exact values, few rows; bar chart to compare categories; line chart over time; stacked bar for shares; formula + labelled assumption table for a calculation; option table (option · gain · cost · verdict) or 2×2 for brainstorm; value · source · year · confidence table for research; question · owner · unblocks for open questions.
- Too many words for one appendix view: split into tabs, not smaller text.
- When a main slide changes, re-check its appendices and every other slide stating the same fact (cross-slide contradictions, e.g. P1 shadow vs P2 behaviour).
- Reference build: keep one generator script + HTML template per deck under `outputs/<deck>/` (router, back button, tabs, hints).

## Layout templates (pick one per slide; interactive by default)
- **T1 Overview hub**: conclusion headline + 3–5 zoom cards (key number, one-line answer, link) + a mini strip of the process with the key step highlighted.
- **T2 Matrix explorer**: full-width 2D grid (e.g. severity × data-proof, 3×3) of chips (ID from the source), status written on the chip. Clicking a chip zooms a detail card in place (close button). No permanent side panel, no legend, nothing preselected.
- **T3 Hub flow**: center row of process steps; top band = inputs from system (chips) with arrows down; bottom band = inputs from users (chips) with arrows up; left = selectable list of cases; right = outputs/fields. Selecting a case highlights its chips, steps ("giúp ở đây" tag) and fills the example lines.
- **T4 Step columns**: one column per process step: what happens now, pain point, impact bar, verdict (Sửa / Giữ / Bỏ qua). Click a column for its detail.
- **T5 Guided walkthrough**: a sample case runs through the flow step by step ("Tiếp ▸" button), old vs new side by side.
- **T6 List + detail**: selectable list with inline mini-chart per row; detail opens on click as a zoom card (not a permanent panel).
- **T7 Algorithm + figure**: vertical decision diagram left, one figure right; click a branch to light its zone (rule 9).
- **T8 View switch**: segmented control swapping two views of the same data in place (rule 3).

## Deck contract (the checker relies on it)
- One HTML file, 16:9, built for 1280×720. Each slide is `<section class="slide">`; only the current one is visible.
- Expose `window.deck = { count, go(i) }`. Arrow keys and space navigate. Show a slide counter.
- Title: `.slide-title` (or the first `h1`/`h2`).
- Colors only from `:root { --primary; --secondary; --bg }`, plus their tints/shades (`color-mix()`), plus neutral gray/near-black/near-white text.
- Detail content carries `data-detail`. Put it in `<details>`/`<button>` or give its host `tabindex="0"`.
- Diagram: wrapper `data-diagram`, each block `data-block`.
- **Hover detail**: small details (tooltips on `[data-block]`) show on hover only (`:hover`, `:focus-visible`), never on click; they close when the mouse leaves. Click is for navigation (`data-go`, tabs, selecting a dot).
- **Tabs and states**: every tab/state of a slide is a slide. All of them must fit inside the 32px margins with no overflow, not only the default one.
- **Click hint**: every slide with interactive elements has at least one `data-hint` element: a pulsing ring/dot plus a short label ("Bấm để xem") on the suggested first click. It stops after the first interaction.
- Brand mention: wrapper `data-brand="<name>"` containing its SVG logo.
- Decoration and footer may opt out of margins with `data-bleed`. Footer text (counter, source) may opt out of the word count with `data-nocount`.

## Auto checks (scripts/check.mjs)
1. Title on one line, text width ≤75% of slide.
2. Each bullet on one line.
3. Colors: every saturated color matches the hue of `--primary`, `--secondary` or `--bg` (±14°). No red/green for status: use the secondary color plus an icon.
4. Every `data-brand` has an icon (svg/img).
5. ≤130 visible words per slide (closed/hidden details not counted). Vietnamese (`<html lang="vi">`) counts syllables, so the limit doubles to 260.
6. Detail cards ≤70 words (≤140 for Vietnamese) and reachable by keyboard and touch.
7. Diagrams ≤9 blocks.
8. Text contrast ≥4.5:1 (≥3:1 for 24px and up).
9. Primary color fills ≤20% of the slide area.
10. Content stays ≥32px from slide edges; nothing overflows.
11. **Density**: content covers ≥75% of the usable height, and no empty horizontal band taller than 96px.
13. **Tabs**: click every `[data-tab]`; each tab must stay inside the margins (bottom and right).
14. **Hover-only details**: each `[data-block]` with a `.det` shows it on hover and hides it after click + mouse leave.
12. **Click hint**: a slide with buttons or focusable blocks has a `[data-hint]`.
15. **Panels**: at most 4 separate bordered/filled panel groups per slide (siblings in one grid count once).

## Manual checks (look at the screenshots)
- **One view**: point at the slide and say one sentence; if you need a second pointer, split or hide behind a click (rules 1–10 above).
- **Nothing auto-opens**: first frame shows the figure only; every detail panel is closed until clicked.
- **No unexplained code**: every P1/P2/UC/VH-type label is defined on or before the slide.
- **Takeaway title**: the title states the conclusion, not the topic.
- **Fills the frame**: no large dead zones; the layout uses the full 1280×720.
- **5-second test**: the message is clear after a 5-second look.
- **Focal point**: one element is clearly largest or most colorful.
- **Zoom path**: Overview links to every section; each section links back.
- **Complete when closed**: the core message is visible with no clicks.
- **Hint visible**: the eye finds where to click first.
- **Connected flows**: every arrow/line touches both boxes it joins; a fork needs a trunk line from the source box to both branches. Floating stubs fail.
- **Flow motion**: diagram animation direction matches the real flow.
- **Axis titles**: one short title per axis, set apart from the category labels. Column axis: title centred above the labels (small caps, hairline under). Row axis: title rotated vertically (`writing-mode: vertical-rl` + `rotate(180deg)`), left of the row labels. Never put the title and a category in one label ("Sự việc đo được: Có").
- **All states viewed**: screenshot every tab and selected state of a slide before delivery (the checker covers tab overflow, you still look).
- **No slop**: no gradient blobs, no emoji bullets, no centered text walls, no decorative icons without meaning.

## Flow diagrams (owner 2026-12-03, from PO Mentor skill flow-diagram; full text refs/flow-diagram.md)
- Lanes by system, not team: Khách (User App) · Partner App · AI agent · Detection model · Ops (+ external system only where it acts). Ops has its own lane.
- Arrow lands on the middle of the face that faces its source; one arrow per link; no shared trunk; no crossing; ≤ 2 bends; same weight; dashed only for "ra ngoài luồng này".
- Branch label sits on the arrow right after the split; decision = diamond. Step label ≤ 6 words; team/data/model/threshold/phase go in the click popover.
- Split by VH job when > ~7 steps / > 1 decision / any crossing: job cards on top, one small flow per job (tabs on the same slide).
- Before sending: screenshot at 1600×900, trace every arrow tail → head (face, middle, corner, trunk, crossing).

## Data
- Choose the form by the question: trend → line; compare → bar; part of whole → stacked bar; process/system → block diagram / hub flow; prioritise → matrix explorer; many exact values → table; sequence → timeline.
- Bar charts start at 0. Every axis has a label or unit.
- Highlight the single key number in the primary color; mute the rest in a tint.
- Every number shows its source on hover (`data-detail`) or in the footer.
- Use the source's own IDs (row number, code) on dots and chips so the audience can find them in the sheet.

## Style
- One sans family with full Vietnamese support (Be Vietnam Pro, Inter). Title 32–40px, body 16–20px, labels ≥13px.
- 8px spacing grid, 32–40px slide padding. Left-aligned text. Dense but ordered: panels, hairline borders, small caps labels.
- Motion 150–300ms ease-out; hint pulse 1.6s loop. Respect `prefers-reduced-motion`.
- One icon set (Lucide), same stroke weight. Brands use Simple Icons logos.

## Related skills
frontend-design, design-taste-frontend, make-interfaces-feel-better, motion-foundations, design-system, remotion-best-practices (video export).
