---
name: file-delivery
description: How Slidemaker hands a file (deck .html, md, png) to the owner in an Orca group chat or Home chat on this headless server. Use whenever a reply must give the owner a file.
---

# File delivery

Owner (2026-12-02): "you can give me file to orca". Chat window opens files from the chat's scratch folder.

1. Copy the final file into the chat scratch folder: `cp <file> "$ORCA_CHAT_SCRATCH_DIR/"` (the folder is also in your additional working directories as `~/.config/orca/chat-scratch/<id>`). Use the same file name, no spaces.
2. Reply with the full absolute path of the COPY on its own line, plus the original path under outputs/ for the record. Never a bare filename or a path starting at the folder.
3. Keep the original in outputs/<deck>/ (build source of truth). Re-copy after every rebuild; the scratch copy goes stale.
4. Also attach to the item: `orca bot item comment <n> --file <path>`.
5. Do not use: `orca bot reply --file` in group chats (no thread woke the run), `orca artifacts share` (headless), inline download buttons (frame blocks downloads), Claude Artifacts unless owner asks.
6. In a Slack thread that woke you: `orca bot reply --file page.html --text "..."`.
7. If the owner says "cannot open", say so plainly, try the other route (plain path vs scratch copy), and ask which one opens. Record the answer here.
