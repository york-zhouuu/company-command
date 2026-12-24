"""Read measured times only. A person's consecutive answer times define their interval."""
from collections import Counter,defaultdict
from statistics import mean,median
from pathlib import Path
import math,json,csv
def q(x,p=.95):
    return sorted(x)[math.ceil(len(x)*p)-1]
def dist(x):
    return dict(n=len(x),avg=mean(x),median=median(x),p95=q(x),maximum=max(x))
def read(k):
    return json.loads(Path('raw/'+k+'.json').read_text())
def end(b):return b.get('received',b['finish'])
def two_lanes(r):
    intervals={k:[] for k in ['ane','gpu']}
    for b in r['batches']:
        intervals[b['lane']].append((b['start'],b['finish']))
    return sum(max(0,min(b,d)-max(a,c)) for a,b in intervals['ane'] for c,d in intervals['gpu'])
def choices(r):
    return {(v['actor'],v.get('seq',0),v['ref']):v['choice'] for b in r['batches'] for v in b['results']}
def capacity(k,r):
    times=defaultdict(list)
    count=Counter()
    for b in r['batches']:
        for v in b['results']:
            times[v['actor']].append(end(b))
            count[b.get('lane',k)]+=1
    assert len(times)==120 and all(len(v)==r.get('reps',1) for v in times.values())
    gaps=[t-s for ts in times.values() for s,t in zip(ts,ts[1:])]
    t=max(end(b) for b in r['batches'])
    sec=sum(count.values())/t
    answer=dict(finish=t,hz=sec,first_second=sum(ts[0]<=1 for ts in times.values()),lanes=count,
                mJ=r['system_mJ'],overlap=two_lanes(r) if k=='dual' else None)
    if gaps:answer['gaps']=dist(gaps)
    return answer,gaps
def live(k,r):
    times=defaultdict(list)
    counts,who=Counter(),Counter()
    latency=[]
    within=Counter()
    seen=set()
    for v in r['requests']:
        assert (v['actor'],v['seq']) not in seen
        seen.add((v['actor'],v['seq']))
        counts[v['status']]+=1
        if v['status']!='ok':continue
        b=r['batches'][v['batch']]
        t=end(b)
        who[b.get('lane',k)]+=1
        latency.append(t-v['arrival'])
        times[v['actor']].append(t)
        if t<=1:within[v['actor']]+=1
    assert len(seen)==3344 and max(latency)<=1
    gaps=[t-s for ts in times.values() for s,t in zip(ts,ts[1:])]
    return dict(counts=counts,valid_pct=100*counts['ok']/len(seen),actors=len(times),
                first_second=len(within),lanes=who,response=dist(latency),gaps=dist(gaps),
                mJ=r['system_mJ'],overlap=two_lanes(r) if k=='dual' else None)
def summary(keys):
    result={}
    base=read('gpu')
    ref=choices(base['closed'][0])
    assert len(ref)==480
    trace=[(v['actor'],v['seq'],v['arrival'],v['ref'],v['tokens']) for v in base['live']['requests']]
    for k in keys:
        d=read(k)
        assert d['model']==base['model'] and d['source']==base['source']
        assert trace==[(v['actor'],v['seq'],v['arrival'],v['ref'],v['tokens']) for v in d['live']['requests']]
        bu=next(z for z in d['bursts'] if z['b']==d['cap'])
        stats=dict(cap=d['cap'],burst=capacity(k,bu)[0],runs=[],live=live(k,d['live']))
        intervals=[]
        for r in d['closed']:
            row,gaps=capacity(k,r)
            intervals.extend(gaps)
            pred=choices(r)
            assert ref.keys()==pred.keys() and len(gaps)==360
            row['same_as_gpu']=sum(ref[i]==pred[i] for i in ref)
            stats['runs'].append(row)
        assert len(intervals)==1080
        stats['gaps']=dist(intervals)
        stats['hz']=1440/sum(z['finish'] for z in stats['runs'])
        if k=='ane':
            bs=[b for z in d['closed'] for b in z['batches']]
            stats['avg_ms_parts']=[1000*mean(t) for t in zip(*(b['parts'] for b in bs))]
        result[k]=stats
    return result
if __name__=='__main__':
    import sys
    keys=sys.argv[1:] or ['gpu','ane','dual']
    stats=summary(keys)
    if len(keys)==3:
        Path('raw/first-summary.json').write_text(json.dumps(stats,indent=2)+'\n')
        with Path('choices.csv').open('w') as f:
            wr=csv.writer(f)
            wr.writerow(['actor','sequence','source','gpu','ane_cpu','dual','routed_to'])
            lut=[choices(read(k)['closed'][0]) for k in keys]
            lanes={(x['actor'],x['seq']):b['lane'] for b in read('dual')['closed'][0]['batches'] for x in b['results']}
            for i in sorted(lut[0]):wr.writerow([*i,*(chr(65+z[i]) for z in lut),lanes[i[:2]]])
    for k,s in stats.items():
        print(k,'burst',s['burst'],'throughput',s['hz'],'gaps',s['gaps'])
        print('runs',[(r['hz'],r['same_as_gpu'],r['lanes'],r['overlap']) for r in s['runs']])
        print('live',s['live'],s.get('avg_ms_parts'))
