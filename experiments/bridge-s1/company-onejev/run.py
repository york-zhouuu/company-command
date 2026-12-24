"""Independent BF16 rerun. Call the existing company workload and scheduler unchanged."""
import json,sys
from pathlib import Path
HERE=Path(__file__).resolve().parent
SHARED=HERE.parent/'company'
sys.path[:0]=[str(SHARED),str(HERE.parent/'compact')]
import local_bf, burst, pressure
from local_bf import corpus, read, digest, job
from burst import log
RAW=HERE/'raw'
KEYS=('one','td')
def files(key):
    names=[SHARED/n for n in ('local_bf.py','burst.py','pressure.py')]+[HERE/'run.py',HERE/'约定.md']
    if key=='one':
        names.extend([HERE/'one.py',HERE.parent/'compact'/'adapters.py',HERE.parent/'compact'/'weights.json'])
    else:
        names.append(HERE.parent/'weights.json')
    return {str(p.relative_to(HERE.parent)):digest(p) for p in names}

def workload():
    data,src=corpus()
    assert src==read(SHARED/'raw'/'0.8-burst.json')['source']
    events=pressure.timetable(src)
    assert len(events)==3344
    return data,src,events

def annotate(data,events,lengths):
    if not lengths:return data,events
    def relabel(row):
        ref,request,_=row
        return ref,request,lengths[ref]
    return ({k:list(map(relabel,v)) for k,v in data.items()},
            [(a,b,c,relabel(r)) for a,b,c,r in events])

def execute(key,phase,path):
    assert __debug__ and key in KEYS and phase in ('burst','pressure')
    burst.HERE=HERE  # Route the shared atomic writer to this run's own directory.
    out=RAW/f'{key}-{phase}.json'
    assert not out.exists()
    data,sources,events=workload()
    code=files(key)
    previous=RAW/f'{key}-burst.json'
    if phase=='pressure':
        ref=read(previous)
        assert ref['source']==sources and len(ref['bursts'])==5 and ref['code']==code
        cap,costs=pressure.policy(ref['bursts'])
        assert costs[1]==min(costs.values())
        log(key,'batch',cap,costs,'events',len(events))
    if key=='one':
        from one import initialize
        score,meta,mx,lengths=initialize(path,data,events)
        data,events=annotate(data,events,lengths)
    else:
        score,meta,mx=local_bf.init('0.8',path)
        lengths={}
    log(key,meta)
    assert mx.default_device()==mx.gpu
    if phase=='burst':
        checks=burst.warm(score,data)
        record=dict(meta=meta,source=sources,code=code,warm=checks,bursts=[],lengths=lengths)
        rows=[job(data,120,i,0) for i in range(120)]
        for b in [8,16,4,2,1]:
            result=burst.burst(score,rows,b)
            record['bursts'].append(result)
            record['peak']=mx.get_peak_memory()
            burst.save(out.name,record)
            log(key,b,round(result['batches'][-1]['finish'],3),'first',round(result['batches'][0]['finish'],3),
                'in 1s',sum(len(x['results']) for x in result['batches'] if x['finish']<=1))
    else:
        assert lengths==ref['lengths']
        assert all(ref['meta'][k]==v for k,v in meta.items() if k!='load_s')
        for i in range(3):
            score([job(data,120,a,i) for a in range(cap)])
        record=dict(meta=meta,baseline=digest(previous),code=code,costs=costs,cap=cap)
        for n,reps in [(120,4),(160,3)]:
            record[str(n)]=pressure.closed(score,data,n,reps,cap)
            record['peak']=mx.get_peak_memory()
            burst.save(out.name,record)
        record['live']=pressure.live(score,events,cap,costs)
        record['peak']=mx.get_peak_memory()
        burst.save(out.name,record)
        log(key,'done',record['peak'])
    assert files(key)==code
if __name__=='__main__':
    execute(sys.argv[1],sys.argv[2],Path(sys.argv[3]).resolve())
