#!/usr/bin/env python3
"""Browse the local skill library: sets, search, use."""
import json
import os
import re
import sys
from pathlib import Path

ROOT = Path(os.environ.get('SKILL_LIBRARY') or
            Path(os.environ.get('XDG_DATA_HOME') or Path.home() / '.local/share') / 'skill-library')


def words(text):
    # Drop a plural "s" so "migrations" finds "migration".
    return [w[:-1] if len(w) > 3 and w.endswith('s') and not w.endswith('ss') else w
            for w in re.findall(r'[a-z0-9]+', text.lower())]


def score(query, name, skill):
    names, sets, text = words(name), words(' '.join(skill['sets'])), words(skill['description'])
    total = 0
    for q in query:
        total += 8 if q in names else 4 if any(n.startswith(q) for n in names) else 0
        total += 3 if q in sets else 0
        total += 2 if q in text else 1 if any(t.startswith(q) for t in text) else 0
    return total * sum(q in names + sets + text for q in query)


def line(name, skill):
    text = skill['description']
    return f"{name} [{', '.join(skill['sets'])}]: {text if len(text) <= 180 else text[:179].rstrip() + '…'}"


def main(args):
    try:
        index = json.loads((ROOT / 'index.json').read_text())
    except OSError:
        return f'No skill library at {ROOT}. Run bin/skills-install in agent-home.'
    sets, skills = index['sets'], index['skills']
    if not args:
        for name, about in sets.items():
            print(f"{name} ({sum(name in s['sets'] for s in skills.values())}): {about}")
        return None
    if args[0] == 'use':
        if len(args) != 2 or args[1] not in skills:
            return f"Unknown skill: {' '.join(args[1:]) or '(none given)'}. Search for it first."
        folder = ROOT / 'skills' / args[1]
        print(f'Folder: {folder}\n\n{(folder / "SKILL.md").read_text()}')
        return None
    if len(args) == 1 and args[0] in sets:
        found = sorted(n for n, s in skills.items() if args[0] in s['sets'])
    else:
        query = words(' '.join(args))
        ranked = sorted((-score(query, n, s), n) for n, s in skills.items())
        found = [n for rank, n in ranked if rank < 0][:8]
    if not found:
        return 'No match. Try other words, or run without arguments to list the sets.'
    for name in found:
        print(line(name, skills[name]))
    print('\nLoad one with: use <name>')
    return None


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
