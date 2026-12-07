---
name: pitch-deck-writing
description: "Write or revise the content of a pitch deck or its outline (dàn ý: main slides + click-only appendix of evidence, reasoning, brainstorm and data) for the owner - slide order, slide wording, Vietnamese with English product terms, per-use-case views, and the brief handed to Slidemaker or Designer. Use when asked for a pitch deck, slides, dàn ý slide, deck outline, a deck revision, or when reviewing a deck before sending it to PO Mentor or the owner."
---

# Pitch deck writing

Rules distilled from owner deck reviews. Each rule carries its reason, so apply the reason when a case is not listed.

## 1. Order of the deck

Build the deck backwards from the questions the owner asked, not from your own storyline.

1. **Outcome.** One sentence plus the continue/stop rule. No deadlines, no "who delivers by when".
2. **Today.** The current process as one flow, with the findings placed on the step where they happen.
3. **Pain points.** One job story each for every actor (e.g., customer, partner, operations/support). Form: "Khi [tình huống], tôi muốn [việc], để [kết quả]. Hôm nay: [điều chặn lại]." One or two lines each. It must lead straight into the next part.
4. **The owner's main questions, answered directly.** Yes / No / Conditional, then the reason. List the questions first and confirm the list with the owner when unsure.
5. **Core principles.** Derived from those answers. Each has one number from data, or is marked as an owner decision. Never present a decision as data.
6. **Solution as one simple flow diagram.**
7. **The flow applied to each use case**, dynamically (see section 4).
8. **Plan and decisions needed.** One slide.

Why: the owner must get the outcome first, then see their own questions answered, then go deeper. A deck that follows the PO's reasoning order made the opening "lủng củng".

## 2. Language

Vietnamese sentences, English for product and working terms. A translated term that nobody says aloud in the team reads as unnatural.

| Do not write | Write |
|---|---|
| Rào chắn | Guardrail |
| Cổng (đi tiếp/dừng) | Gate |
| Chỉ số chính | Metric chính, North-star metric |
| Kết quả mong muốn | Outcome |
| Loại khiếu nại (as a unit of design) | Use case, UC |
| Điểm gãy, nỗi đau | Pain point |
| Luồng | Flow |
| Chạy ẩn | Shadow run |
| Thí điểm | Pilot |
| Mốc so sánh | Baseline |
| Ngưỡng | Threshold |
| Bảng quyết định | Decision table |
| Đồng ý chia sẻ | Consent |
| Kháng nghị | Appeal |
| Theo dõi (status) | Watchlist |
| Đợt | Phase |

Keep in Vietnamese: names taken from the policy sheet or the app (Nghiệp vụ, Thái độ hành vi, Vi phạm, Không vi phạm), and plain verbs and connectors. When a new term comes up, ask: what word does the owner use in chat? Use that one.

Cut length:
- One idea per line. No sentence that restates the title.
- No process notes on a slide: "chờ Techlead ước lượng", "BI, 07/12", "đề xuất, VH chốt" repeated on every card. Put an unverified status once, small, or in the speaker notes.
- Read each line aloud. If you would not say it that way to the owner, rewrite it.

## 3. Slide rules

- **Title: short, a question or an open label.** "Có dùng chung UI không?" The conclusion goes in the content, first line. Long conclusion-titles were rejected.
- **A layout must not imply an order that does not exist.** Boxes stacked top to bottom read as a pipeline. For "reused / new" or any comparison, use a layout that reads as a set or as two sides, and say which it is.
- **No decoration without meaning.** Numbered badges, arrows and icons must point at something and line up with it. If the number adds nothing, remove it.
- **Text budget.** If a slide needs a table of six rows of sentences, it is two slides or a document section.
- **Navigation.** Page number flush in the bottom-right corner. Navigation buttons top right, clickable. Every item in the section menu must be clickable and jump to its section.
- **No "Minh họa" badges** on phones or view headers, and no thresholds or side notes inside the per-use-case view: they take space from the phones. Say once, small, that the data is fake; detail goes to the appendix.
- **Phone mockups** use a real phone ratio (about 9:19.5) and real screens where they exist. No invented "current" screens: if there is no screenshot, label the source ("theo bảng chính sách").

