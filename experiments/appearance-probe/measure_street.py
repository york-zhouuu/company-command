"""Reduce draw timestamps and paired screenshots without rendering or running a model."""
from pathlib import Path
import json,csv
import cv2
import numpy as np
from street_model import MAP,S,SEEDS,SPEC,PROMPTS,digest,finish
D=MAP.parent
def load(name):return json.loads((D/name).read_bytes())
def pic(path,flag=cv2.IMREAD_COLOR_RGB):
    a=cv2.imread(str(D/path),flag)
    assert a is not None,path
    return a

def summary(samples):
    data=np.array(samples)
    return dict(fps=round(1000/np.mean(data),2),p95=round(np.percentile(data,95),2),
                p99=round(np.percentile(data,99),2),maximum=round(max(samples),2),
                slow=int((data>1000/30).sum()),n=len(samples))
def median(a):return round(float(np.median(a)),2)

def calculate():
    raw=load('timings.json')
    assert raw['model']['model']==SPEC['id'] and raw['model']['revision']==SPEC['sha']
    assert raw['resolution']=='(1280, 820)' and len(raw['runs'])==13
    ref=raw['runs'][0]['fight']
    assert min(ref['deaths'])>0
    modes=[]
    for mode in range(4):
        trials=[t for t in raw['runs'] if t['mode']==mode and t['file']!='reserve']
        assert len(trials)==3
        dt=[];online=[];by_stage=[[] for _ in range(4)];window=[]
        for t in trials:
            assert t['fight']==ref
            with (D/(t['file']+'.csv')).open() as f:rows=list(csv.DictReader(f))
            assert t['frames']==len(rows)
            frames=np.array([int(r['elapsed_us']) for r in rows])
            intervals=np.diff(frames)/1000
            assert (intervals>0).all()
            dt.extend(intervals)
            online.extend([int(r['focused']) for r in rows])
            for r,ms in zip(rows[1:],intervals):by_stage[int(r['stage'])].append(ms)
            # Same wall-clock windows for every mode, including the non-generative controls.
            for event in (300000,3200000,7000000):
                window.extend(intervals[(frames[1:]>=event)&(frames[:-1]<event+500000)])
            assert len(t['jobs'])==(3 if mode>=2 else 0)
        row=dict(all=summary(dt),perStage=list(map(summary,by_stage)),burst=summary(window),
                 focus=round(float(np.mean(online)),4),events=[])
        if mode>=2:
            for stage in range(1,4):
                jobs=[r['jobs'][str(stage)] for r in trials]
                base=jobs[0]['info']
                a=pic(f'maps/ref{stage}.png')
                generated=pic(f'samples/{stage}_{mode}.png')
                mask=pic('maps/'+('local' if mode==2 else 'wide')+str(stage)+'.png',0)
                assert base['seed']==SEEDS[stage] and base['prompt']==PROMPTS[stage]
                assert generated.shape==(S,S,3)
                assert digest(a.tobytes())==base['input'] and digest(generated.tobytes())==base['raw']
                patch=(D/f'samples/{stage}_{mode}.rgba').read_bytes()
                assert digest(patch)==base['patch']
                assert patch==finish(base,generated,a,mask).tobytes()
                for j in jobs:
                    assert j['info']['patch']==base['patch'] and j['info']['raw']==base['raw']
                    assert j['draw']>=j['ready'] and j['wait_ms']>=0
                row['events'].append(dict(infer=median([j['info']['inference'] for j in jobs]),
                    ready=median([j['request_ms'] for j in jobs]),delay=median([j['wait_ms'] for j in jobs]),
                    maxDelay=max(j['wait_ms'] for j in jobs),driver=max(j['info']['driver_MB'] for j in jobs),
                    same=sum(j['wait_ms']==0 for j in jobs)))
            row['inference']=median([j['info']['inference'] for r in trials for j in r['jobs'].values()])
            row['ready']=median([j['request_ms'] for r in trials for j in r['jobs'].values()])
        modes.append(row)
    control=raw['runs'][-1]
    assert control['file']=='reserve' and control['fight']['result']!=ref['result'] and min(control['fight']['deaths'])>0
    for sample in (ref,control['fight']):
        for e in sample['events']:
            if 'hp' in e:assert e['by'] and e['cause'] and e['effect'] and e['hp']<e['before']
    for k in [1,2,3]:
        assert np.array_equal(pic(f'samples/{k}_2.png'),pic(f'samples/{k}_3.png'))
    return dict(modes=modes,model=raw['model'],cold=raw['cold_ms'],fight=ref,reserve=control['fight'])

