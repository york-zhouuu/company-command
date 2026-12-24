"""Reverse device order with the same inputs and caps. Keep both models loaded."""
import dual as d
from bench import *
def individual(k,fn,*args):
    return d.pool[k].submit(fn,d.scorers[k],*args).result()
def repeat():
    d.scorers={k:d.pool[k].submit(d.start,k).result() for k in d.names}
    d.caps,d.costs={},{}
    for k in d.names:
        d.caps[k],d.costs[k]=pressure.policy(previous.read(Path('raw/'+k+'.json'))['bursts'])
    for k in ('dual','ane','gpu'):
        log('reverse',k)
        rec=dict(closed=[],source=src,model=spec)
        for _ in range(3):
            r=timed(d.capacity,4) if k=='dual' else timed(individual,k,pressure.closed,data,120,4,d.caps[k])
            rec['closed'].append(r)
            save(k+'-repeat',rec)
        rec['live']=timed(d.live) if k=='dual' else timed(individual,k,pressure.live,events,d.caps[k],d.costs[k])
        save(k+'-repeat',rec)
    for p in d.pool.values():p.shutdown()
if __name__=='__main__':repeat()
