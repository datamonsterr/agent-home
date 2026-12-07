---
name: return-files
description: Hand finished files (deck .html, .md, .docx, .xlsx) back to the owner so they can open them from Orca. Use whenever a reply gives the owner a file, or the owner says a path "cannot open" or asks to "give me the file / link".
---

# Return files to the owner

The owner reads chats in the Orca desktop app; our files live on the headless server. A bare server path (`~/.orca/bots/...`) does not open for them. Owner confirmed: copying the files into the chat's Orca scratch folder works.

## Steps

1. Pick the final versions only (latest deck, talk track, analysis, outline). Read each file before sending; never send a file you have not seen.
2. Copy (never move) each file into this chat's scratch folder:
   ```bash
   cp <file> "$ORCA_CHAT_SCRATCH_DIR"/
   ```
   `$ORCA_CHAT_SCRATCH_DIR` is set per chat (e.g. `~/.config/orca/chat-scratch/<id>`). If it is empty, say so and fall back to step 4.
3. In the reply, give one line per file: a bold label plus the full absolute path in the scratch folder. Say which version each file is, and if an outline (dàn ý) is older than the deck, list what changed since.
4. Other places:
   - Slack thread that woke you: `orca bot reply --text "..." --file <path>` (repeat `--file`), all files in one call.
   - A page the owner or others will share: publish with the Artifact tool and give the link.
   - Nothing works: paste the content (short text files) and say the file could not be sent.
5. Keep the originals where they are; the scratch copy is for opening, not the source of truth. Re-copy after every new version.
