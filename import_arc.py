#!/usr/bin/env python3
"""Offline macOS migration. A profile is published only once, after Love validates it."""
import argparse, collections, hashlib, json, os, pathlib, re, shutil, sqlite3, subprocess, tempfile, uuid
from urllib.parse import urlsplit

Path = pathlib.Path
SUPPORT = Path.home() / 'Library/Application Support'
HERE = Path(__file__).resolve().parent

def pairs(seq):
    if isinstance(seq,dict): return list(seq.items())
    if not isinstance(seq,list) or len(seq)%2: raise ValueError('Arc map has an incomplete pair')
    return list(zip(seq[::2],seq[1::2]))

def clean(x, size=300):
    return re.sub(r'[\x00-\x1f\x7f-\x9f\u202a-\u202e\u2066-\u2069]', '', str(x or ''))[:size]

def web(u):
    try:
        a=urlsplit(u)
        return a.scheme in ('http','https') and bool(a.hostname) and a.username is None and a.password is None
    except ValueError: return False

def profile(p):
    name = (p.get('custom') or {}).get('_0',{}).get('directoryBasename')
    return str(uuid.uuid5(uuid.NAMESPACE_URL,'love-browser/arc/'+name)) if name else ''

def write(p,x):
    p.write_text(json.dumps(x,ensure_ascii=False,separators=(',',':')), encoding='utf-8')
    p.chmod(0o600)

def icons(src, out):
    """Supplement an existing library without modifying its database or session."""
    target=out/'Icons'
    if target.is_symlink() or not target.resolve().is_relative_to(out.resolve()):
        raise ValueError('Refusing an unexpected icon directory')
    target.mkdir(mode=0o700,exist_ok=True)
    candidates={}
    for path in (src/'User Data').glob('*/Favicons'):
        if not re.fullmatch(r'Default|Profile [0-9]+',path.parent.name):continue
        if path.is_symlink() or path.parent.is_symlink() or not path.resolve().is_relative_to(src):continue
        if path.with_name('Favicons-wal').exists() and path.with_name('Favicons-wal').stat().st_size:continue
        db=sqlite3.connect(path.as_uri()+'?immutable=1&mode=ro',uri=True)
        try:
            db.execute('PRAGMA query_only=on')
            db.execute('PRAGMA trusted_schema=off')
            # Use only a host key. Never copy action URLs or query strings.
            for u,w,raw in db.execute("""select m.page_url,b.width,b.image_data
                from icon_mapping m join favicon_bitmaps b on b.icon_id=m.icon_id
                where b.width between 12 and 128 and length(b.image_data)<131072"""):
                if not isinstance(raw,bytes) or not web(u) or not raw.startswith(b'\x89PNG\r\n\x1a\n'):continue
                if len(raw)<32 or max(int.from_bytes(raw[n:n+4],'big') for n in (16,20))>128:continue
                host=urlsplit(u).hostname.lower()
                if host not in candidates or w>candidates[host][0]:candidates[host]=(w,raw)
        except sqlite3.Error:
            continue
        finally:db.close()
    added=0
    for host,(_,raw) in candidates.items():
        name=target/(hashlib.sha256(host.encode()).hexdigest()+'.png')
        try:
            with name.open('xb') as f:f.write(raw)
            name.chmod(0o600)
            added+=1
        except FileExistsError:pass
    return added

