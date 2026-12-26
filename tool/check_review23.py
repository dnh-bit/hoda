"""Run from project root with original 21 and 22 ZIP or DB paths as arguments. No input writes."""
import sqlite3,sys,zipfile,hashlib,re
from pathlib import Path
assert __debug__
def mem(b):
 c=sqlite3.connect(':memory:');c.deserialize(b);return c
def rows(c,t):return list(c.execute('select * from '+t+' order by 1'))
def test(path,stamp):
 if path.endswith('.db'):
  raw=Path(path).read_bytes()
 else:
  z=zipfile.ZipFile(path)
  assert z.comment.decode()=={5:'0863e5b05aa550b64f1889899ff8fc17737bf282',6:'c91e2e97425df4ae3ac7d8cfc995fac6b2e9d176'}[stamp]
  raw=z.read(next(p for p in z.namelist()if p.endswith('/assets/hoda.db')))
 assert hashlib.sha256(raw).hexdigest()=={5:'0af76ac6584ff50442b1eb357f6fa5bdfd030bdda53d54c390c1632b646a183f',6:'30d0c73f755068e19428b41d619097895440dd0cb456c994feb5fbcf79e550fe'}[stamp]
 c=mem(raw)
 saved={r[0]:r[1]for r in rows(c,'martyrs')}
 if stamp==6:
  assert [r[0] for r in rows(c,'martyrs')]==[r[0]for r in src.execute('select stable_slot from martyrs order by stable_slot')]
  saved.update({r[0]:r[1]for r in rows(c,'martyr_legacy')})
  assert [r[:5]+r[6:]for r in rows(c,'nahj_wisdoms')]==[r[:5]+r[6:]for r in rows(src,'nahj_wisdoms')]
  assert sum(a[5]!=b[5]for a,b in zip(rows(c,'nahj_wisdoms'),rows(src,'nahj_wisdoms')))==313
 c.execute("insert or replace into shuffle_state values ('martyrs','208|21000',1)")
 c.execute('create table local_probe(kind,uid)')
 c.executemany('insert into local_probe values (?,?)',[(k,'martyrs:'+str(i))for k in ['history','favorite','tap']for i in saved])
 c.commit()
 keep=['verses','hadiths','zekr','salawat','shuffle_state','local_probe']
 before=[rows(c,t)for t in keep];tables=['nahj_wisdoms','nahj_legacy','martyrs','martyr_legacy']
 def restore(fail=False):
  with c:
   c.execute('begin immediate')
   for t in tables:
    c.execute('drop table if exists '+t)
    for sql, in src.execute("select sql from sqlite_master where tbl_name=? and type in ('table','index') and sql is not null order by type desc",(t,)):c.execute(sql)
    batch=rows(src,t)
    c.executemany('insert into '+t+' values ('+','.join('?'*len(batch[0]))+')',batch)
    if fail and t=='martyrs':raise RuntimeError('test rollback')
   assert c.execute(ready).fetchone()==(1,)
 start=c.serialize()
 try:restore(True)
 except RuntimeError:pass
 else:assert False
 assert start==c.serialize()
 for n in range(2):
  restore()
  assert [rows(c,t)for t in keep]==before
  assert all(rows(c,t)==rows(src,t)for t in tables)
  assert c.execute('pragma integrity_check').fetchone()==('ok',) and not c.execute('pragma foreign_key_check').fetchall()
  for k,uid in rows(c,'local_probe'):
   i=int(uid.split(':')[1])
   assert c.execute('select name from martyrs where id=? union all select name from martyr_legacy where id=?',(i,i)).fetchall()==[(saved[i],)],(i,saved[i])
 print('PASS revision',stamp,'references',len(saved)*3,'rollback and two imports')
src=mem(Path('assets/hoda.db').read_bytes())
s=Path('lib/services/database_helper.dart').read_text()
ready=''.join(re.findall("'([^']+)'",s[s.index("'SELECT EXISTS(SELECT 1 FROM verses"):s.index("==",s.index("'SELECT EXISTS(SELECT 1 FROM verses"))]))
assert src.execute(ready).fetchone()==(1,)
assert src.execute("select count(*) from martyrs where attribution like 'نقل منتسب%'").fetchone()==(84,)
assert src.execute("select attribution from martyrs where id=215").fetchone()==('به روایت پدر',)
assert src.execute("select count(distinct tafsir) from nahj_wisdoms").fetchone()==(313,)
assert src.execute("select excerpt from martyrs where id=246").fetchone()==('از شما میخواهم که مسجد را ترک نکنید.',)
assert src.execute("select count(*),count(distinct name),count(distinct excerpt),sum(excerpt=notif_excerpt),sum(length(excerpt)>115),count(distinct source_id) from martyrs").fetchone()==(313,313,313,302,11,229)
assert src.execute("select count(*) from martyr_legacy").fetchone()==(32,)
assert src.execute("select count(*) from nahj_legacy").fetchone()==(44,)
assert src.execute("select count(*) from martyrs where excerpt like '%برداشت کوتاه%' or excerpt like '%خلاصهٔ بخشی%'").fetchone()==(0,)
assert src.execute('pragma integrity_check').fetchone()==('ok',)
deck=[i for i, in src.execute('select id from martyrs order by stable_slot')]
x=1
for i in range(312,0,-1):
 x=(x^(x<<13))&0x7fffffff;x^=x>>17;x=(x^(x<<5))&0x7fffffff
 j=x%(i+1);deck[i],deck[j]=deck[j],deck[i]
assert deck[289]==377 and deck[208]==246
for i in (92,146,223):assert i not in deck
for i,t,n in src.execute('select id,excerpt,notif_excerpt from martyrs'):
 assert n and n.strip()==n and len(n)<=115 and (n==t if len(t)<=115 else n in t) and not re.search(r'https?[:%]|//|www\.|[a-z0-9-]+\.[a-z]{2,}\b|برداشت کوتاه|خلاصهٔ بخشی|[\u200b\u200e\u200f\u202a-\u202e\u2066-\u2069\ufeff]',t,re.I),i
for stamp,path in enumerate(sys.argv[1:3],5):test(path,stamp)
assert len(sys.argv)==3
assert src.execute('select count(*) from martyrs where length(excerpt)>115').fetchone()==(11,)
for uid,bad in [(246,'از شما'),(100,'بازنویسی'),(100,''),(100,'ز'*116),(100,src.execute('select excerpt from martyrs where id=100').fetchone()[0])]:
 src.execute('update martyrs set notif_excerpt=? where id=?',(bad,uid))
 assert src.execute(ready).fetchone()==(0,)
 src.rollback()
 assert src.execute(ready).fetchone()==(1,)
src.execute('update martyrs set notif_excerpt=NULL where id=246')
assert src.execute(ready).fetchone()==(0,)
print('PASS corrupt notification rejected')
