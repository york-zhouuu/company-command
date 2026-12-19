"""Offline, deterministic scoring. No inference dependencies or access to weights."""
from collections import Counter
from pathlib import Path
import gzip, json, math, re, sys
from freeze import ROOT, digest, assessment, state, PROMPT, menu_events

OUT=ROOT/'results'
def read(path):
    return json.loads(path.read_text())
def rows(path):
    return [json.loads(line) for line in path.read_text().splitlines()]
def dump(path,v):
    path.write_text(json.dumps(v,ensure_ascii=False,indent=2)+'\n')
def ranks(v):
    v=sorted(v)
    return dict(min=v[0],p50=v[math.ceil(len(v)*.5)-1],p95=v[math.ceil(len(v)*.95)-1],max=v[-1])
def inspect(folder):
    lock=read(folder/'lock.json')
    for parent,k in [(folder,'hashes'),(ROOT,'sources')]:
        for name,h in lock[k].items(): assert digest(parent/name)==h,name
    with gzip.open(folder/'trace.jsonl.gz') as source:
        battles=[json.loads(l) for l in source]
    def tag(r):
        c=r['config']
        return (c['layout']+'/' if folder.name=='golden' else '')+c['key']
    runs={tag(r):r for r in battles}
    data={r['id']:r['request'] for r in rows(folder/'requests.jsonl')}
    keys={r['id']:r for r in rows(folder/'key.jsonl')}
    assert len(runs)==len(battles) and keys.keys()==data.keys() and len(keys)==lock['n']
    for ident,k in keys.items():
        for run in k.get('appearances',[k['anchor']]):
            r=runs[run]
            f,=[f for f in r['frames'] if f['at']==k['at']]
            req=data[ident]
            assert state(f,r['line'])==req['state']
            q=req['questions']['contact']
            assert list(q['criteria'])==f['order'] and q['instructions']==PROMPT
            assert assessment(f)==(k['accepted'],k['why'],k['branch'])
            assert k['rule']==f['rule'] and k['current']==f['current']
            entries={e[0]:e for e in r['entries']}
            assert all(entries[e[0]]==e and e[2]<=k['at'] for e in f['brief'])
            assert all('活动' in item['value'] for item in f['choices'].values())
    return runs,keys,data

def compare(keys,data):
    def menu(i):return list(data[i]['questions']['contact']['criteria'])
    base=[i for i in keys if i.startswith('B')]
    diag=[i for i in keys if i.startswith('P')]
    pairs=list(zip(diag[::2],diag[1::2]))
    for a,b in pairs:
        assert keys[a]['anchor']==keys[b]['anchor'] and keys[a]['at']+100000==keys[b]['at']
        assert menu(a)==menu(b) and keys[a]['current']==keys[b]['current']
        assert not set(keys[a]['accepted']).intersection(keys[b]['accepted'])
    # Time and player controls match. Exclude duplicate prompts across controls.
    aligned={(run,k['at']):i for i,k in keys.items() for run in k.get('appearances',[])}
    swaps=set()
    for (run,at),i in aligned.items():
        if not run.startswith('stock/'):continue
        j=aligned.get((run.replace('stock/','pair/'),at))
        if j and set(menu(i))==set(menu(j)) and not set(keys[i]['accepted'])&set(keys[j]['accepted']):
            swaps.add((i,j))
    groups=dict(main=base,stock=[i for i in base if keys[i]['anchor'].startswith('stock/')],
        layouts=[i for i in base if not keys[i]['anchor'].startswith('stock/')],diagnostic=diag)
    for name in ['stay','free','replace']:
        groups[name]=[i for i in base if keys[i]['branch']==name]
    for n in range(2,6):groups['n'+str(n)]=[i for i in base if len(menu(i))==n]
    groups['heard']=[i for i in base if '听觉' in data[i]['state']]
    groups['single_key']=[i for i in base if len(keys[i]['accepted'])==1]
    models=json.loads((ROOT/'weights.json').read_text())
    table={}
    details={i:dict(key=keys[i],request=data[i],picks={}) for i in keys}
    for model in ['rule','min_x','first',*sys.argv[1:]]:
        ismodel=model in models
        meta={}
        if ismodel:
            meta,*lines=rows(OUT/(model+'.jsonl'))
            check=read(OUT/(model+'-check.json'))
            assert check['bench']==meta['bench']==digest(ROOT/'bench.py')
            assert meta['weights']==digest(ROOT/'weights.json')
            assert meta['request_hash']==digest(ROOT/'golden/requests.jsonl')
            assert meta['paired_hash']==digest(ROOT/'paired/requests.jsonl')
            assert meta['revision']==check['revision']==models[model]['revision'] and meta['model']==model
            records={(r['id'],r['order']):r for r in lines}
            assert len(records)==len(lines)==len(keys)*2
        def get(i,o):
            menu_order=menu(i) if o=='original' else menu(i)[::-1]
            if ismodel:
                r=records[i,o]
                assert list(r['scores'])==menu_order and r['pick'] in menu_order
                assert abs(sum(r['scores'].values())-1)<.001 and max(r['scores'].values())-r['scores'][r['pick']]<1e-5
                return r
            if model=='rule':return dict(pick=keys[i]['rule'])
            if model=='first':return dict(pick=menu_order[0])
            xs={who:float(x) for who,x in re.findall(r'视觉　([^ ]+) · 活动 · ([\d.]+),',data[i]['state'])}
            return dict(pick=min(menu_order,key=lambda t:(xs[t],t)))
        preds={}
        for i in keys:
            r=[get(i,o)for o in ['original','reverse']]
            preds[i]=[x['pick'] for x in r]
            details[i]['picks'][model]=r
        def ok(i,n):return preds[i][n] in keys[i]['accepted']
        def both(i):return ok(i,0) and ok(i,1)
        def summary(ids):
            stats=dict(n=len(ids),original=sum(ok(i,0) for i in ids),reverse=sum(ok(i,1) for i in ids),
                       both=sum(map(both,ids)),flip=sum(a!=b for a,b in map(preds.get,ids)),
                       first_in_order=sum((preds[i][0]==menu(i)[0])+(preds[i][1]==menu(i)[-1]) for i in ids))
            if ismodel and ids:
                block=[r for r in lines if r['id'] in ids]
                for k in ('ms','tokens'):stats[k]=ranks([r[k] for r in block])
            return stats
        s={g:summary(ids) for g,ids in groups.items()}
        for name,ab in [('changing',pairs),('swaps',sorted(swaps))]:
            s[name]=dict(n=len(ab),original=sum(ok(i,0) and ok(j,0) for i,j in ab),
                reverse=sum(ok(i,1) and ok(j,1) for i,j in ab),
                both=sum(both(i)and both(j) for i,j in ab),ids=list(ab))
        if ismodel:
            s['runtime']=dict(load_ms=meta['load_ms'],first_ms=meta['first_ms'],
                peak_MiB=max(r['rss_MiB'] for r in lines),check=check['check'])
        table[model]=s
        print(model,*[f"{g} {s[g]['original']} {s[g]['reverse']} {s[g]['both']}/{s[g]['n']}" for g in ['main','changing','swaps']])
    if set(sys.argv[1:])=={'v1','v2','t'}:
        dump(OUT/'summary.json',table)
        from viewer import build
        build(table,details)
    return table
if __name__=='__main__':
    A,K,Q=inspect(ROOT/'golden')
    B,L,R=inspect(ROOT/'paired')
    compare(K|L,Q|R)
