"""Rebuild all tables from original generations, without MLX or a network."""
from format_probe import *
from mixed import NAMES,arrivals
from burst import plan
import math
from statistics import mean,median

NICK={"g2":"Gemma 4 E2B","g4":"Gemma 4 E4B","g12":"Gemma 4 12B",
      "rr":"Qwen3 Reranker 0.6B","ibm":"Granite 4.1 3B","nv":"Nemotron 3 Nano 4B","index":"规则去重"}
def lines(p):return [json.loads(x) for x in p.read_text().splitlines()]
def q95(x):return sorted(x)[math.ceil(.95*len(x))-1]
def env(info,k):
    assert info['key']==k and not info['training'] and info['cache_reuse']==False
    assert info['sources']==fingerprints()
    assert info['files']==(read(ROOT/'nv.json') if k=='nv' else read(ROOT/'models.json')[k])
def verify(r):
    assert 0<r['first_ms']<=r['ms'] and r["input"]>0 and isinstance(r['text'],str)
    assert r['tokens']>=0 and r['reason'] in ("stop","length")

def burst(key):
    folder=OUT/key
    info=read(folder/'environment.json')
    env(info,key)
    assert info['script']==digest(ROOT/('extra.py' if key=='nv' else 'burst.py'))
    data=lines(folder/'burst.jsonl')
    for x,(test,kind,b,j,ids) in zip(data,plan('ibm' if key=='nv' else key),strict=True):
        assert (test,kind,b,j,ids)==(x["test"],x["kind"],x['n'],x['trial'],[r['id'] for r in x['rows']])
        assert x['key']==key and x['peak']>0
        for r in x['rows']:
            verify(r)
            assert r['ms']<=x['ms']
            assert all(r[p]==v for p,v in mark(kind,r['id'],r).items())
    result=dict(calls=sum(r['n'] for r in data),peak=max(x['peak']for x in data))
    for kind in ("fast","command"):
        c=[r for x in data if x['kind']==kind and x['test']=='common' for r in x['rows']]
        assert [r["id"]for r in c]==IDS
        common=dict(valid=sum(r["valid"]for r in c),right=sum(r["right"]for r in c),
            exact=sum(r['right'] and r['source']!=False for r in c),input=median([r['input']for r in c]),
            output=median([r['tokens']for r in c]))
        xs=[x for x in data if x['test']=='burst'and x['kind']==kind]
        result[kind]=dict(common=common,waves=[])
        for w in sorted({x['n']for x in xs}):
            waves=[x for x in xs if x['n']==w]
            busy=[x['ms'] for x in waves]
            ready=[r["ms"]+DELAY for x in waves for r in x['rows']]
            result[kind]["waves"].append(dict(n=w,repeats=len(waves),p50=round(median(busy)+DELAY),
                worst=round(max(busy)+DELAY),individual_p95=round(q95(ready)),under2=sum(t<2000 for t in ready),
                all2=sum(t+DELAY<2000 for t in busy),all4=sum(t+DELAY<4000 for t in busy),
                rate=round(w*1000/mean(busy),2),peak=max(x['peak'] for x in waves)))
    return result

def study(tag,compact=False):
    folder=OUT/('compact'if compact else 'study')
    a,b=tag.split('-')
    policy=a!='index'
    cfg=read(folder/((a if policy else b)+".json"))
    env(cfg,a if policy else b)
    if compact:assert cfg['probe']==digest(ROOT/'format_probe.py')
    else:
        sources=read(folder/'source.json')
        assert all(digest(ROOT/s)==h for s,h in sources.items())
    rows=lines(folder/(tag+'.jsonl'))
    views,keys=fixtures()
    assert read(ROOT/'inputs.json')==views and read(ROOT/'key.json')==keys
    ok=[];strict=[];ids_ok=[];miss=[];picked=[];match=[];late=[];wrong=[];grounded=[]
    for v,key,r in zip(views,keys,rows,strict=True):
        assert r['id']==v['id'] and (r['method'],r['judge'])==(a,b)
        s=r['sort']
        if a=='rr':
            assert set(s['probs'])==set(allids(v))
            assert s['ids']==[i for i,p in sorted(s['probs'].items(),key=lambda x:-x[1]) if p>=0.5][:3]
        elif policy:
            verify(s)
            assert s['ids']==parse(s['text'])
        else:assert s['ids']==allids(v) and s['ms']==0
        valid_ids=not policy or valid(s['ids'],v)
        assert r['kept']==accept(v,dict(id=v['id'],version=v["version"],ids=s['ids']))
        assert r['prepare_ms']>=s["ms"] and r['ms']>=r['prepare_ms']+r['reply']['ms']-.01
        assert decode(r['reply']['text'])==r['op']
        verify(r["reply"])
        ids_ok.append(valid_ids)
        match.append(valid_ids and set(r['kept'])==set(key["gold"]))
        miss.append(len(set(key['gold'])-set(r['kept'])))
        picked.append(len(r['kept']))
        strict.append(r['op']==key['answer'])
        correct=decode(strip_fence(r['reply']['text']))==key['answer']
        late.append(r['ms']+DELAY>=2000)
        ok.append(correct)
        grounded.append(correct and not miss[-1] and not late[-1])
        if not correct:wrong.append(v['id'])
    pairs=sum(x and y for x,y in zip(ok[::2],ok[1::2]))
    return dict(calls=len(rows)*(2 if policy else 1),count=len(rows),valid=sum(ids_ok),exact=sum(match),
        missed=sum(miss),loss=sum(m>0 for m in miss),kept=round(mean(picked),2),both=pairs,
        strict=sum(strict),answer=sum(ok),timely=sum(u and not v for u,v in zip(ok,late)),supported=sum(grounded),
        late=sum(late),errors=wrong,dec_input=round(mean(r['reply']['input']for r in rows)),
        sort_ms=round(median(r['sort']['ms']for r in rows),1),sort_mean=round(mean(r['sort']['ms']for r in rows),1),
        median=round(median(r['ms']for r in rows)+DELAY),p95=round(q95([r['ms'] for r in rows])+DELAY),
        peak=max(max(r['peak'],r['sort'].get('peak',0))for r in rows))