def migrate(src,out):
    stats=collections.Counter()
    records=[]
    stamp={}
    def record(p):
        s=p.stat()
        stamp[p]=(s.st_size,s.st_mtime_ns)
    def read(p,default=None):
        if not p.exists() and default is not None:return default
        if p.is_symlink() or not p.resolve().is_relative_to(src): raise ValueError('Source path is outside Arc')
        record(p)
        return json.loads(p.read_bytes())
    def store(n,default=None): return read(src/('Storable'+n+'.json'),default)
    def add(k,title,url='',detail='',at=0):
        url=clean(url,131072)
        records.append([k,clean(title,600) or clean(url) or 'Untitled',url,clean(detail),int(at or 0)])
        stats[k]+=1
    serial=0
    def uid():
        nonlocal serial
        serial+=1
        return serial
    spaces=[]
    favorites=[]
    windows=store('Windows',{})
    focused=windows.get('lastFocusedSpaceID')
    current=0
    folders=0
    # Arc uses alternating key / value arrays, including typed keys for the containers.
    for _,c in pairs(store('Sidebar')['sidebar']['containers']):
        items=dict(pairs(c['items']))
        visited=set()
        def walk(ident,space,pinned,folder=0,base='',fav=False,depth=0):
            nonlocal folders
            if ident in visited: return
            if depth>80: raise ValueError('Arc folder nesting exceeds 80')
            if ident not in items:
                stats['unresolved references']+=1
                return
            visited.add(ident)
            x=items[ident]
            d=x['data']
            label=clean(x.get('title'),120)
            if 'tab' in d:
                data=d['tab'];url=data.get('savedURL','')
                title=clean(data.get('savedTitle')) or label
                if not web(url):
                    add('Local & internal',label or title,url,space['name']+' / '+base)
                    return
                kind='essential' if fav and len(favorites)<12 else 'pinned' if pinned or folder or fav else 'normal'
                t=dict(id=uid(),url=url,title=title,alias=label,folder=folder,profile=space['profile'],
                       kind=kind,home=url if kind!='normal' else None,last_seen=0,loaded=False)
                (favorites if kind=='essential' else space['tabs']).append(t)
                stats[kind]+=1
            elif 'list' in d:
                folder=uid();folders+=1
                base=(base+'  /  ' if base else '')+(label or 'Folder')
                space['folders'].append(dict(id=folder,name=base,collapsed=True))
            elif 'easel' in d:
                e=d['easel']
                add('Easels',label or e.get('title'),'','Metadata only · '+space['name'])
            elif 'itemContainer' not in d:
                add('Arc items',label or next(iter(d),'Unknown'),'',space['name'])
            for child in x.get('childrenIds',[]):walk(child,space,pinned,folder,base,fav,depth+1)
        for key,x in pairs(c['spaces']):
            space=dict(id=uid(),name=clean(x.get('title'),60) or 'Space '+str(len(spaces)+1),
                       profile=profile(x.get('profile',{})),tabs=[],folders=[],active=None,splits=[])
            if key==focused or x['id']==focused: current=space['id']
            spaces.append(space)
            for k,ident in pairs(x.get('newContainerIDs') or x.get('containerIDs',[])):
                walk(ident,space,'pinned' in k if isinstance(k,dict) else k=='pinned')
        if not spaces: raise ValueError('Empty sidebar')
        for k,ident in pairs(c.get('topAppsContainerIDs',[])):
            target=next((s for s in spaces if s['profile']==profile(k)),spaces[0])
            walk(ident,target,True,fav=True)
        for ident,x in items.items():
            if ident not in visited and 'itemContainer' not in x['data']:
                walk(ident,spaces[0],False)
    if not spaces:raise ValueError('No spaces')
    for s in spaces:
        s['tabs'].sort(key=lambda t:t['kind']!='pinned')
    selected=next((s for s in spaces if s['id']==current),spaces[0])
    # Start on a local page even when an Arc tab was focused.
    blank=uid()
    selected['tabs'].insert(sum(t['kind']=='pinned' for t in selected['tabs']),
        dict(id=blank,url='about:blank',title='',kind='normal',profile=selected['profile'],folder=0,alias='',home=None,last_seen=0,loaded=False))
    selected['active']=blank
    state=dict(version=1,next_id=serial+1,spaces=spaces,essentials=favorites,current=selected['id'],
        window=None,compact=False,sidebar_width=max(245,min(360,int(windows.get('sidebarViewPreferences',{}).get('sidebarWidth',260)))))
    stats.update(spaces=len(spaces),folders=folders)
    write(out/'session.json',state)
    for _,x in pairs(store('ArchiveItems',{}).get('items',[])):
        item=x['sidebarItem'];t=item.get('data',{}).get('tab',{})
        add('Arc archive',item.get('title') or t.get('savedTitle'),t.get('savedURL',''),x.get('reason',''),x.get('archivedAt',0))
    for _,x in pairs(store('Captures',{}).get('items',[])):
        add('Captures',x.get('text'),x.get('url'),'Original PNGs in Captures',x.get('createdDate',0))
    (out/'Captures').mkdir(mode=0o700)
    for f in (src/'Captures').glob('*.png'):
        if not f.is_symlink() and f.is_file() and f.resolve().is_relative_to(src):
            record(f);shutil.copyfile(f,out/'Captures'/f.name);stats['PNGs']+=1
    for key in ['LinkRouting','KeyBindings','DownloadMetadata','Windows','Captures']:
        value=store(key,{})
        if value:write(out/(key+'.json'),value)
    def bookmarks(q,path):
        if q.get('type')=='url':add('Bookmarks',q.get('name'),q.get('url'),path)
        else:
            for v in q.get('children',[]):bookmarks(v,path+' / '+clean(q.get('name')))
    dst=sqlite3.connect(out/'visits.sqlite')
    dst.executescript('CREATE TABLE visits(profile TEXT,id INTEGER,url_id INTEGER,at INTEGER,source INTEGER,transition INTEGER); CREATE TABLE urls(profile TEXT,id INTEGER,url TEXT,title TEXT,visit_count INTEGER,last_visit_time INTEGER);')
    for d in sorted((src/'User Data').iterdir()):
        if not re.fullmatch(r'Default|Profile [0-9]+',d.name) or d.is_symlink() or not d.is_dir():continue
        stats['profiles']+=1
        for root in read(d/'Bookmarks',{}).get('roots',{}).values():bookmarks(root,d.name)
        f=d/'History'
        if not f.exists():continue
        if f.is_symlink() or not f.resolve().is_relative_to(src):raise ValueError('Unexpected History path')
        wal=d/'History-wal'
        if wal.exists() and wal.stat().st_size:raise RuntimeError('A profile has pending history writes. Close Arc and rerun.')
        record(f)
        db=sqlite3.connect(f.as_uri()+'?mode=ro&immutable=1',uri=True)
        db.execute('pragma query_only=on')
        if db.execute('pragma quick_check').fetchone()[0]!='ok': raise ValueError('History verification failed')
        urls=db.execute('select id,url,title,visit_count,last_visit_time from urls order by last_visit_time desc')
        for id,u,t,n,at in urls:
            dst.execute('insert into urls values(?,?,?,?,?,?)',(d.name,id,u,t,n,at))
            add('History',t,u,d.name+' · '+str(n)+' visits',int((at or 0)/1000000-11644473600))
        dst.executemany('insert into visits values(?,?,?,?,?,?)',((d.name,*r) for r in db.execute('select id,url,visit_time,from_visit,transition from visits')))
        db.close()
    stats['visits']=dst.execute('select count(*) from visits').fetchone()[0]
    dst.commit();dst.close()
    stats['site icons']=icons(src,out)
    write(out/'library.json',records)
    for p,before in stamp.items():
        if before!=(p.stat().st_size,p.stat().st_mtime_ns):raise RuntimeError('Arc changed while importing. Retry.')
    stats['files checked']=len(stamp)
    write(out/'import.json',stats)
    return stats

