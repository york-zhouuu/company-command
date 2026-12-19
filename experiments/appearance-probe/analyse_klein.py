"""Summarize measured wall-clock intervals. Only count frames that were actually drawn."""
from pathlib import Path
import csv, json, statistics, hashlib, math

DIR=Path(__file__).resolve().parent / 'views/klein'


def read(name):
    return json.loads((DIR/name).read_text())


def metrics(dt):
    values=sorted(dt)
    def pct(p):return round(values[math.ceil(len(values)*p)-1],2)
    return dict(frames=len(dt),fps=round(1000/statistics.mean(dt),2),median_ms=pct(.5),p95_ms=pct(.95),
                p99_ms=pct(.99),max_ms=pct(1),over_25=sum(d>25 for d in dt),
                over_33=sum(d>1000/30 for d in dt),over_50=sum(d>50 for d in dt),over_100=sum(d>100 for d in dt))


def evaluate(run):
    name=run['name']
    with (DIR/(name+'.csv')).open() as f:
        frames=list(csv.DictReader(f))
    times=[int(r['post_draw_us']) for r in frames]
    assert all(a<b for a,b in zip(times,times[1:]))
    end=run['match_end_us']
    assert times and times[0]<100000 and times[-1]>end-100000, f'{name}: incomplete draw trace'
    windows=[(r['request_at_us'],r['returned_at_us']) for r in run.get('requests',[])]
    out=dict(name=name,viewport=run['viewport'],duration_ms=round(end/1000,2),result=run['result'],
             focus_ratio=round(sum(int(x['focused']) for x in frames)/len(frames),3))
    if 'generation' in run:
        assert run['wall_match'] and min(run['deaths'])>0
        out['deaths']=run['deaths']
        gen=run['generation']
        if gen:
            at=run['request_at_us']
            returned=run['returned_at_us']
            first=next(t for t in times if t>=returned)
            windows=[(at,first)]
            raw=(DIR/(name+'_raw.png')).read_bytes()
            assert hashlib.sha256(raw).hexdigest()==gen['output_sha256']
            out.update(seed=int(gen['seed']),dimensions=[gen['width'],gen['height']],rss_gb=round(gen['rss_high_water_bytes']/1e9,2),
                       mlx_peak_gb=round(gen['mlx_peak_bytes']/1e9,2),inference_ms=gen['inference_ms'],
                       ingest_ms=round(gen['ingest_ms'],2),startup_ms=round(gen['startup_ms'],2),
                       application_ms=round((first-at)/1000,1),tick=gen['tick'])
    else:
        out['deaths']=run['result']['down']
        assert min(out['deaths'])>0
        out['num_requests']=len(windows)
    full=[]
    during=[]
    trace=[]
    for a,b in zip(times,times[1:]):
        if a>=end:break
        ms=(b-a)/1000
        hit=any(a<right and b>=left for left,right in windows)
        if hit:during.append(ms)
        full.append(ms)
        trace.append([round(b/1e3),ms,int(hit)])
    out.update(full=metrics(full),active=metrics(during) if during else None,
               windows=[[round(l/1e3),round(r/1e3)] for l,r in windows])
    return out,trace


def aggregate(runs):
    result={}
    for name,group in [('standard',['warm1','warm2','warm3']),('small',['small1','small2','small3'])]:
        rows=[runs[x] for x in group]
        dt=[t[1] for row in rows for t in row[1] if t[2]]
        result[name]=dict(median_latency_ms=statistics.median(x[0]['application_ms'] for x in rows),active=metrics(dt))
    return result


def main():
    inputs=read('live_runs.json')+read('bridge_runs.json')
    runs={r['name']:evaluate(r) for r in inputs}
    by_name={k:r[0] for k,r in runs.items()}
    assert len(runs)>=15 and by_name["bridge_active"]["result"]==by_name["bridge_base"]["result"]
    assert len({by_name['warm1']['seed'],by_name['warm2']['seed'],by_name['warm3']['seed']})==3
    report={'runs':by_name,'pooled':aggregate(runs)}
    (DIR/'report.json').write_text(json.dumps(report,indent=2,ensure_ascii=False)+'\n')
    report['frames']={k:r[1] for k,r in runs.items()}
    (DIR/'report.js').write_text("window.wallLab="+json.dumps(report,separators=(',',':'),ensure_ascii=False)+";\n")
    for k,r in by_name.items():
        print(k,r.get('application_ms'),r['full']['fps'],r['full']['p95_ms'],r['full']['max_ms'],
              'active',r['active']['fps'] if r['active'] else '-',r['full']['over_50'],'over 50')
    print(report['pooled'])


if __name__=='__main__':main()
