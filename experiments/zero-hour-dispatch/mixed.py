"""Wall-clock replay. One foreground inference lane, two sides, no catch-up or remote."""
from study import *
FAST_AT=[0,650,1250,1850,2400,3100]+[4100]*8+[5650,6250,6950,7650,8300,8950]
NAMES=[('index',0,'priority'),('g4',2,'priority'),('rr',2,'priority'),('g12',2,'priority'),
       ('g4',5,'priority'),('g4',20,'fifo'),('g4',20,'priority'),('g4',20,'limited')]
def arrivals(count):
    jobs=[]
    for i,t in enumerate(FAST_AT):
        jobs.append(dict(uid=f'F{i}',side="AB"[i%2],kind='fast',idx=(i*5)%36,at=t))
    for i,t in enumerate([2150,7350]):
        jobs.append(dict(uid=f'C{i}',side="AB"[i%2],kind='command',idx=6+i*3,at=t))
    times={0:[],2:[3940,6870],5:[400,1800,3940,6870,8510],20:[i*470+180 for i in range(20)]}
    for i,t in enumerate(times[count]):
        jobs.append(dict(uid=f'S{i}',side="AB"[i%2],kind='sort',idx=(i*3)%16,at=t))
    return sorted(jobs,key=lambda w:w["at"])
def replay(pool,views,key,n,policy):
    pending=arrivals(n)
    rows=[]
    batches=[]
    t0=CLOCK()
    while pending:
        now=elapsed(t0)
        if pending[0]['at']>now:
            time.sleep((pending[0]['at']-now)/1000)
            continue
        ready=[j for j in pending if j['at']<=now]
        if policy=='limited':
            for j in ready[:]:
                if j['kind']=='sort' and (now-j['at']>=450 or any(x['kind']!='sort' for x in ready)):
                    rows.append(dict(j,status="use_index",start=now))
                    ready.remove(j)
                    pending.remove(j)
        if not ready:continue
        if policy!='fifo':ready.sort(key=lambda j:(j['kind']=='sort',j['at']))
        head=ready[0]
        kind=head['kind']
        # Merge only compatible adjacent requests, without seeing later arrivals.
        wave=[]
        for j in ready:
            if j["kind"]!=kind or len(wave)>=(8 if kind=='fast' else 1):break
            wave.append(j);pending.remove(j)
        start=elapsed(t0)
        if kind=="sort":
            result=organize(pool[key],views[head["idx"]])
            replies=[result]
            peak=result['peak']
        else:
            z=pool['g4'].wave(kind,[IDS[j["idx"]]for j in wave])
            replies=z['rows'];peak=z["peak"]
        end=elapsed(t0)
        batches.append(dict(kind=kind,uids=[j['uid'] for j in wave],start=start,end=end,peak=peak))
        for j,r in zip(wave,replies,strict=True):
            # Release the whole inference batch at the end, then simulate the host submission.
            rows.append(dict(j,status='ran',start=start,end=end,wait=round(start-j['at'],3),
                     ready_ms=round(end-j['at']+(0 if kind=='sort' else DELAY),3),raw=r))
    return dict(mode=key,count=n,policy=policy,batches=batches,rows=rows)
def main(g,f):
    views=read(ROOT/'inputs.json')
    pool={k:Engine(k,paths(g,f,k)) for k in ("g4","g12","rr")}
    for kind in ('fast','command'):pool['g4'].wave(kind,IDS[:2])
    for e in pool.values():organize(e,views[0])
    dest=OUT/'dispatch'
    save(dest/'environment.json',dict(models={k:e.info for k,e in pool.items()},
         scripts={p:digest(ROOT/p)for p in ['mixed.py','study.py','inbox.py']}))
    with (dest/'trace.jsonl').open('x')as out:
        for trial,seq in enumerate((NAMES,list(reversed(NAMES)))):
            for name,n,policy in seq:
                r=replay(pool,views,name,n,policy)
                log(out,dict(trial=trial,**r))
                chosen=[j["ready_ms"]for j in r["rows"]if j["kind"]!='sort']
                print(trial,name,n,policy,round(r["batches"][-1]['end']),max(chosen),sum(x>=2000 for x in chosen),flush=True)
    print("complete mixed")
if __name__=='__main__':main(*sys.argv[1:])
