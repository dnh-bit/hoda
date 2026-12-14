"""Build the content asset from the verified 0.2.1+21 features asset and local editorial files."""
import argparse
import collections
import hashlib
import json
from pathlib import Path
import re
import sqlite3
import tempfile
from urllib.parse import urlsplit

ROOT = Path(__file__).resolve().parents[1]
DATA = ROOT / 'content' / 'revision22'
BASE = '8a948c7d2f7c43c679bad5ac17cf033e9cc4195fa851b9d09f29ec1fa20cedfd'


def norm(s):
    return ''.join(c for c in s.translate(str.maketrans('أإآؤئيةكى', 'اااويیهکی'))
                   if c.isalpha() and c != 'ـ')


def who(s):
    return norm(re.sub(r'\(.*?\)|\b(?:سردار|شهیده?|امیر|حاج|جانباز|روحانی)\b', '', s))


def read(file):
    return json.loads((DATA / (file + '.json')).read_text(encoding='utf8'))


def check(ok, why):
    if not ok:
        raise ValueError(why)


def build(db):
    wisdom, old, wills = map(read, ('wisdoms', 'audit-old', 'wills'))
    check([w['number'] for w in wisdom] == list(range(1, 314)), 'local sequence')
    check([w['reference_number'] for w in wisdom] ==
          [i for i in range(1, 316) if i not in (197, 260)], 'edition sequence')
    for rows, fields in [(wisdom, ['arabic', 'farsi', 'tafsir']),
                         (wills, ['name', 'excerpt', 'notif_excerpt'])]:
        for field in fields:
            seen = {norm(r[field]) for r in rows}
            check('' not in seen and len(seen) == len(rows), field)
    check([w['id'] for w in wills] == list(range(224, 359)), 'new will IDs')
    by_id = {w['id']: w for w in wisdom}
    extra = {w['reference_number']: w for w in read('archive')}
    check(set(extra) == {r['reference'] for r in old if r['target'] is None and r['reference']}, 'archive')
    before = dict(db.execute('SELECT id, arabic FROM nahj_wisdoms'))
    check([r['old_number'] for r in old] == list(range(1, 201)), 'baseline')
    check(set(before) == {r['id'] for r in old}, 'audit coverage')
    db.execute('DROP TABLE nahj_wisdoms')
    db.execute('''CREATE TABLE nahj_wisdoms(
        id INTEGER PRIMARY KEY, number INTEGER NOT NULL UNIQUE,
        arabic TEXT NOT NULL UNIQUE, farsi TEXT NOT NULL, translator TEXT,
        tafsir TEXT NOT NULL, reference_number INTEGER NOT NULL UNIQUE, source_url TEXT)''')
    db.executemany('''INSERT INTO nahj_wisdoms VALUES
        (:id,:number,:arabic,:farsi,:translator,:tafsir,:reference_number,:source_url)''', wisdom)
    db.execute('''CREATE TABLE nahj_legacy(id INTEGER PRIMARY KEY, number INTEGER,
        arabic TEXT, farsi TEXT, translator TEXT, tafsir TEXT, reference_number INTEGER, target INTEGER)''')
    for r in old:
        key, target = r['id'], r['target']
        check(hashlib.sha256(before[key].encode()).hexdigest() == r['original_sha256']
              and before[key] == r['old_arabic'], key)
        if target is not None:
            check(by_id[target]['reference_number'] == r['reference'], key)
        if key == target:
            continue
        check(key not in by_id, key)
        # Keep the actual older reading for ambiguous/compound items.
        if r['old_number'] == 109:
            parts = [w for w in wisdom if w['reference_number'] in r['parallel_parts']]
            check(len(parts) == 3, 'combined legacy item')
            db.execute('INSERT INTO nahj_legacy VALUES(?,?,?,?,?,?,?,?)',
                       (key, 109, before[key], ' '.join(w['farsi'] for w in parts),
                        'برگردان پیشنهادی هُدا',
                        'این مدخل قدیمی سه حکمت مستقل ۱۴۱، ۱۴۲ و ۱۴۳ را کنار هم آورده است.',
                        None, None))
        elif target is not None or r['reference'] in extra:
            w = by_id[target] if target is not None else extra[r['reference']]
            db.execute('INSERT INTO nahj_legacy VALUES(?,?,?,?,?,?,?,?)',
                       (key, r['old_number'], w['arabic'], w['farsi'], w.get('translator','برگردان پیشنهادی هُدا'),
                        w['tafsir'] + (' ' + r['variant_note'] if 'variant_note' in r else ''),
                        w['reference_number'], target))
        else:
            db.execute('INSERT INTO nahj_legacy VALUES(?,?,?,?,?,?,?,?)',
                       (key, r['old_number'], before[key],
                        'متن بایگانی‌شده از نسخهٔ پیشین است. برای این صورت از متن در مجموعهٔ جدید ترجمهٔ تأییدشده‌ای نداریم.',
                        None, None, None, target))
    db.execute('ALTER TABLE martyrs ADD COLUMN source_url TEXT')
    db.execute('ALTER TABLE martyrs ADD COLUMN source_id TEXT')
    names = collections.defaultdict(list)
    for key, name in db.execute('SELECT id,name FROM martyrs'):
        names[who(name)].append(key)
    print('Possible older name collisions:', [v for v in names.values() if len(v)>1])
    # Keep old identifiers and originals for deep links, never reuse them.
    # Three title/alias collisions and two uncertain shorter name forms.
    db.execute("CREATE TABLE martyr_legacy AS SELECT * FROM martyrs WHERE id IN (160,193,216,95,126)")
    db.execute("DELETE FROM martyrs WHERE id IN (SELECT id FROM martyr_legacy)")
    check(db.execute('SELECT count(*) FROM martyr_legacy').fetchone()[0] == 5, 'legacy')
    for w in wills:
        name = who(w['name'])
        check(name and name not in names, name)
        names[name].append(w['id'])
        domain, key = w['source_id'].split(':')
        u = urlsplit(w['source_url'])
        check(u.scheme == 'https' and u.hostname.removeprefix('www.') ==
              {'navideshahed':'navideshahed.com', 'tasnim':'tasnimnews.ir'}[domain]
              and '/' + key + '/' in u.path, w['source_url'])
        note = w['notif_excerpt']
        check(note.startswith('برداشت کوتاه') and w['excerpt'].startswith('خلاصه')
              and len(note) < 140 and not re.search(r'[a-zA-Z/:«»]|نوید شاهد|تسنیم', note), note)
    db.executemany('''INSERT INTO martyrs(id,name,excerpt,notif_excerpt,source_url,source_id)
        VALUES(:id,:name,:excerpt,:notif_excerpt,:source_url,:source_id)''', wills)
    for field in ['source_id', 'source_url']:
        db.execute(f'CREATE UNIQUE INDEX wills_{field} ON martyrs({field})')
    for table in ['martyrs','nahj_wisdoms']:
        check(db.execute(f'SELECT count(*) FROM {table}').fetchone()[0] == 313, table)
    check(db.execute('select count(distinct excerpt) from martyrs').fetchone()[0] == 313,
          'duplicate display text')
    check(len({who(row[0]) for row in db.execute('SELECT name FROM martyrs')}) == 313,
          'active normalized identities')
    print(collections.Counter(w['source_id'].split(':')[0] for w in wills))
    print(collections.Counter(r['status'] for r in old))
    db.commit()
    db.execute('VACUUM')
    check(db.execute('PRAGMA integrity_check').fetchall() == [('ok',)], 'integrity')
    check(not db.execute('PRAGMA foreign_key_check').fetchall(), 'foreign keys')


if __name__ == '__main__':
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument('previous', type=Path)
    p.add_argument('--output', type=Path, default=ROOT / 'assets/hoda.db')
    args = p.parse_args()
    raw = args.previous.read_bytes()
    check(args.previous.resolve() != args.output.resolve(), 'use a separate baseline')
    check(hashlib.sha256(raw).hexdigest() == BASE, 'wrong base asset')
    with tempfile.TemporaryDirectory(dir=args.output.parent) as tmp:
        file = Path(tmp) / 'content.db'
        file.write_bytes(raw)
        conn = sqlite3.connect(file)
        try:
            build(conn)
        finally:
            conn.close()
        file.replace(args.output)
    print('OK', hashlib.sha256(args.output.read_bytes()).hexdigest())
