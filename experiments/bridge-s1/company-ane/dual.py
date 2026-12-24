"""Parallel full requests, one independent worker per accelerator path."""
from bench import *
names=('gpu','ane')
pool={k:ThreadPoolExecutor(max_workers=1,thread_name_prefix=k) for k in names}
def start(name):
    scorer=(gpu if name=='gpu' else ane)()
    for b in ([1,2,4,8,16,4] if name=='gpu' else [1]*4):
        scorer(rows[:b])
    return scorer
def submit(key,group,origin):
    def task():
        t=clock()-origin
        out,parts=scorers[key](group)
        return dict(lane=key,start=t,finish=clock()-origin,parts=parts,count=len(group)),out
    return pool[key].submit(task)
def complete(running):
    wait(running.values(),return_when=FIRST_COMPLETED)
    ready=[k for k,f in running.items() if f.done()]
    return sorted(ready,key=lambda k:running[k].result()[0]['finish'])
def capacity(reps):
    queue=deque((a,0,0.) for a in range(120))
    running,tickets,batches={},{},[]
    origin=clock()
    while queue or running:
        for k in names:
            if not queue or k in running:continue
            ts=tickets[k]=[queue.popleft() for _ in range(min(caps[k],len(queue)))]
            running[k]=submit(k,[job(data,120,a,j) for a,j,_ in ts],origin)
        for k in complete(running):
            rec,out=running.pop(k).result()
            answers=[]
            for (a,j,at),(idx,_) in zip(tickets.pop(k),out,strict=True):
                r=job(data,120,a,j)
                answers.append(dict(actor=a,seq=j,arrival=at,ref=r[0],tokens=r[2],choice=idx))
            end=clock()-origin
            for a in answers:
                if a['seq']+1<reps:queue.append((a['actor'],a['seq']+1,end))
            rec.update(results=answers,received=end)
            batches.append(rec)
    return dict(n=120,reps=reps,batches=batches,b=caps)
def live():
    pending,group,running={},{},{}
    last=[-1.]*120
    ix=0
    records,batches=[],[]
    origin=clock()
    def admit(now):
        nonlocal ix
        while ix<len(events) and events[ix][0]<=now:
            at,a,j,row=events[ix]
            rec=dict(actor=a,seq=j,arrival=at,ref=row[0],tokens=row[2])
            if a in pending:
                old=pending[a][0]
                old['status']='superseded' if old['arrival']+1>at else 'expired'
            records.append(rec)
            pending[a]=(rec,row)
            ix+=1
    def priority(a):
        return pending[a][0]['arrival']+1,last[a],a
    while ix<len(events) or pending or running:
        now=clock()-origin
        admit(now)
        for k in sorted([k for k,f in running.items() if f.done()],key=lambda k:running[k].result()[0]['finish']):
            rec,out=running.pop(k).result()
            end=clock()-origin
            admit(end)
            rec['received']=end
            for (r,row),(idx,_) in zip(group.pop(k),out,strict=True):
                r.update(choice=idx,batch=len(batches))
                a=r['actor']
                if a in pending and pending[a][0]['arrival']<r['arrival']+1:r['status']='stale'
                elif end>r['arrival']+1:r['status']='late'
                else:
                    r['status']='ok'
                    last[a]=end
            batches.append(rec)
        busy={r['actor'] for g in group.values() for r,_ in g}
        now=clock()-origin
        for a,(r,_) in list(pending.items()):
            if a in busy:continue
            slack=r['arrival']+1-now
            if slack<min(costs[k][1] for k in names):
                r['status']='expired' if slack<=0 else 'insufficient_time'
                del pending[a]
        for k in names:
            if k in running:continue
            now=clock()-origin
            eligible=sorted((a for a in pending if a not in busy and
                         pending[a][0]['arrival']+1-now>=costs[k][1]),key=priority)
            if not eligible:continue
            slack=pending[eligible[0]][0]['arrival']+1-now
            cap=max(b for b,t in costs[k].items() if b<=min(caps[k],len(eligible)) and t<=slack)
            group[k]=[pending.pop(a) for a in eligible[:cap]]
            running[k]=submit(k,[r for _,r in group[k]],origin)
        if running:
            # Wake on new requests as well when one worker is idle.
            timeout=max(0,events[ix][0]-(clock()-origin)) if ix<len(events) and len(running)<2 else None
            wait(running.values(),timeout=timeout,return_when=FIRST_COMPLETED)
        elif ix<len(events):time.sleep(max(0,events[ix][0]-(clock()-origin)))
    return dict(n=120,window=60,b=caps,batches=batches,requests=records,elapsed=clock()-origin)
if __name__=='__main__':
    scorers={k:pool[k].submit(start,k).result() for k in names}
    caps,costs={},{}
    for k in names:
        cap,cc=pressure.policy(previous.read(Path('raw/'+k+'.json'))['bursts'])
        caps[k]=cap
        costs[k]=cc
    log('hybrid',caps,costs)
    result=dict(model=spec,source=src,cap=caps,costs=costs,bursts=[timed(capacity,1)],closed=[])
    for _ in range(3):
        result['closed'].append(timed(capacity,4))
        save('dual',result)
    result['live']=timed(live)
    save('dual',result)
    for p in pool.values():p.shutdown()
