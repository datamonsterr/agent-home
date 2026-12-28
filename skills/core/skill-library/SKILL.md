---
name: skill-library
description: Find and load a skill from the shared library (about 160 skills in sets such as frontend, mobile, rust, testing, devops, product, ai-data). Use when a task needs specialist guidance that no listed skill covers, or when the user names a skill that is not listed.
---

# Skill library

Most skills are not listed in your context. They live in one library on this machine, grouped in sets. The search is local: no network, no API key.

`S` below is this skill's `scripts/skills.py`.

```bash
python3 S                     # list the sets
python3 S rust                # list the skills in a set
python3 S docker compose      # search names, descriptions and sets
python3 S use vitest          # print a skill, with its folder
```

1. Search with 1 to 3 words from the task, or open the matching set.
2. Load the one skill that fits best with `use`. Load a second only if the task clearly spans two areas.
3. Follow it. Relative paths in it start at the folder printed on the first line.

If nothing fits, continue without one. Do not load a skill for work you can already do well.
