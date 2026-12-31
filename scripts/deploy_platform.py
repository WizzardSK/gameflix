#!/usr/bin/env python3
"""Puts one platform of a single-platform build (generate.sh with ONLY=<key>)
into the deployed site: its page, and its lines of the launchers' data
(retroarch.sh, urls.sh, launch.tsv) in place of the deployed ones. The other
platforms' lines stay as deployed, as the build lists only this platform's
sources. Writes the platform's new game count into a copy of the deployed
menu, for menu.sh to rebuild the front page from.

    deploy_platform.py SITE BUILD KEY MENU_OUT

A platform the site has no lines of yet (a new one) gets them after the
lines of the platform before it in systems.csv, and its menu line is added
to the copy of the menu. mame_deps.tsv, which a new MAME platform needs a
row of, is copied from the build as well."""
import os
import re
import shutil
import sys

site, build, key, menu_out = sys.argv[1:5]


def platform_line(line, name):
    """Whether a line of the launcher file NAME belongs to the platform."""
    if name == 'launch.tsv':
        return line.startswith('/%s/' % key)
    return line.lstrip().startswith('*"/%s/' % key)


def lines(path):
    with open(path, encoding='utf-8', newline='') as f:
        return f.read().splitlines(keepends=True)


def line_key(line, name):
    """The platform a line of the launcher file NAME belongs to, or None."""
    m = re.match(r'/([^/]+)/' if name == 'launch.tsv' else r'\s*\*"/([^/]+)/', line)
    return m.group(1) if m else None


# systems.csv order: where a new platform's lines go
order = []
with open('systems.csv', encoding='utf-8') as f:
    for row in f.read().splitlines()[1:]:
        k = row.split(',', 1)[0]
        if k:
            order.append(k)


def insert_at(old, name):
    """Index after the last line of the nearest platform before KEY in
    systems.csv that the file has lines of; else after its last platform
    line."""
    last = {}
    for i, line in enumerate(old):
        k = line_key(line, name)
        if k:
            last[k] = i
    if not last:
        sys.exit('deploy_platform: %s has no platform lines at all' % name)
    before = order[:order.index(key)] if key in order else []
    for k in reversed(before):
        if k in last:
            return last[k] + 1
    return max(last.values()) + 1


for name in ('retroarch.sh', 'urls.sh', 'launch.tsv'):
    old = lines(os.path.join(site, name))
    new = [line for line in lines(os.path.join(build, name)) if platform_line(line, name)]
    at = [i for i, line in enumerate(old) if platform_line(line, name)]
    if not new:
        sys.exit('deploy_platform: the build wrote no %s lines of %s' % (name, key))
    if at:
        kept = [line for i, line in enumerate(old) if i not in set(at)]
        first = at[0]
    else:
        kept = old
        first = insert_at(old, name)
        print('deploy_platform: %s: %s is new, its lines go in at line %d' % (name, key, first + 1))
    out = kept[:first] + new + kept[first:]
    with open(os.path.join(site, name), 'w', encoding='utf-8', newline='') as f:
        f.writelines(out)
    print('deploy_platform: %s: %d lines of %s replaced by %d' % (name, len(at), key, len(new)))

shutil.copyfile(os.path.join(build, key + '.html'), os.path.join(site, key + '.html'))
if key == 'webos': shutil.copyfile(os.path.join(build, 'webos_opts.tsv'), os.path.join(site, 'webos_opts.tsv'))
if key == 'falcon': shutil.copyfile(os.path.join(build, 'falcon_files.tsv'), os.path.join(site, 'falcon_files.tsv'))
if os.path.exists(os.path.join(build, 'mame_deps.tsv')): shutil.copyfile(os.path.join(build, 'mame_deps.tsv'), os.path.join(site, 'mame_deps.tsv'))

# the count from the build's menu line into a copy of the deployed menu
pattern = re.compile(r'^(<a href="%s\.html" target="main">.*</a> <small>)([0-9]*)(</small><br />)$' % re.escape(key))
count = None
for line in lines(os.path.join(build, 'systems.html')):
    m = pattern.match(line.rstrip('\r\n'))
    if m:
        count = m.group(2)
if count is None:
    sys.exit('deploy_platform: the build\'s menu has no line for %s' % key)
menu = lines(os.path.join(site, 'systems.html'))
found = False
with open(menu_out, 'w', encoding='utf-8', newline='') as f:
    for line in menu:
        m = pattern.match(line.rstrip('\r\n'))
        found = found or bool(m)
        f.write(m.group(1) + count + m.group(3) + '\n' if m else line)
    if not found:
        # menu.sh reads the counts by page, wherever the line is
        f.write('<a href="%s.html" target="main">%s</a> <small>%s</small><br />\n' % (key, key, count))
print('deploy_platform: %s.html, %s games' % (key, count))
