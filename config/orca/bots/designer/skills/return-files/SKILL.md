---
name: return-files
description: Give the owner files (md, html, png, docx) they can open from an Orca chat or group, instead of bare paths under bot homes. Use whenever a reply hands over a file or the owner says "cannot open" / "give me the file".
---

# Return files to the owner

Bare paths like `~/.orca/bots/<bot>/outputs/...` don't open from Orca chat. Do this instead:

1. Pick the place:
   - **Slack thread that woke me:** `orca bot reply --text "..." --file <path>` (repeat `--file`, max 10). Done.
   - **Orca chat or shared group:** `--file` doesn't work there. Copy into this chat's scratch dir:
     ```bash
     dest="$ORCA_CHAT_SCRATCH_DIR"; cp <file>... "$dest"/
     ```
     If `ORCA_CHAT_SCRATCH_DIR` is unset, say so and fall back to an Artifact link (html/md) or paste content.
   - **Page or report meant to be read/shared:** publish with the Artifact tool and give its link.
2. Copy the latest version only; keep original filename (version in name).
3. Reply with each file's full absolute path in the scratch dir, one per line, bold label first. Note which version and what's not in it yet.
4. Never paste a whole long file inline unless both above fail.
