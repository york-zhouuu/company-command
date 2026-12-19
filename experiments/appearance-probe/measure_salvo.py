"""Summarize Godot draw timestamps. Check four model-backed contacts and real combat outcomes."""
from pathlib import Path
import csv, json, math, statistics
from fetch import SPEC
DIR=Path(__file__).parent/'views/salvo'
def ms(delta):return round(delta/1000,2)
def stats(values):
    seq=sorted(values)
    return {'fps':round(1e6/statistics.mean(seq),2),'frames':len(seq),'p95':ms(seq[math.ceil(len(seq)*.95)-1]),
            'max':ms(max(seq)),'over33':sum(x>1e6/30 for x in seq),'over50':sum(x>50000 for x in seq)}

def summarize(r):
    name=r['name']
    with (DIR/f'{name}.csv').open() as f:points=list(csv.DictReader(f))
    frames=[int(t['post_draw_us']) for t in points]
    assert all(b>a for a,b in zip(frames,frames[1:]))
    assert 0<=frames[0]-r['start_us']<100000 and abs(r['end_us']-frames[-1])<100000
    ev=r['events']
    hits=[e for e in ev if e['kind']=='hit']
    patches=[e for e in ev if e['kind']=='patch']
    shots=[]
    assert len(hits)==4 and len(patches)==(0 if name=='base' else 4)
    for index,h in enumerate(hits,1):
        assert index==h['v'] and h['impact']>=h['due'] and h['draw_us']>=h['impact']
        t=dict(shot=index,cell=h['cell'],removed=h['removed'],overlap=h['overlap'],launch_ms=ms(h['fire']-r['start_us']),
               flight_ms=ms(h['due']-h['fire']),impact_ms=ms(h['draw_us']-h['fire']),compute_ms=h['cpu_ms'])
        if patches:
            p=next(p for p in patches if p['v']==index)
            info=p['info']
            assert info['model']==SPEC['id'] and info['revision']==SPEC['sha']
            assert p['draw_us']>=h['draw_us'] and p['received']>=h['fire']
            t.update(inference_ms=info['inference_ms'],ready_ms=ms(p['received']-h['fire']),
                     lead_ms=ms(h['due']-p['received']),after_ms=ms(p['draw_us']-h['draw_us']),
                     ready_before=p['received']<=h['due'],same_frame=p['draw_us']==h['draw_us'],
                     on_screen_ms=ms(p['draw_us']-h['fire']),pixels=p['pixels'],
                     driver_mb=round(info['mps_driver_bytes']/1e6,1),seed=info['seed'])
        shots.append(t)
    lo=hits[0]['fire']
    hi=hits[-1]['due']+1500000
    full=[b-a for a,b in zip(frames,frames[1:])]
    during=[b-a for a,b in zip(frames,frames[1:]) if a<hi and b>=lo]
    assert min(r['fight']['deaths'])>0
    return dict(name=name,step_us=r['step_us'],full=stats(full),burst=stats(during),focus=round(sum(int(t['focused']) for t in points)/len(points),3),
              resolution=r['resolution'],ready_ms=r.get('ready_ms'),shots=shots,combat=r['fight']['result'],
              losses=r['fight']['deaths'],inference_ms=round(statistics.median(t['inference_ms'] for t in shots),2) if patches else None,
              ready_median_ms=round(statistics.median(t['ready_ms'] for t in shots),2) if patches else None,
              after_ms=round(statistics.median(t['after_ms'] for t in shots),2) if patches else None,
              same=sum(t['same_frame'] for t in shots) if patches else None)

def main():
    rounds=json.loads((DIR/'runs.json').read_text())
    data={r['name']:summarize(r) for r in rounds}
    assert len(rounds)==8
    for r in rounds:
        if r['name'] in ('early','small','reactive','cold'):assert r['fight']==rounds[0]['fight'],r['name']
    assert data['flank']['combat']!=data['early']['combat'] and data['reserve']['losses']!=data['early']['losses']
    for row in data.values():
        print(row['name'],row['full'],row['burst'],row['focus'],row['inference_ms'],row['ready_median_ms'],row['after_ms'],row['same'])
    (DIR/'summary.json').write_text(json.dumps(data,indent=2,ensure_ascii=False)+'\n')
    (DIR/'measure.js').write_text("window.salvo="+json.dumps(data,separators=(',',':'),ensure_ascii=False)+";\n")
if __name__=='__main__':main()
