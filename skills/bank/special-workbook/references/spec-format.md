# Workbook spec format (`tools/xl_build.mjs`)

`node ~/.orca/bots/product-owner/tools/xl_build.mjs <spec.json> <out.xlsx>`

Every table sheet: row 1 title + nav links (`↗`), row 2 note, row 3 group bands, row 4 header (navy), data from row 5. Frozen header + key columns, autofilter, landscape fit-to-width, `fullCalcOnLoad` so formulas compute when Excel opens the file.

```jsonc
{
  "file": "Out.xlsx",
  "nav": ["0_Bat_dau", "1_Yeu_cau", "Danh_muc"],      // row-1 links on every sheet (self removed)
  "sheets": [
    { "name": "0_Bat_dau", "kind": "start", "title": "...", "note": "...",
      "status": [["Trạng thái", "Nháp"]],              // key/value rows
      "steps":  [["Bước 1 · ...", "what to do", "TargetSheet"]],  // 3rd col becomes a link
      "kpis":   [["Label", "=COUNTIF('1_Yeu_cau'!H5:H1000,\"Done\")"]],
      "legend": true },
    { "name": "1_Yeu_cau", "title": "...", "note": "...", "tab": "BLUE", "freezeCols": 2,
      "bands": [["fromKey", "toKey", "Band label"]],    // row 3
      "columns": [
        { "key": "id", "header": "Mã", "width": 11, "required": true, "help": "header comment" },
        { "key": "st", "header": "Trạng thái", "kind": "list", "list": "Trang_thai" },  // dropdown + colours
        { "key": "ok", "header": "Xong", "kind": "check" },                            // ☐/☑
        { "key": "d",  "header": "Hạn", "kind": "date", "numFmt": "dd/mm/yyyy" },
        { "key": "n",  "header": "Đếm", "kind": "auto", "formula": "=COUNTIF(...,A{r})", "flags": {"Quá hạn": "RED"} },
        { "key": "go", "header": "Đến", "kind": "link", "formula": "=HYPERLINK(\"#'S'!A\"&MATCH(B{r},'S'!$A:$A,0),\"↗\")" }
      ],
      "rows": [ { "id": "REQ-001", "st": "Mới" } ],     // objects by key, or arrays by position
      "blankRows": 50 },                                // empty input rows (light yellow)
    { "name": "Danh_muc", "kind": "lists", "spare": 10,
      "lists": { "Trang_thai": [["Mới", "BLUE"], ["Xong", "GREEN"]], "Moc": ["M0", "M1"] } }
  ]
}
```

- Table sheets also take `"merges": ["A5:A9"]`, `"fills": [["A5:B9", "ORANGE"]]` and column `"hidden": true` (used by `tools/mece_tree_build.mjs` for the merged question tree).
- `{r}` in a formula = current row. Cell values starting with `=` are formulas.
- Colours (keep < 10 per workbook): GREEN done, YELLOW waiting, RED blocked/late, BLUE info, GREY not needed, PURPLE, ORANGE, TEAL.
- Input cells light yellow, formula cells grey (legend on the start sheet).
- Lists live only on the `lists` sheet; `spare` blank rows let users add values without breaking dropdowns.
- Check the result: `python3 ~/.orca/bots/product-owner/tools/xlsx_outline.py <out.xlsx> 6` (sheets, freeze, dropdowns, formulas, first rows).
