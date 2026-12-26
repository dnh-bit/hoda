"""Offline audit of Hoda's SQLite asset. Usage: python3 tool/audit_content.py [old.db]"""
from pathlib import Path
import hashlib
import re
import sqlite3
import sys
from urllib.parse import unquote

TABLES = {
    "verses": ("arabic", "farsi", "ref"),
    "hadiths": ("arabic", "farsi", "source"),
    "nahj_wisdoms": ("arabic", "farsi", "number"),
    "martyrs": ("name", "excerpt"),
    "zekr": ("day", "zekr_arabic", "zekr_farsi"),
    "salawat": ("title", "arabic"),
}
LINK = re.compile(r"https?:|ftp:|//|www\.|[a-z0-9-]+\.[a-z]{2,}\b", re.I)


def connect(path):
    db = sqlite3.connect(path.resolve().as_uri()+"?mode=ro", uri=True)
    db.row_factory = sqlite3.Row
    if db.execute("pragma integrity_check").fetchone()[0] != "ok":
        raise ValueError("integrity_check failed")
    return db


def audit(path):
    db = connect(path)
    print("SHA-256", hashlib.sha256(path.read_bytes()).hexdigest())
    print("integrity_check ok")
    nonempty = []
    links = []
    for table, fields in TABLES.items():
        rows = db.execute(f"select * from {table} order by id").fetchall()
        print(table, len(rows))
        for row in rows:
            for k in fields:
                if not str(row[k] or "").strip():
                    nonempty.append((table, row["id"], k))
            for k in row.keys():
                if isinstance(row[k],str) and LINK.search(unquote(row[k])):
                    links.append((table, row["id"], k))
    for i,t,n in db.execute('SELECT id,excerpt,notif_excerpt FROM martyrs'):
        if not (t and n and n.strip()==n and len(n)<=115 and (n==t if len(t)<=115 else n in t)):
            nonempty.append(('martyrs',i,'invalid notification'))
    print("missing or invalid fields", nonempty)
    print("fields containing links (includes citations)", links)
    for table, field in [("verses","ref"), ("hadiths","arabic"),
                         ("nahj_wisdoms","arabic"), ("nahj_wisdoms","farsi")]:
        ids = [r[0] for r in db.execute(
            f"select group_concat(id) from {table} group by {field} having count(*) > 1")]
        print("review repeated", table, field, ids)
    db.close()
    return bool(nonempty or any(k == "notif_excerpt" for _, _, k in links))


def compare(original, current):
    before = connect(original)
    after = connect(current)
    diff = []
    tables = [*TABLES, "sqlite_sequence", "shuffle_state"]
    for table in tables:
        query = f"select * from {table} order by 1"
        old = before.execute(query).fetchall()
        new = after.execute(query).fetchall()
        if len(old) != len(new):
            raise ValueError(f"row count changed in {table}")
        for a,b in zip(old,new):
            if a.keys() != b.keys():
                raise ValueError(f"column mismatch in {table}")
            diff.extend((table,a[0],k) for k in a.keys() if a[k] != b[k])
    print("changed fields", diff)
    before.close()
    after.close()


if __name__ == "__main__":
    asset = Path(__file__).resolve().parents[1] / "assets" / "hoda.db"
    if len(sys.argv) > 1:
        original = Path(sys.argv[1])
        print("ORIGINAL")
        audit(original)
        compare(original, asset)
    print("CURRENT")
    sys.exit(int(audit(asset)))
