"""Audit the candidate against the published asset and optional review exports."""
import re
import sqlite3
import sys
from pathlib import Path

def read(path):
    return sqlite3.connect(Path(path).resolve().as_uri() + '?mode=ro', uri=True)

def table(db, name):
    return set(db.execute('select * from ' + name))

def normalize(text):
    return re.sub(r'[^\w]+', '', text.replace('ي', 'ی').replace('ك', 'ک'))

old = read(sys.argv[1])
new = read('assets/hoda.db')
assert new.execute('pragma integrity_check').fetchone() == ('ok',)
assert not new.execute('pragma foreign_key_check').fetchall()
for name, in old.execute("select name from sqlite_master where type='table'"):
    if name not in ('martyrs', 'martyr_legacy', 'sqlite_sequence'):
        assert table(old, name) == table(new, name), name
cols = 'id,name,year,place,excerpt,notif_excerpt,source_url,source_id,attribution'
active = list(new.execute('select ' + cols + ',stable_slot from martyrs'))
archived = {r[0]: r for r in new.execute('select ' + cols + ' from martyr_legacy')}
by_id = {r[0]: r for r in active}
assert len(active) == len(by_id) == 313 and len(archived) == 191
assert {r[-1] for r in active} == {r[0] for r in old.execute('select stable_slot from martyrs')}
assert not by_id.keys() & archived.keys()
for name in ('martyrs', 'martyr_legacy'):
    for row in old.execute('select ' + cols + ' from ' + name):
        if row[0] in archived:
            assert tuple(v or '' for v in row) == tuple(v or '' for v in archived[row[0]]), row[0]
        else:
            assert by_id[row[0]][1] == row[1], row[0]
assert all(len({normalize(r[i]) for r in active}) == 313 for i in (1, 4, 5))
assert len({r[7] for r in active}) == 313
for _, _, _, _, text, notice, url, _, _, _ in active:
    assert url.startswith('https://') and notice and len(notice) <= 115
    assert notice in text and (len(text) > 115 or text == notice)
    assert 'http' not in notice
if len(sys.argv) == 4:
    assert table(new, 'martyrs') == table(read(sys.argv[2]), 'martyrs')
    assert table(new, 'martyr_legacy') == table(read(sys.argv[3]), 'martyr_legacy')
print('0.2.4 SQLite PASS: 313 active, 191 archived; stable IDs and all other content preserved')
