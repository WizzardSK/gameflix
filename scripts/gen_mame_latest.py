#!/usr/bin/env python3
"""Writes mame_latest.tsv: for every MAME set that changed after the base of
the Internet Archive item mame-roms-non-merged ("MAME ROMs (non-merged)", 0.281),
the newest update folder holding it ("(v0.288 to v0.289) - Update"), so the
launchers fetch the set as the core's MAME (0.289) wants it. A set not listed
is unchanged since the base.

    python3 scripts/gen_mame_latest.py > mame_latest.tsv
"""
import json, re, urllib.request
d = json.load(urllib.request.urlopen('https://archive.org/metadata/mame-roms-non-merged'))
best = {}
for f in d['files']:
    m = re.match(r'MAME ROMs \(non-merged\) (\(v0\.(\d+) to v0\.(\d+)\) - Update)/(.+)\.zip$', f['name'])
    if not m:
        continue
    ver, set_ = int(m.group(3)), m.group(4)
    if set_ not in best or best[set_][0] < ver:
        best[set_] = (ver, m.group(1))
for s in sorted(best):
    print(f'{s}\t{best[s][1]}')