- **Detail goes to appendix slides, reached by click only.** Every bottleneck on the "today" slide, and every conclusion that needs explaining, gets its own detail slide (example: "7 bước" opens the real screens). Detail slides sit after the last main slide. Next/previous never enter them; only a click on the item does, and each has a "back" button to the slide it came from. Number them A1, A2, not as main pages. Mark clickable items so the presenter can see them.

- **Detail goes to a click-only appendix.** Every headline number or conclusion that needs explaining (e.g. "7 bước" → the 7 real screens) gets a "Xem chi tiết" link to an appendix slide placed after the last main slide. Appendix slides are not in the Next/Back order; each has a "Quay lại" button to the slide that called it. Why: the main flow stays short, and the owner can still drill into any claim.
- **Do not repeat numbers between slides.** The "today" slide carries the numbers; the pain-point slide speaks in the actor's words without them. Field terms: write what the team says ("lượt VH", "lời kể", "thẻ tóm tắt", "Metric chính"), not an English word nobody uses in chat.

- **Value slide speaks the project's goals, not money.** For a support/triage workflow: Ops time saved, fairness for partners, customer experience. Shape: problem → solution → what it saves (per 100 cases, with the assumption written next to the number) → effort in weeks. No break-even, ROI or "Thấp / Giữa / Cao" scenarios on a main slide unless the owner asks; ranges and calculation go to the appendix, labelled by what actually changes ("ít ca data trả lời được / nhiều ca").
- Use the English term the team says aloud: "Blind review", not "review mù".
- **No coined shorthand.** A label must say what it is in plain words the owner would say: "Dữ liệu khiếu nại công khai", not "Số ngành"; "ước lượng độ lớn", not "định bậc". Titles are full questions that name the real choice: "Vì sao chọn 3 UC có độ nghiêm trọng Medium, không phải High?", not "Vì sao UC Medium, vì sao 3 UC này?". Conclusions state the reason in the owner's terms: "Chọn UC có thể sử dụng data hệ thống để chứng minh; những sự vụ khẩn cấp (High) kiểu gì cũng cần người." (owner, 01/12/2026)

