---
name: return-files
description: Give the owner files (deck, talk track, outline, analysis, review) in an Orca group or chat so they can open them. Use whenever a reply hands over a file or the owner says a path cannot be opened.
---

# Return files to the owner in Orca

Learned 2026-12-02: the owner could not open a plain path into another bot's folder (`~/.orca/bots/product-owner/...`). Copying the file into this chat's Orca scratch folder and giving that path worked; the owner confirmed it.

## Steps

1. Find the latest version of each file the owner needs (`ls -t <folder> | head`). If a newer version exists only for some files, say which file carries the newest changes.
2. Copy every file into the chat folder, keeping its name:
   `cp <file> ... "$ORCA_CHAT_SCRATCH_DIR"/`
   Check it landed: `ls -la "$ORCA_CHAT_SCRATCH_DIR" | tail`.
3. In the reply, one line per file: bold label, then the full absolute path of the copy in backticks.
   `**Dàn ý:** \`~/.config/orca/chat-scratch/<id>/Deck_v11_DanY.md\``
   Use the expanded path the shell prints, never `$ORCA_CHAT_SCRATCH_DIR` or `~`.

## Do not

- Give only the original path into another bot's home, or a shortened path.
- Use `orca bot reply --file`: it attaches only in a Slack thread that woke me and does nothing in an Orca group.
- Paste a long file inline instead of copying it, unless the copy fails.
- Publish a public link (`orca artifacts share`) unless the owner asks for that.
