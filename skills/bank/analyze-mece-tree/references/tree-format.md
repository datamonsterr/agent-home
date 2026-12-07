# Tree JSON format (`tools/mece_tree_build.mjs`)

`node ~/.orca/bots/product-owner/tools/mece_tree_build.mjs <tree.json> [out.xlsx]`

Full example: `../templates/example-promo-abuse.json`. Only `tree` is required.

```jsonc
{
  "file": "Out.xlsx",                       // optional, else argv[2] or <tree>.xlsx
  "title": "...", "purpose": "...", "scope": "...", "status": "Nháp", "updated": "30/11/2026", "owner": "...",
  "verdicts": [["Có bằng chứng cứng", "GREEN"], ["Chưa có bằng chứng cứng", "YELLOW"], ["Không phải gian lận", "GREY"]],
                                            // default: Trả lời được (có bằng chứng) / Chỉ có dấu hiệu / Chưa biết / Không phải vấn đề
  "w5": [{ "id": "W1", "dim": "What", "q": "...", "a": "...", "conf": "✓ Đã xác nhận", "src": "SRC-01", "gap": "Q-01" }],
  "principles": [{ "id": "FP-01", "claim": "...", "type": "Giả định", "keep": "Cần kiểm", "why": "...", "kill": "...", "used": "C1.2" }],
  "m5": [{ "m": "Man", "q": "...", "a": "...", "why": ["...", "..."], "root": "...", "conf": "~ Suy luận", "used": "C1" }],
  "tree": {
    "q": "Root question?", "lens": "What", "ce": "why the options are exhaustive", "me": "tie rule (optional)",
    "options": [
      { "a": "Answer text", "test": "how to decide from data",
        "q": "Next question?", "lens": "Man", "ce": "...", "options": [ /* ≥ 2 */ ] },
      { "a": "Answer text", "code": "L1", "name": "Leaf scenario", "verdict": "Có bằng chứng cứng",
        "evidence": "decisive fact", "review": "Chờ duyệt", "note": "" }      // leaf: `code` on the option, or `"leaf": {...}`
    ]
  },
  "qna_groups": ["..."], "roles": ["..."],   // extra dropdown values (values used in qna are added automatically)
  "qna": [{ "id": "Q-01", "group": "...", "q": "...", "who": "...", "prio": "Cao", "asked": false,
            "know": "~ ...", "impact": "what changes on the tree", "leaves": ["L1", "Tất cả"],   // max 6
            "answer": "", "etype": "Tài liệu / quy định", "src": "SRC-01", "by": "", "date": "", "note": "" }],
  "qna_blank": 40,                          // empty QnA rows for later questions
  "source_types": ["..."],
  "sources": [{ "id": "SRC-01", "name": "...", "desc": "...", "url": "...", "type": "Công khai", "status": "Đã đọc", "date": "" }]
}
```

Lists (sheet `Danh mục`): `Lang_kinh` = Man, Method, Machine, Measure, Milieu, Material, What, Who, When, Where, Why, How · `Do_tin` = ✓ Đã xác nhận, ~ Suy luận, ? Chưa biết · `Loai_dieu` = Vật lý / toán, Quy định / hợp đồng, Số đo có nguồn, Thói quen / so sánh, Giả định · `Giu_bo` = Giữ làm nguyên lý, Cần kiểm, Bỏ · `Uu_tien` = Cao, Trung bình, Thấp, Không cần nữa · `Duyet` = Chờ duyệt, Đã duyệt, Cần sửa.

Question codes (sheet `Câu hỏi`) follow the path: `C0` root, `C2` the question after option 2 of the root, `C2.1` after option 1 of `C2`. Use them in `principles[].used` and `m5[].used`.

QnA status (auto): `0 Chưa trả lời` (no answer) → `1 Thiếu nguồn` (answer, no source) → `2 Chờ xác nhận` (no confirmer) → `3 Đã kết luận`; `Không cần nữa` when priority says so. `Cây` column `Câu hỏi mở` counts QnA rows naming the leaf whose status is not 3 / not needed.