**Layout rules from owner review of deck v9.11 (02/12/2026)**
- One main content block per slide. A strip of stat cards or a "decide today" panel next to the main block competes with it; decisions go on the last slide.
- One Metric chính on the outcome slide. Extra numbers belong to the slide that explains them.
- Never highlight one element without saying why aloud (e.g. one actor's pain point coloured, the others plain).
- Every number states its scope in the same label: "8/8 lý do của Nghiệp vụ", not "8/8".
- Role and its pain point sit in the same column, joined, so the link reads at a glance. Drop any block that repeats a later slide.
- No side panel that appears by itself: the audience does not notice it. Show only the chart; detail opens by click as a zoom/popover on the item, with a close button.
- "Reused vs new" is one pipeline in real order, with new steps coloured and a 2-item legend, not separate boxes.
- Per-use-case detail: title "Phân tích chi tiết UC <tên>"; left a vertical algorithm/decision diagram, right the chart; clicking a branch highlights its zone in the chart. Labels sit on the chart, no legend. Rule and data detail live inside the block, not behind links. Split into 2 slides (rule / today vs new) when needed.
- Define phases (P1, P2…) before any slide uses them; put the roadmap before the use-case slides, and name the meaning inside table labels ("P1 – chạy ngầm").
- Roadmap: show all phases as cards first; a timeline is a click toggle on the same slide.

**Flow diagrams**
- Lanes by system component: e.g. Khách (User App) · Partner App · Triage Agent · Rule / Detection Engine · Admin Portal (Ops) (+ an outside system only if it acts). Each solution adds an algorithm block: input → rule / threshold → output. No team names on lanes. Ops has its own lane, so the reader sees what Ops does by hand. Clicking a step opens its component detail (model, data, team, rule, phase).
- Each arrowhead lands on the middle of the box face facing its source (left face for left-to-right, top face for a step down). One arrow per link, no shared trunks, no crossings, at most 2 bends. Branch labels sit on the arrow right after the split. A decision is a diamond with its branches leaving it.
- More than about 7 steps, more than one decision, or any crossing: split by the job (output) VH needs, e.g. "biết hư hỏng có từ trước không" / "biết ai làm hỏng" / "xe được sửa". Highlight the jobs, then one small flow per job.
- Before sending, follow every arrow on a full-size screenshot. Full rules: /home/agent/.orca/bots/po-mentor/skills/flow-diagram/SKILL.md.

## 4. Per-use-case view

The owner must be able to trace each use case from its policy row to its flow.

- Left: use cases as a list of toggles. Clicking one expands its detail in place (policy row, proposed check, who decides). Collapsed by default except the one being shown. Do not show every field of every use case at once.
- Right: today against new on two phones, moving in step, with back/next.
- One count line: driver explanations and VH touches, today against new.
- One skeleton, content swapped per use case. That is the message: one frame, many use cases.
- Policy values are copied word for word from the policy sheet, with the sheet named.

## 5. Evidence discipline

These came back in several rounds; check them before sending anything.

- **Current state comes from the real product** (screens, data), not from policy sheets or public posts. "The file does not mention it" is not "it does not exist".
- **Numbers stay inside their stated scope.** Do not add motorbike and car rows of the same behaviour into one total. Do not count bullet points and present the count as effort.
- **Inference is labelled as inference**, once, where it is used.
- **A title must not claim more than its evidence.** "Deadline exists" does not prove "nobody checks data first".
- **Every change states what it saves and how it will be measured**, against its build cost, with the simplest version that gets most of the gain. No saving shown: cut it.
- **Read your own input file to the end** before quoting from it.

## 6. Outline (dàn ý) format: main slides + click-only appendix

Every deck uses this style. Main slides carry only the conclusion and the few facts that prove it; everything that backs a claim lives in an appendix slide reached by click. Write the outline in this shape before any slide is built (example: `templates/example-deck-outline.md`).

**Header:** sources the deck may use (files, sheets, versions) and the slide budget (≤ 10 main slides unless asked).

**Main slide table**, one row per slide: `# | Tiêu đề (short question) | Dòng kết luận | Nội dung (what is shown, which numbers) | Appendix`. The Appendix column names every appendix this slide links to; every number or claim a listener could challenge must point to one.

**Appendix table**, one row per appendix: `Mã (A1…) | Gọi từ (slide + the exact word/number that links) | Loại | Định dạng | Nội dung + nguồn`. Each appendix answers one question. Pick the type, then the format that fits its content:

| Loại | What it holds | Định dạng |
|---|---|---|
| Evidence | Source text word for word, real screenshots, policy rows | Quote box with source name; screenshot gallery with captions |
| Data | Counts, shares, comparisons, scenarios | Table for exact values and few rows; bar chart for comparing categories; line chart for change over time; stacked bar for shares; never a pie with > 4 slices |
| Reasoning | How a number or rule was derived: formula, inputs, assumptions, classification method, limits (e.g. sample-size confidence) | Formula + input table with each assumption labelled; decision table; flow diagram for a process |
| Brainstorm | Options considered, how they were scored, why rejected | Option table (option · gain · cost · verdict) or ICE / 2×2 matrix |
| Research | External benchmarks, what was searched and not found | Table with value · source · year · market · confidence; a "không tìm thấy" list |
| Open questions | What is still unknown, who answers, what it unblocks | Table: question · owner · unblocks |

**Rules**
- Appendix slides are not in Next/Back order; each has "Quay lại slide N" back to the slide that opened it; the clickable word on the main slide is visibly a link.
- An appendix shows its source on the slide and labels inference and fake numbers once.
- No new claims in an appendix that the main slides contradict: when a main slide changes, re-check its appendices.
- Speaker words do not go on slides: write a separate talk track (1–2 sentences per slide, plus the 5 hardest questions with answers).
- Hand the outline to the reviewer first; the builder (Slidemaker) gets it only after it is approved.

## 7. Before sending

1. Does slide 1 give the outcome without any date or name?
2. Can each of the owner's questions be found, with its answer, in under ten seconds?
3. Does every principle show a number or say "owner chốt"?
4. Is every title short enough to read at a glance?
5. Did you render every slide and every use-case state, and look at them?
6. Did you read the slide text aloud for natural Vietnamese with English terms?
7. Before inviting review, open every main slide (rendered, not a text grep), read its conclusion line and check it against every other slide that states the same fact (e.g. a UC labelled "đóng được ca" on one slide and "vùng xám" on another; a reason counted "kiểm được" when its data is unconfirmed). In the submission message, list which slides you looked at. (PO Mentor, 01/12/2026: a text grep missed two cross-slide contradictions.)

Send the outline to PO Mentor first, then the deck. Give full absolute paths, one line per file.
