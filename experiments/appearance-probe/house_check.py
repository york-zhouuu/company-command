"""Verify PNG inputs and actual game shots, then report paired frame intervals."""
import csv,json
import cv2
import numpy as np
from house_generate import OUT,SEED,REF,RAW,digest,TASKS,prompt,references
PLAY=OUT/'play'
def read(p):return json.loads(p.read_bytes())
def picture(name,grey=False):
    x=cv2.imread(str(PLAY/f'{name}.png'),cv2.IMREAD_GRAYSCALE if grey else cv2.IMREAD_COLOR)
    assert x is not None and x.shape[:2]==(820,1280),name
    return x.astype(np.int16)
def frames(name):
    with (PLAY/(name+'.csv')).open() as f: rows=list(csv.DictReader(f))
    t=np.array([int(r['elapsed_us']) for r in rows])
    dt=np.diff(t)/1000.
    assert (dt>0).all()
    return dict(fps=round(float(1000/dt.mean()),2),p95=round(float(np.percentile(dt,95)),2),
                longest=round(float(dt.max()),2),over33=int((dt>1000/30).sum()),
                frames=len(t),unfocused=sum(r['focused']!='1' for r in rows))
def validate():
    jobs={}
    for p in sorted(RAW.glob('*.json')):
        r=read(p)
        assert r['seed']==SEED and digest(p.with_suffix('.png'))==r['output'],p
        for source in r['files']:assert digest(REF/source['name'])==source['hash'],p
        jobs[p.stem]={'ms':r['ms'],'inputs':len(r['files'])}
    for task in TASKS:
        style,side,mode=task.split('_')
        r=read(RAW/(task+'.json'))
        assert r['prompt']==prompt(style,side,mode),task
        assert [p.name for p in references(side,mode)]==[j['name'] for j in r['files']]
    for pair in [['home_front_strict','empty_front_slate','home_front_brief','empty_front_brief'],
                 ['home_back_strict','empty_back_slate','home_back_brief','empty_back_brief']]:
        samples=[read(RAW/(x+'.json')) for x in pair]
        assert len(samples[0]['files'])==4
        assert all(all(j[k]==samples[0][k] for k in ['seed','model','rev','resolution','steps','bits','files']) for j in samples)
    for group in [('home_front_white','home_front_base','home_front_clean'),('home_front_clay','home_front_color','home_front_all')]:
        assert len({read(RAW/(j+'.json'))['prompt'] for j in group})==1
    fight=read(PLAY/'fight.json')
    assert len(fight)==6 and all(pair==fight['white'] for pair in fight.values())
    a,b=fight['white']
    assert a['deaths']!=b['deaths']
    for run in (a,b):
        assert min(run['deaths'])>0 and not run['central_sight'] and run['result']
        for e in run['events']:
            if 'hp' in e:assert e['by'] and e['to'] and e['before']>e['hp'] and e['effect'] and e['cause']
    trial=read(PLAY/'trial.json')
    assert trial['cached']==trial['concurrent']==a and trial['cap']==60
    for j,side in zip(trial['jobs'],['front','back']):
        sample=read(RAW/f'home_{side}_strict.json')
        assert all(j[k]==sample[k] for k in ['seed','model','files','prompt','steps','resolution'])
    speed={k:frames(k) for k in ('cache','concurrent')}
    stats={}
    for v in ['street','near','rear','cross']:
        visible=picture(v+'_mask',True)>96
        assert .03<visible.mean()<.8
        images={s:picture(v+'_'+s) for s in fight}
        stats[v]={'area':round(float(visible.mean())*100,2)}
        for label,x,y in [('brief','short_home','short_empty'),('detailed','home','empty'),('material','base','home'),('blank','white','home')]:
            delta=np.abs(images[x]-images[y])
            changed=delta.max(axis=2)>=16
            assert (changed&~visible).sum()<max(50,changed.sum()*.04)
            stats[v][label]={'house':round(float(changed[visible].mean())*100,2),
                             'frame':round(float((changed&visible).mean())*100,2),
                             'mean':round(float(delta[visible].mean()),2)}
    return dict(jobs=jobs,speed=speed,images=stats,concurrent_ms=[j['ms'] for j in trial['jobs']],
               peak=max(j['peak'] for j in trial['jobs']),combat=[{k:r[k] for k in ['ticks','deaths','result']} for r in (a,b)])
if __name__=='__main__':
    values=validate()
    print(json.dumps(values,ensure_ascii=False,indent=1))
    (OUT/'results.js').write_text('window.results='+json.dumps(values,ensure_ascii=False,indent=1)+';\n')

