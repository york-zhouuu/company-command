"""Pool the normal and reverse-order passes while preserving all per-round data."""
from analyze import *
keys=['gpu','ane','dual']
def project(k):
    first,second=[read(k+suffix) for suffix in ['','-repeat']]
    assert first['model']==second['model'] and first['source']==second['source']
    return [first,second]
def player(first):
    res=[[] for _ in range(120)]
    for b in first['batches']:
        for r in b['results']:
            res[r['actor']].append(round(end(b)*1000))
    return res
def event_times(r):
    res=[[] for _ in range(120)]
    for v in r['requests']:
        t=None if v['status']!='ok' else round(1000*end(r['batches'][v['batch']]))
        res[v['actor']].append(t)
    return res
def calculate():
    all_data={k:project(k) for k in keys}
    gpu=all_data['gpu'][0]
    ref=choices(gpu['closed'][0])
    trace=[(v['actor'],v['seq'],v['arrival'],v['ref'],v['tokens']) for v in gpu['live']['requests']]
    assert len(trace)==3344 and len(ref)==480
    table={}
    visual={}
    csvrows=[]
    for k,series in all_data.items():
        assert all(z['model']==gpu['model'] and z['source']==gpu['source'] for z in series)
        d=series[0]
        bu=next(z for z in d['bursts'] if z['b']==d['cap'])
        s=dict(cap=d['cap'],burst=capacity(k,bu)[0],runs=[],replays=[])
        table[k]=s
        intervals,success_gaps,delay=[],[],[]
        visual[k]=dict(rounds=[],live=[])
        energies=Counter()
        lanes=Counter()
        same=[]
        for p,z in enumerate(series):
            response=z['live']
            assert trace==[(v['actor'],v['seq'],v['arrival'],v['ref'],v['tokens']) for v in response['requests']]
            log=live(k,response)
            s['replays'].append(log)
            visual[k]['live'].append(event_times(response))
            times=[[] for _ in range(120)]
            for v in response['requests']:
                if v['status']=='ok':
                    t=end(response['batches'][v['batch']])
                    delay.append(t-v['arrival'])
                    times[v['actor']].append(t)
            success_gaps.extend(t-a for vv in times for a,t in zip(vv,vv[1:]))
            for i,vv in enumerate(times):
                gaps=[t-a for a,t in zip(vv,vv[1:])]
                csvrows.append([k,p+1,i+1,len(visual[k]['live'][-1][i]),len(vv),round(median(gaps),4) if gaps else '',round(max(gaps),4) if gaps else ''])
            for r in z['closed']:
                stats,gaps=capacity(k,r)
                intervals.extend(gaps)
                pred=choices(r)
                assert ref.keys()==pred.keys() and len(gaps)==360
                stats['same_as_gpu']=sum(ref[i]==pred[i] for i in ref)
                same.append(stats['same_as_gpu'])
                s['runs'].append(stats)
                energies.update(stats['mJ'])
                lanes.update(stats['lanes'])
                visual[k]['rounds'].append(player(r))
        assert len(intervals)==2160 and len(same)==6
        wall=sum(z['finish'] for z in s['runs'])
        s.update(hz=2880/wall,gaps=dist(intervals),same=same,lanes=lanes,
                 avg_system_watts={dev:val/1000/wall for dev,val in energies.items()},
                 response=dist(delay),delivered_gaps=dist(success_gaps),valid=len(delay),
                 percent=100*len(delay)/6688,missed=6688-len(delay))
        if k=='dual':s['overlap_pct']=100*sum(z['overlap'] for z in s['runs'])/wall
        if k=='ane':
            bs=[b for z in series for r in z['closed'] for b in r['batches']]
            s['avg_ms_parts']=[1000*mean(t) for t in zip(*(b['parts'] for b in bs))]
        print(k,{key:v for key,v in s.items() if key not in ('runs','replays')})
        print('passes',[(round(a['hz'],2),round(a['gaps']['median'],3)) for a in s['runs']])
        print('replays',[(r['counts']['ok'],round(r['response']['median'],4),r['lanes']) for r in s['replays']])
        print('person 61',visual[k]['rounds'][0][60])
    with Path('people.csv').open('w') as out:
        wr=csv.writer(out)
        wr.writerow(['path','pass','person','requests','valid','median_gap_s','longest_gap_s'])
        wr.writerows(csvrows)
    Path('summary.json').write_text(json.dumps(table,indent=2)+'\n')
    return visual
if __name__=='__main__':
    import os
    data=calculate()
    if os.getenv('ONEJEV_VISUAL'):
        p=Path(os.environ['ONEJEV_VISUAL'])
        s=p.read_text()
        left,rest=s.split('/*events-begin*/')
        _,right=rest.split('/*events-end*/')
        p.write_text(left+'/*events-begin*/'+json.dumps(list(data.values()),separators=(',',':'))+'/*events-end*/'+right)