def dispatch(split=False):
    d=OUT/('routing' if split else 'dispatch')
    info=read(d/('config.json' if split else 'environment.json'))
    for k,i in info['models'].items():env(i,k)
    if split:assert info['script']==digest(ROOT/'routing.py')
    else:assert all(digest(ROOT/s)==h for s,h in info['scripts'].items())
    views,_=fixtures()
    traces=lines(d/('split.jsonl'if split else 'trace.jsonl'))
    if split:
        assert [(t['trial'],t['quick']) for t in traces]==[(0,'g4'),(0,'g2'),(1,'g2'),(1,'g4')]
        assert all((t['mode'],t['count'],t['policy'])==('rr',2,'priority')for t in traces)
    else:assert [(t['trial'],t['mode'],t['count'],t['policy']) for t in traces]==[
        (j,*params)for j,seq in enumerate((NAMES,reversed(NAMES)))for params in seq]
    for t in traces:
        js={j['uid']:j for j in t["rows"]}
        orig=arrivals(t['count'])
        assert len(js)==len(t['rows'])==len(orig)
        assert all(all(js[w['uid']][k]==v for k,v in w.items())for w in orig)
        end=0
        seen=set()
        for batch in t['batches']:
            assert batch['end']>=batch['start']>=end
            end=batch['end']
            for u in batch['uids']:
                r=js[u]
                assert r['status']=='ran' and u not in seen and r['kind']==batch['kind']
                seen.add(u)
                assert r['start']==batch['start']>=r['at'] and r['end']==batch['end']
                assert r['wait']==round(r['start']-r['at'],3)
                assert r['ready_ms']==round(r['end']-r['at']+(DELAY if r['kind']!='sort'else 0),3)
                x=r['raw']
                if r['kind']!='sort':
                    verify(x)
                    assert x['id']==IDS[r['idx']] and all(x[k]==v for k,v in mark(r['kind'],x['id'],x).items())
                elif t['mode']=='rr':assert set(x['probs'])==set(allids(views[r['idx']]))
                else:assert x['ids']==parse(x['text'])
        for u,r in js.items():
            if u not in seen:assert r["status"]=="use_index" and t['policy']=='limited' and r['kind']=='sort'
    result=[]
    for name,n,policy in ([('g4',2,'priority'),('g2',2,'priority')]if split else NAMES):
        waves=[t for t in traces if (t['quick' if split else 'mode'],t['count'],t['policy'])==(name,n,policy)]
        rows=sum((t['rows']for t in waves),[])
        core=[r for r in rows if r['kind']!='sort']
        times=[r['ready_ms']for r in core]
        assert len(core)==44
        result.append(dict(mode=name,n=n,policy=policy,calls=sum(r["status"]=="ran"for r in rows),
           sort_calls=sum(r['kind']=='sort'and r['status']=='ran'for r in rows),
           last=[round(t['batches'][-1]['end']) for t in waves],
           busy=[round(sum(b['end']-b['start']for b in t['batches'])) for t in waves],
           max_wait=round(max(r["wait"]for r in core)),p95=round(q95(times)),worst=round(max(times)),
           expired=sum(t>=2000 for t in times),expired_cmd=sum(r['kind']=='command'and r['ready_ms']>=2000 for r in core),
           correct=sum(r['ready_ms']<2000 and r['raw']['right'] and r['raw']['source']!=False for r in core),
           correct_fast=sum(r['kind']=='fast' and r['ready_ms']<2000 and r['raw']['right'] for r in core),
           peak=max(b['peak'] for t in waves for b in t['batches'])))
    return result

def chunks():
    tests=lines(OUT/'routing'/'chunks.jsonl')
    assert len(tests)==8
    result=[]
    for kind,small in [('command',4),('fast',8)]:
        for cap in (30,small):
            tt=[t for t in tests if t['kind']==kind and t['cap']==cap]
            assert [t['trial'] for t in tt]==[0,1]
            times=[];ok=[];right=[]
            for j,t in enumerate(tt):
                seen=[]
                end=0
                instant=[]
                correct=[]
                for wave in t['waves']:
                    assert wave['finish']>=wave['start']>=end
                    end=wave['finish']
                    assert len(wave['rows'])==min(cap,30-len(seen))
                    for r in wave['rows']:
                        verify(r)
                        assert all(r[k]==v for k,v in mark(kind,r['id'],r).items())
                        seen.append(r['id'])
                        instant.append(end+DELAY)
                        correct.append(end+DELAY<2000 and r["right"] and r["source"]!=False)
                assert seen==[IDS[(j*7+i*5)%36] for i in range(30)]
                times.append([round(instant[0]),round(instant[-1])])
                ok.append(sum(v<2000 for v in instant));right.append(sum(correct))
            result.append(dict(kind=kind,cap=cap,times=times,under2=ok,right=right,calls=60))
    return result
