"""Company pressure. Capacity with no expiry, then timed requests on a replay clock."""
from local_bf import HERE, ARCH, corpus, job, init, clock, digest, read
from burst import save, log
from pathlib import Path
from collections import deque
import random, time, sys, math

def percentile(values,q=.95):
    xs=sorted(values)
    return xs[math.ceil(len(xs)*q)-1]

def policy(runs):
    # Reserve p95 measured cost before submission. Pick best sustained throughput
    # among configurations that can finish one batch within the soft budget.
    costs={r['b']:percentile(t['finish']-t['start'] for t in r['batches']) for r in runs}
    times={r['b']:r['batches'][-1]['finish'] for r in runs}
    eligible=[b for b,c in costs.items() if c<=.5]
    return min(eligible,key=times.get),costs

def closed(score,data,n,reps,b):
    # FIFO of independently renewing actors. No barrier between service rounds.
    queue=deque((a,0,0.) for a in range(n))
    batches=[]
    start=clock()
    while queue:
        tickets=[queue.popleft() for _ in range(min(b,len(queue)))]
        batch=[job(data,n,a,j) for a,j,_ in tickets]
        before=clock()-start
        replies,parts=score(batch)
        answers=[dict(actor=a,seq=j,arrival=at,ref=r[0],tokens=r[2],choice=o[0])
                 for (a,j,at),r,o in zip(tickets,batch,replies)]
        end=clock()-start
        for a,j,_ in tickets:
            if j+1<reps:
                queue.append((a,j+1,end))
        batches.append(dict(start=before,finish=end,parts=parts,results=answers))
        if len(batches)*b%n==0:
            log(n,'closed',len(batches)*b//n,round(end,3))
    return dict(n=n,reps=reps,b=b,batches=batches)

def timetable(sources,n=120,window=60):
    # Reuse individual battle traces as exogenous arrival clocks. Keep all
    # positions occupied by starting a new archived trace after the last action.
    pools={key:[] for key in 'ABCDY'}
    rng=random.Random(6412)
    for name in sorted(sources):
        p=ARCH/name
        episode=read(p)
        segment=[]
        for i,d in enumerate(episode['steps']):
            dt=d['after']['t']-d['before']['t']
            assert dt>0 and len(d['req']['questions']['contact']['criteria'])>=2
            segment.append((p.stem+'/'+str(i+1),d['req'],d['tokens'],dt))
        pools[episode['case'][0]].append(segment)
    for pool in pools.values():
        rng.shuffle(pool)
    events=[]
    for a in range(n):
        now=seq=0
        pool=pools['ABCDY'[a%5]]
        pos=a//5
        while now<10*window:
            for ref,req,tokens,dt in pool[pos%len(pool)]:
                if now>=10*window:
                    break
                events.append((now/10,a,seq,(ref,req,tokens)))
                seq+=1
                now+=dt
            pos+=1
    return sorted(events)

def live(score,events,b,costs,n=120,window=60):
    # No oracle: the scheduler can only see events released at or before now.
    pending={}
    last=[-1.]*n
    records=[]
    batches=[]
    caps=sorted([c for c in costs if c<=b],reverse=True)
    next_event=0
    origin=clock()
    def admit(now):
        nonlocal next_event
        while next_event<len(events) and events[next_event][0]<=now:
            at,a,j,row=events[next_event]
            ticket=dict(actor=a,seq=j,arrival=at,ref=row[0],tokens=row[2])
            if a in pending:
                older=pending[a][0]
                older['status']='superseded' if older['arrival']+1>at else 'expired'
            pending[a]=(ticket,row)
            records.append(ticket)
            next_event+=1
    while next_event<len(events) or pending:
        now=clock()-origin
        admit(now)
        for a,(r,row) in list(pending.items()):
            if r['arrival']+1<=now:
                r['status']='expired'
                del pending[a]
        # Earlier absolute expiry first. On ties prefer the longest-unserved.
        ordered=sorted(pending,key=lambda a:(pending[a][0]['arrival']+1,last[a],a))
        chosen=[]
        for a in ordered:
            r=pending[a][0]
            slack=r['arrival']+1-now
            if slack<min(costs[c] for c in caps):
                # Keep off the device. Late work is never considered delivered.
                r['status']='insufficient_time'
                del pending[a]
            else:
                chosen.append(a)
        if not chosen:
            if next_event<len(events):
                time.sleep(max(0,events[next_event][0]-(clock()-origin)))
            continue
        slack=pending[chosen[0]][0]['arrival']+1-now
        cap=next(c for c in caps if c<=len(chosen) and costs[c]<=slack)
        group=[pending.pop(a) for a in chosen[:cap]]
        before=clock()-origin
        answers,parts=score([row for _,row in group])
        for (r,row),ans in zip(group,answers):
            r.update(choice=ans[0],batch=len(batches))
        admit(clock()-origin)
        end=clock()-origin
        admit(end)
        for r,row in group:
            a=r['actor']
            if a in pending and pending[a][0]['arrival']<r['arrival']+1:
                r['status']='stale'
            elif end>r['arrival']+1:
                r['status']='late'
            else:
                r['status']='ok'
                last[a]=end
        batches.append(dict(start=before,finish=end,parts=parts,count=cap))
        if len(batches)%80==0:
            log('deadline',round(end,2),'s',len(records),'arrived')
    return dict(n=n,window=window,b=b,batches=batches,requests=records,elapsed=clock()-origin)

if __name__=='__main__':
    _,size,path=sys.argv
    data,sources=corpus()
    baseline=HERE/'raw'/f'{size}-burst.json'
    ref=read(baseline)
    assert sources==ref['source'] and len(ref['bursts'])==5
    assert all(digest(HERE/f)==h for f,h in ref['code'].items())
    b,costs=policy(ref['bursts'])
    assert costs[1]==min(costs.values())
    arrivals=timetable(sources)
    log(size,'batch',b,costs,'timed',len(arrivals))
    score,meta,mx=init(size,Path(path))
    assert all(ref['meta'][k]==v for k,v in meta.items() if k!='load_s')
    for i in range(3):
        score([job(data,120,a,i) for a in range(b)])
    record=dict(meta=meta,baseline=digest(baseline),code=digest(HERE/'pressure.py'),costs=costs,cap=b)
    for n,reps in [(120,4),(160,3)]:
        record[str(n)]=closed(score,data,n,reps,b)
        record['peak']=mx.get_peak_memory()
        save(f'{size}-pressure.json',record)
    record['live']=live(score,arrivals,b,costs)
    record['peak']=mx.get_peak_memory()
    save(f'{size}-pressure.json',record)
    log(size,'done',record['peak'])
