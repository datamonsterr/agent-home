---
name: flow-diagram
description: Rules for building and reviewing a process or solution flow diagram (swimlane, pipeline, decision flow) in a deck. Use before accepting any slide with arrows, and give these rules to Product Owner and Slidemaker when a flow is drafted.
---

# Flow diagram rules

From the owner, 03/12/2026. Owner rejected slide 4 of deck "3 UC BO + 2 đề xuất" v1.3 after I had accepted it: "quá rối mắt, mũi tên nhìn kỳ". I had checked that the lanes, branch labels and end boxes existed. I never checked whether a first-time reader could follow the picture. Rule: review the picture before you review the content.

## 1. Lanes by system, not by team

- Lanes are the actors and systems in the flow, kept to the minimum: **Khách · TX / Driver App · AI agent · Detection model · VH**, plus an outside system only if it acts (for example Supply opens a repair ticket). No team names (Fraud Decision, Fraud Detection…) on lanes.
- **VH gets its own lane.** The reader must see what VH does by hand, step by step, not only a "VH kết luận" box at the end.
- Clicking a step opens its component detail (which model, which data, which team builds it, rule and threshold). Team, data tag and phase live in that detail, not on the main picture.

## 2. Arrows

- Each arrowhead lands on the middle of the box face that faces its source. Left-to-right flow enters on the left face; a step down enters on the top face. Never a corner, never the side away from the source.
- One arrow per link. No shared trunks: several arrows merged into one vertical line make it impossible to tell which source goes to which target.
- No crossings. If two lines must cross, move the boxes. If they still cross, split the flow (section 3).
- Orthogonal lines with at most 2 bends. Same stroke weight everywhere. Dashed only for "goes outside this flow" (to Đề xuất 1, to Food).
- A branch label sits on the arrow, right after the split, not as a chip inside the target box.
- A decision is a diamond (or one clearly marked decision box) with its branches leaving from it. Never a box that silently fans out into 3 lines.

## 3. Split by VH job when it gets complex

- More than about 7 steps, more than one decision, or any crossing means one flow is doing too much.
- Break the flow down by **the job (the output) VH needs**. Example for "Tài xế cố ý gây hư hỏng phương tiện/trang thiết bị": (1) biết hư hỏng có từ trước ca này không; (2) biết ai làm hỏng; (3) xe được sửa. Highlight the jobs first, then draw one small flow per job, each answering its job.
- One flow per view. Tabs or click-through between jobs on the same slide.

## 4. Review check (do it on a screenshot at presentation size)

1. Read it as BO would, with no talk track: can you say in one sentence what happens to a case? If not, reject.
2. Follow every arrow from its tail to its head. Wrong face, corner landing, shared trunk or crossing: reject.
3. Can you point to every step VH does by hand? If not, reject.
4. Any team name on a lane, or a step label longer than about 6 words: fix.
5. Count the steps and decisions. Over the budget in section 3: ask for the split by VH job.