def main():
    ap=argparse.ArgumentParser(description=__doc__)
    ap.add_argument('--source',type=Path,default=SUPPORT/'Arc')
    ap.add_argument('--profile',type=Path,default=SUPPORT/'Love Browser')
    ap.add_argument('--browser',type=Path,default=HERE.parent/'Love Browser.app/Contents/MacOS/LoveBrowser')
    ap.add_argument('--icons-only',action='store_true')
    args=ap.parse_args()
    os.umask(0o077)
    src=args.source.resolve(strict=True);out=args.profile.resolve()
    if out.is_relative_to(src):raise ValueError('Choose a new destination outside Arc')
    if args.icons_only:
        if not (out/'import.json').is_file():raise SystemExit('Expected an imported Love profile')
        print('Added site icons:',icons(src,out));return
    if out.exists():
        if (out/'import.json').is_file():
            print('Import already present. Existing changes kept.');return
        raise SystemExit('Existing profile kept. Choose a fresh --profile path.')
    out.parent.mkdir(mode=0o700,parents=True,exist_ok=True)
    temp=Path(tempfile.mkdtemp(dir=out.parent,prefix='.love-import-'))
    try:
        stats=migrate(src,temp)
        subprocess.run([str(args.browser.resolve()),'--audit','--profile',str(temp)],check=True)
        if out.exists():raise FileExistsError(out)
        temp.rename(out)
        print(json.dumps(stats,sort_keys=True))
    finally:
        if temp.exists():shutil.rmtree(temp)
if __name__=='__main__':main()
