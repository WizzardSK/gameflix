#!/usr/bin/env python3
"""The index of the site-wide search (systems.html): every game of every
platform page, as the page shows its name. Written as search.tsv beside the
pages: a header line of the systems ("page|Name" tab-separated), then one line
per system and title, "systemindex<TAB>title". A title is the name without
its (...) and [...] tags, once per system: the regions and versions of a game
are one line, and the platform page's filter, which search.html opens with
the title, shows them all. Usage: search_index.py <site dir>"""
import json, os, re, sys

site = sys.argv[1]
systems = []   # (page, display name), in the menu's order
for m in re.finditer(r'<a href="([^"#]+)\.html" target="main">([^<]+)</a>', open(os.path.join(site, 'systems.html'), encoding='utf-8').read()):
    if m.group(1) not in [s[0] for s in systems]:
        systems.append((m.group(1), m.group(2)))

def names(page):
    txt = open(os.path.join(site, page + '.html'), encoding='utf-8', errors='replace').read()
    gen = re.search(r'generate(\w+)Links\(', txt)
    kind = gen.group(1) if gen else 'File'
    for block in re.finditer(r'fileNames = \[\n(.*?)\n\]', txt, re.S):
        for line in block.group(1).split('\n'):
            line = line.rstrip(',')
            try:
                s = json.loads(line, strict=False)   # the fields are separated by real tabs
            except ValueError:
                continue
            f = s.split('\t')
            if kind == 'File':
                yield f[1] if len(f) > 1 and f[1] else re.sub(r'\.[^.]+$', '', f[0]).split('/')[-1]
            elif kind in ('Tic', 'LrNX'):
                yield f[2] if kind == 'Tic' and len(f) > 2 else (f[2] if len(f) > 2 else f[-1])
            else:   # Pico, Vox, Wasm
                yield f[1] if len(f) > 1 else f[0]

out = ['\t'.join(p + '|' + n for p, n in systems)]
for i, (page, _) in enumerate(systems):
    if not os.path.exists(os.path.join(site, page + '.html')):
        continue
    seen = set()
    for n in names(page):
        n = re.sub(r'\s*[\(\[][^\)\]]*[\)\]]', '', n.replace('\t', ' ').replace('\n', ' ')).strip()
        if n and n.lower() not in seen:
            seen.add(n.lower()); out.append(f'{i}\t{n}')
open(os.path.join(site, 'search.tsv'), 'w', encoding='utf-8').write('\n'.join(out) + '\n')
print(len(out) - 1, 'names of', len(systems), 'systems')