def speed(fight):
    data=load('uncapped.json')
    assert data['resolution']=='(1280, 820)' and data['cap']==0 and len(data['runs'])==4
    groups=[None]*4
    for t in data['runs']:
        m=t['mode']
        assert t['fight']==fight
        a=np.genfromtxt(D/(t['file']+'.csv'),delimiter=',',skip_header=1)
        assert t['frames']==len(a) and a.shape[1]==3
        durations=np.diff(a[:,0])/1000
        assert durations.min()>0
        period=[]
        for event in (300000,3200000,7000000):
            period.extend(durations[(a[1:,0]>=event)&(a[:-1,0]<event+500000)])
        for j in t['jobs'].values():
            assert j['info']['patch']==digest((D/'samples'/f"{int(j['info']['stage'])}_{m}.rgba").read_bytes())
        groups[m]=dict(all=summary(durations),burst=summary(period),focus=round(float(a[:,2].mean()),4),
            ready=median([j['request_ms'] for j in t['jobs'].values()]) if m>=2 else None)
    assert all(groups)
    return groups

def foreground():
    # Separate archived foreground check. Do not pool the interrupted fifth run.
    source=load('foreground/timings.json')
    assert source['resolution']=='(1280, 820)' and source['cap']==60
    complete=source['runs'][:4]
    assert [t['mode'] for t in complete]==[0,1,2,3]
    report=[]
    for t in source['runs']:
        a=np.genfromtxt(D/'foreground'/(t['file']+'.csv'),delimiter=',',skip_header=1)
        assert t['frames']==len(a)
        if t['round']==0:
            assert np.all(a[:,2]) and t['fight']==complete[0]['fight']
        report.append(dict(mode=t['mode'],file=t['file'],all=summary(np.diff(a[:,0])/1000),focus=float(a[:,2].mean()),
                           ready=[j['request_ms'] for j in t['jobs'].values()],
                           wait=[j['wait_ms'] for j in t['jobs'].values()]))
    return report

def compare():
    scores=[]
    for v in range(3):
        scene=[]
        for k in range(4):
            group=[pic(f'shots/{v}_{k}_{i}.png').astype(np.int16) for i in range(4)]
            matte=pic(f'shots/{v}_{k}_mask.png',0)>96
            assert .01<matte.mean()<.84,(v,k,matte.mean())
            assert all(a.shape==(820,1280,3) for a in group)
            assert np.abs(group[0]-group[1]).max()>60
            record=dict(surface=int(matte.sum()),diff=[])
            for a,b in [(1,2),(1,3),(2,3)]:
                diff=np.abs(group[a]-group[b])
                strong=diff.max(axis=2)>=16
                if not k:assert not strong.any()
                if k:assert (strong & matte).sum()>8
                assert (strong & ~matte).sum()<max(18,.025*strong.sum()),(v,k,a,b,int((strong&~matte).sum()))
                record['diff'].append(dict(pixels=int((strong & matte).sum()),
                    house=round(float(100*strong[matte].mean()),3),
                    screen=round(float(100*(strong & matte).mean()),4),
                    mean=round(float(diff[matte].mean()),3)))
            scene.append(record)
        scores.append(scene)
    return scores
if __name__=='__main__':
    report=calculate()
    for n,r in enumerate(report['modes']):print(n,r['all'],r['burst'],r['focus'],r['events'])
    report['free']=speed(report['fight'])
    if (D/'foreground/timings.json').exists():report['focus_check']=foreground()
    print('uncapped',report['free'])
    report['shots']=compare()
    for i,a in enumerate(report['shots']):
        print(i,[[x['house'] for x in t['diff']] for t in a])
    (D/'report.json').write_text(json.dumps(report,indent=2,ensure_ascii=False)+'\n')
    (D/'report.js').write_text('window.street='+json.dumps(report,ensure_ascii=False,separators=(',',':'))+';\n')
