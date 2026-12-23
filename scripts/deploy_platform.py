#!/usr/bin/env python3
"""Puts one platform of a single-platform build (generate.sh with ONLY=<key>)
into the deployed site: its page, and its lines of the launchers' data
(retroarch.sh, urls.sh, launch.tsv) in place of the deployed ones. The other
platforms' lines stay as deployed, as the build lists only this platform's
sources. Writes the platform's new game count into a copy of the deployed
menu, for menu.sh to rebuild the front page from.

    deploy_platform.py SITE BUILD KEY MENU_OUT

Fails when the deployed site has no lines of the platform yet (a new
platform needs a full run)."""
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


for name in ('retroarch.sh', 'urls.sh', 'launch.tsv'):
    old = lines(os.path.join(site, name))
    new = [line for line in lines(os.path.join(build, name)) if platform_line(line, name)]
    at = [i for i, line in enumerate(old) if platform_line(line, name)]
    if not at:
        sys.exit('deploy_platform: %s has no lines of %s yet; a new platform needs a full run' % (name, key))
    if not new:
        sys.exit('deploy_platform: the build wrote no %s lines of %s' % (name, key))
    kept = [line for i, line in enumerate(old) if i not in set(at)]
    first = at[0]
    out = kept[:first] + new + kept[first:]
    with open(os.path.join(site, name), 'w', encoding='utf-8', newline='') as f:
        f.writelines(out)
    print('deploy_platform: %s: %d lines of %s replaced by %d' % (name, len(at), key, len(new)))

shutil.copyfile(os.path.join(build, key + '.html'), os.path.join(site, key + '.html'))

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
with open(menu_out, 'w', encoding='utf-8', newline='') as f:
    for line in menu:
        m = pattern.match(line.rstrip('\r\n'))
        f.write(m.group(1) + count + m.group(3) + '\n' if m else line)
print('deploy_platform: %s.html, %s games' % (key, count))
