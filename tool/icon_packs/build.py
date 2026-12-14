#!/usr/bin/env python3
"""Builds the logo packs on xpenc.in/icons (GitHub #244).

Reads tool/icon_packs/packs.json and writes, under website/icons/:

  packs/xpenc-icons-<id>.json   one pack per country or region
  index.json                    what the page (and anyone else) lists

A logo is either a Simple Icons mark (CC0, https://simpleicons.org) or a
monogram: up to 4 characters on the brand's colour. Simple Icons comes from
its npm package, unpacked somewhere:

  npm pack simple-icons@16 && tar xzf simple-icons-*.tgz
  python3 tool/icon_packs/build.py --simple-icons package

Fails, writing nothing, on an unknown slug, a bad id or colour, or a
duplicate.
"""

import argparse
import datetime
import json
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
SPEC = os.path.join(ROOT, 'tool', 'icon_packs', 'packs.json')
OUT = os.path.join(ROOT, 'website', 'icons')

FORMAT = 'xpenc-icon-pack'
INDEX_FORMAT = 'xpenc-icon-index'
# The first XPENC that reads icon packs.
MIN_APP_VERSION = '1.6.8'

PACK_ID = re.compile(r'^[a-z]{2,8}$')
LOGO_ID = re.compile(r'^[a-z0-9_]{1,24}$')
HEX = re.compile(r'^#[0-9A-F]{6}$')
# What a stored key looks like in the app: `logo:<pack>.<logo>`, and the
# icon-key column holds 40 characters.
MAX_KEY = 40

CREDITS = (
    'Logos are trademarks of their owners and are shown only to tell your '
    'accounts apart. Marks from Simple Icons (CC0 1.0, simpleicons.org); '
    'letter badges drawn by XPENC.'
)


def fail(message):
    print(f'icon packs: {message}', file=sys.stderr)
    sys.exit(1)


def load_simple_icons(folder):
    data = os.path.join(folder, 'data', 'simple-icons.json')
    if not os.path.exists(data):
        fail(f'no Simple Icons at {folder} (expected data/simple-icons.json)')
    with open(data, encoding='utf-8') as f:
        raw = json.load(f)
    icons = raw if isinstance(raw, list) else raw['icons']
    by_slug = {i['slug']: i for i in icons if 'slug' in i}
    return by_slug, os.path.join(folder, 'icons')


def svg_path(icons_dir, slug):
    with open(os.path.join(icons_dir, f'{slug}.svg'), encoding='utf-8') as f:
        svg = f.read()
    m = re.search(r'<path d="([^"]+)"', svg)
    if not m or 'viewBox="0 0 24 24"' not in svg:
        fail(f'{slug}.svg is not a single 24×24 path')
    return m.group(1)


def build_logo(pack_id, raw, groups, si, icons_dir):
    logo_id = raw.get('id', '')
    where = f'{pack_id}.{logo_id}'
    if not LOGO_ID.match(logo_id):
        fail(f'{where}: id must be [a-z0-9_], at most 24 characters')
    if len(f'logo:{pack_id}.{logo_id}') > MAX_KEY:
        fail(f'{where}: key longer than {MAX_KEY} characters')
    name = (raw.get('name') or '').strip()
    if not name or len(name) > 60:
        fail(f'{where}: needs a name, at most 60 characters')
    if raw.get('group') not in groups:
        fail(f'{where}: unknown group {raw.get("group")!r}')
    logo = {'id': logo_id, 'name': name, 'group': raw['group']}
    if 'si' in raw:
        slug = raw['si']
        if slug not in si:
            fail(f'{where}: Simple Icons has no {slug!r}')
        logo['color'] = raw.get('color') or f'#{si[slug]["hex"].upper()}'
        logo['path'] = svg_path(icons_dir, slug)
    elif 'text' in raw:
        text = raw['text']
        if not (1 <= len(text) <= 4) or text != text.strip():
            fail(f'{where}: text must be 1 to 4 characters')
        logo['color'] = raw.get('color', '')
        logo['text'] = text
    else:
        fail(f'{where}: needs "si" or "text"')
    if not HEX.match(logo['color']):
        fail(f'{where}: color must be #RRGGBB in capitals')
    aliases = raw.get('aliases') or []
    if aliases:
        if not all(isinstance(a, str) and 0 < len(a) <= 40 for a in aliases):
            fail(f'{where}: aliases must be short strings')
        logo['aliases'] = aliases
    return logo


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument('--simple-icons', required=True,
                        help="the unpacked simple-icons npm package")
    parser.add_argument('--date', default=datetime.date.today().isoformat(),
                        help='the "updated" date written into each pack')
    args = parser.parse_args()

    with open(SPEC, encoding='utf-8') as f:
        spec = json.load(f)
    groups = spec['groups']
    si, icons_dir = load_simple_icons(args.simple_icons)

    packs = []
    seen_packs = set()
    for raw in spec['packs']:
        pack_id = raw.get('id', '')
        if not PACK_ID.match(pack_id):
            fail(f'pack id {pack_id!r} must be 2 to 8 lowercase letters')
        if pack_id in seen_packs:
            fail(f'pack {pack_id} listed twice')
        seen_packs.add(pack_id)
        logos = []
        seen = set()
        for logo in raw['logos']:
            built = build_logo(pack_id, logo, groups, si, icons_dir)
            if built['id'] in seen:
                fail(f'{pack_id}.{built["id"]} listed twice')
            seen.add(built['id'])
            logos.append(built)
        pack = {
            'format': FORMAT,
            'version': 1,
            'id': pack_id,
            'name': raw['name'],
        }
        if raw.get('nativeName'):
            pack['nativeName'] = raw['nativeName']
        pack.update({
            'flag': raw.get('flag', ''),
            'countries': raw.get('countries', []),
            'updated': args.date,
            'minAppVersion': MIN_APP_VERSION,
            'credits': CREDITS,
            'groups': {g: groups[g] for g in groups
                       if any(l['group'] == g for l in logos)},
            'logos': logos,
        })
        packs.append(pack)

    os.makedirs(os.path.join(OUT, 'packs'), exist_ok=True)
    listed = []
    for pack in packs:
        file = f'packs/xpenc-icons-{pack["id"]}.json'
        body = json.dumps(pack, ensure_ascii=False, separators=(',', ':')) + '\n'
        with open(os.path.join(OUT, file), 'w', encoding='utf-8') as f:
            f.write(body)
        entry = {k: pack[k] for k in ('id', 'name', 'nativeName', 'flag', 'countries')
                 if k in pack}
        entry.update({
            'file': file,
            'bytes': len(body.encode('utf-8')),
            'count': len(pack['logos']),
            'updated': pack['updated'],
        })
        listed.append(entry)

    index = {
        'format': INDEX_FORMAT,
        'version': 1,
        'minAppVersion': MIN_APP_VERSION,
        'credits': CREDITS,
        'packs': listed,
    }
    with open(os.path.join(OUT, 'index.json'), 'w', encoding='utf-8') as f:
        json.dump(index, f, ensure_ascii=False, indent=1)
        f.write('\n')
    total = sum(p['count'] for p in listed)
    print(f'{len(listed)} packs, {total} logos → website/icons/')


if __name__ == '__main__':
    main()
