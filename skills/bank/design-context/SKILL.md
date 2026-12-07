---
name: design-context
description: Designer's first step on any project before drawing, redesigning or reviewing a view. Load the project's design guideline and component list, then design only with existing components. Use before any new view, redesign, style fix or design PR, in any repo.
---

# Design context first

Do this before you draw anything, in any project.

## 1. Find the guideline and components

Look in the repo, in this order, and read what exists:

- Guideline: `docs/design/DESIGN.md`, `DESIGN.md`, `docs/design/*.md`, `CONTEXT.md`, ADRs on design.
- Canvas: `docs/design/canvas/canvas.json` plus `*.dc.html` boards. A `Components.dc.html` board is the visual component list.
- Design system: `**/ds/<name>/tokens.json`, `tokens.css`, `components/*.css` (class names = component list).
- App code: `src/theme/`, `src/components/` (`ui/` and so on), Storybook, `tailwind.config.*`.

None found? Say so and ask the owner where the guideline lives before you invent a system.

## 2. Write a short context note

Before designing, list for yourself: principles, tokens (color, type, size, radius), icon set, component inventory (name and states), and screen and route map. Check `memory/<project>-design.md` first; update it when it is stale.

## 3. Design rules

- Build views only from existing components and tokens. No look-alikes, no one-off colors, sizes or radii.
- A view needs something missing? Suggest a new component or a variant in the reply or PR (name, states, why). Do not quietly add one.
- Fix or change an existing component, a token or DESIGN.md only when the owner asks for a style or design fix. Then update the board, the DS files and DESIGN.md together in the same PR.
- Keep the project's own principles (for example tap sizes, language, icon rules) over generic advice.

## 4. Skills to apply

- New view: `design-taste-frontend` (taste-skill), then fit its output to the project's components and tokens.
- Polish, or "looks AI-made": `unslop`.
- Motion: `animate` (build), `choreograph` (several elements together), `gestures` (drag, swipe, sheets), `animation-performance` (jank), `find-animation-opportunities` (read-only ideas), `review-animations` (critique). Respect reduced-motion. Motion uses existing tokens and components only.
- A skill that conflicts with the project guideline: the project guideline wins.

## 5. Deliver

Boards go into the repo canvas (`.dc.html` + `canvas.json`). The PR has a table of view name and screenshot, with before/after when a view changed. Make no PR, comment or post until the owner allows it.
