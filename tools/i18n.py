#!/usr/bin/env python3
# Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
# The interface in other languages, from English (Qt Linguist).
#   tools/i18n.py            update i18n/<app>_<lang>.ts from the sources, fill
#                            them from i18n/<lang>.json (English → that
#                            language), compile them to .qm (built into the app)
#   tools/i18n.py missing es print the English strings es.json lacks (as JSON)
# A new language: add i18n/<lang>.json and run it. In every language "add-on"
# stays "add-on" (with the language's own endings: add-on-uri, add-on-ul…). A source said with a
# comment (qsTr("Show", "the series…")) is looked up first as
# "Show\u0004the series…".
import glob, json, os, re, subprocess, sys
import xml.etree.ElementTree as ET

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
APP = 'aris' if os.path.exists(os.path.join(ROOT, 'assets/icons/aris.svg')) else 'visiv'
BIN = os.environ.get('QT_BIN', '/usr/lib/qt6/bin')

def langs():
    return sorted(os.path.splitext(os.path.basename(p))[0] for p in glob.glob(os.path.join(ROOT, 'i18n', '*.json')))

def ts_path(lang):
    return os.path.join(ROOT, 'i18n', f'{APP}_{lang}.ts')

def update(lang):
    subprocess.run([os.path.join(BIN, 'lupdate'), '-locations', 'none', '-silent', '-no-obsolete', '-extensions', 'cpp,h,qml,js,mm',
                    'qml', 'src', '-ts', ts_path(lang)], cwd=ROOT, check=True)

def sources(lang):
    tree = ET.parse(ts_path(lang))
    return tree, [m for m in tree.getroot().iter('message')]

def fill(lang):
    words = json.load(open(os.path.join(ROOT, 'i18n', f'{lang}.json'), encoding='utf-8'))
    tree, messages = sources(lang)
    root = tree.getroot()
    root.set('language', lang)
    missing = 0
    for m in messages:
        src = m.find('source').text or ''
        comment = m.find('comment')
        t = m.find('translation')
        if t is None:
            t = ET.SubElement(m, 'translation')
        for c in list(t):
            t.remove(c)
        t.text = None
        # (one English word for two things: "source\u0004comment" in the json)
        value = words.get(src + '\u0004' + comment.text) if comment is not None and comment.text else None
        if value is None:
            value = words.get(src)
        if value is None:
            t.set('type', 'unfinished')
            missing += 1
            continue
        t.attrib.pop('type', None)
        if m.get('numerus') == 'yes':
            for form in (value if isinstance(value, list) else [value, value]):
                ET.SubElement(t, 'numerusform').text = form
        else:
            t.text = value[0] if isinstance(value, list) else value
    tree.write(ts_path(lang), encoding='utf-8', xml_declaration=True)
    subprocess.run([os.path.join(BIN, 'lrelease'), '-silent', ts_path(lang)], cwd=ROOT, check=True)
    return missing

if __name__ == '__main__':
    if len(sys.argv) >= 3 and sys.argv[1] == 'missing':
        lang = sys.argv[2]
        update(lang)
        words = json.load(open(os.path.join(ROOT, 'i18n', f'{lang}.json'), encoding='utf-8'))
        _, messages = sources(lang)
        out = sorted({m.find('source').text or '' for m in messages} - set(words))
        print(json.dumps(out, ensure_ascii=False, indent=1))
        sys.exit(0)
    for lang in langs():
        update(lang)
        print(lang, 'untranslated:', fill(lang))
