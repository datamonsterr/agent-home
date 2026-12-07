# Document spec format (`tools/docx_build.mjs`)

`node ~/.orca/bots/product-owner/tools/docx_build.mjs <spec.json> <out.docx>`

A4, 2 cm margins, Times New Roman everywhere (Consolas only in `code`), orange house style (Heading 1 band F8CBAD + border, Heading 2 band FDF0E7 + orange bottom line, table header FBE5D6, kv labels FEF6F0), real Word styles Title / Heading 1–3, plain "•" bullets, header rows repeat, rows don't split, page number footer, Word TOC field over Heading 1–3 (pre-filled, updates on open). Rules: `SKILL.md` › House style. Check: `node ~/.orca/bots/product-owner/tools/docx_check.mjs <spec.json>`.

```jsonc
{
  "file": "PRD-X.docx", "title": "PRD - ...", "subtitle": "...", "footer": "PRD-X",
  "blocks": [
    { "label": "Thông tin tài liệu" },                       // bold 13 pt label (not in TOC)
    { "kv": [["Mã PRD", "PRD-X", "Owner (PO)", "…"], ["Loại PRD", "… spans 3 columns"]] }, // 4-col kv; 2-cell rows span
    { "toc": "Mục lục", "levels": "1-3" },                // automatic TOC field
    { "h1": "1. ..." }, { "h2": "..." }, { "h3": "..." },
    { "p": "Text with **bold**, [F]/[A]/[P] tags and <PLACEHOLDER>" },
    { "guide": "Grey instruction box; delete before delivery" },
    { "bullets": ["...", ["level 2", "..."]] }, { "numbered": ["..."] },  // each numbered block restarts at 1
    { "table": { "header": ["Mã", "Yêu cầu"], "widths": [20, 80], "rows": [["FR-01", "line 1\nline 2"]] } },
    { "image": "diagrams/D1.png", "caption": "Hình 1. Caption stating the conclusion", "widthCm": 16.5, "maxHeightCm": 16 },
    { "code": ["INPUT  - …", "RULE   - …", "OUTPUT - …"] },  // monospace box
    { "figure": "Hình 1. …" },  // dashed placeholder + caption
    { "pagebreak": true }
  ]
}
```

Widths are percentages. `\n` in a cell = new paragraph. Check output: `python3 ~/.orca/bots/product-owner/tools/docx_outline.py <out.docx> [full]`.

Figures: render flows with `tools/swimlane_render.mjs` (SKILL.md › Swimlane diagrams) and insert with `image`. Widths are percentages of the text width.
