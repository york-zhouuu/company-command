"""Synchronous company burst, keep even late scores to measure drain time."""
from local_bf import HERE, corpus, job, init, clock, digest
from pathlib import Path
import json, sys, time

def save(name, obj):
    f=HERE/'raw'/name
    f.parent.mkdir(exist_ok=True)
    f.with_suffix('.part').write_text(json.dumps(obj,ensure_ascii=False,separators=(',',':'))+'\n')
    f.with_suffix('.part').replace(f)

def log(*msg):
    print(time.strftime('%T'),*msg,flush=True)

def warm(score,data):
    rows=[job(data,120,i,0) for i in range(16)]
    single=[score([r])[0][0] for r in rows]
    samples=[]
    for b in (2,4,8,16):
        ans,ts=score(rows[:b])
        samples.append(dict(b=b,s=sum(ts),same=sum(a[0]==s[0] for a,s in zip(ans,single)),
            delta=max(abs(x-y)for a,s in zip(ans,single) for x,y in zip(a[1],s[1]))))
    log('warmup',samples)
    return samples

def burst(score,rows,b):
    events=[]
    start=clock()
    for pos in range(0,len(rows),b):
        stamp=clock()-start
        group=rows[pos:pos+b]
        out,parts=score(group)
        mapped=[dict(actor=pos+i,ref=r[0],tokens=r[2],choice=a[0]) for i,(r,a) in enumerate(zip(group,out))]
        end=clock()-start
        events.append(dict(start=stamp,finish=end,parts=parts,results=mapped))
    return dict(n=len(rows),b=b,batches=events)

if __name__=='__main__':
    _,size,path=sys.argv
    data,sources=corpus()
    log('corpus', {k:len(v)for k,v in data.items()})
    score,meta,mx=init(size,Path(path))
    log(meta)
    checks=warm(score,data)
    record=dict(meta=meta,source=sources,code={f:digest(HERE/f) for f in ('burst.py','local_bf.py')},
                warm=checks,bursts=[])
    rows=[job(data,120,i,0) for i in range(120)]
    for b in [8,16,4,2,1]:
        res=burst(score,rows,b)
        record['bursts'].append(res)
        record['peak']=mx.get_peak_memory()
        save(f'{size}-burst.json',record)
        log(size,b,round(res['batches'][-1]['finish'],3),'first',round(res['batches'][0]['finish'],3),
            'in 1s',sum(len(x['results'])for x in res['batches'] if x['finish']<=1))
