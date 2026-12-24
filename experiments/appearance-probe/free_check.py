"""Validate local orders, game snapshots, combat and frame times without editing a render."""
import json,itertools
from pathlib import Path
from free_space import SITE,CFG,OUT,ROOT,evaluate,linked,valid,connection_mask,field,shape_at,position
from post_check import frame_summary,diff,sha
import cv2
import numpy as np
OLD=ROOT/'views/post'
TYPES=['rule','old','free','first','second','third','fourth','fifth']
CAMERAS=['street','near','left','far','back']
def read(name,root=OUT):return json.loads((root/(name+'.json')).read_text())
def pic(cam,k,i):
    where=OLD if cam!='back' and k in ['rule','old','plain','bare'] else OUT
    if where==OLD and k=='old':k='model'
    name=cam+'_'+(str(i)+'_' if k not in ['plain','bare'] else '')+k+'.png'
    img=cv2.imread(str(where/'shots'/name),cv2.IMREAD_COLOR)
    assert img is not None and img.shape==(820,1280,3),name
    return img
def validate(p,i,source=None):
    assert SITE['profiles'][i][1] in p['order']
    cmds=[]
    for r in p['steps']:
        assert r['raw']==''.join(ch for legal,ch in r['trace'] if ch in legal)
        if source is not None and 'image' in r:
            assert r['image']==sha(source/f'feedback/{i}_{len(cmds):02d}.png'),(i,source,len(cmds))
        if r['cmd'] and not r['error']:cmds.append(r['cmd'])
    assert cmds==p['commands']
    canonical=[{k:(int(v) if isinstance(v,float) and v.is_integer() else v) for k,v in cmd.items()} for cmd in cmds]
    check=evaluate(canonical)
    for k in ['minutes','zones','left','refused']:assert check[k]==p['state'][k]
    assert len(check['actions'])==len(p['state']['actions'])
    for a,b in zip(check['actions'],p['state']['actions']):
        for key,x in a.items():
            if key in ['pos','axes','dim']:np.testing.assert_allclose(x,b[key],atol=1e-8)
            else:assert x==b[key]
    return p['state']
def shape_tests(plans):
    rng=np.random.default_rng(22)
    for p in plans['profiles']:
        built=[]
        for action in p['state']['actions']:
            k,f=action['kind'],action['face']
            way=action['how']
            if way in ['头','尾']:
                mask=connection_mask(built[action['parent']-1],k,way,built)
                assert mask[action['span']-15,action['angle']]
            if way=='新':
                shape=shape_at(k,f,action['span']/10,action['angle'])
                mask=field(f,shape,built)
                assert mask[action['u'],action['v']]
                for u,v in rng.integers(0,1000,size=(20,2)):
                    assert mask[u,v]==(not valid(f,position(shape,f,u,v),built))
            built.append(action)
        for j,item in enumerate(built):
            for way in ['头','尾']:
                k=rng.choice(list(SITE['stock']) if item['face']=='地' else list('袋板网'))
                mask=connection_mask(item,k,way,built[:j+1])
                for length,ang in zip(rng.integers(0,16,size=24),rng.integers(0,mask.shape[1],size=24)):
                    sh=linked(item,k,(length+15)/10,ang,way)
                    assert mask[length,ang]==(not valid(item['face'],sh,built[:j+1]))
def summaries():
    run=read('run')
    plans=read('plans')
    shared=json.loads((ROOT/'wall/post/site.json').read_text())
    assert all(SITE[k]==v for k,v in shared.items() if k!='slots') and 'slots' not in SITE
    assert plans['site']==sha(CFG)
    assert plans['weights']==read('plans',OLD)['weights']
    assert len({p['steps'][0]['image'] for p in plans['profiles']})==1
    shape_tests(plans)
    tests={}
    for k in TYPES[2:]:
        source=OUT if k=='free' else OUT/k
        src=read('plans',source)
        assert src['site']==plans['site'] and src['weights']==plans['weights']
        if k=='first':assert src['image']==sha(OLD/'shots/near_plain.png')
        tests[k]=[]
        for i,p in enumerate(src['profiles']):
            state=validate(p,i,source)
            applied=run['sets'][i][TYPES.index(k)]
            for key in ['left','minutes','zones']:assert state[key]==applied[key]
            assert len(state['actions'])==len(applied['actions'])
            for a,b in zip(state['actions'],applied['actions']):
                for name,x in a.items():
                    if name in ['axes','pos','dim']:np.testing.assert_allclose(x,b[name],atol=1e-8)
                    else:assert x==b[name]
            if k=='free':assert state['minutes']==50
            tests[k].append(dict(note=p['note'],ms=p['ms'],quota=p.get('budget'),steps=[dict(raw=r['raw'],view=r.get('view'),err=r['error'],cmd=r['cmd'],ms=r['ms']) for r in p['steps']]))
    ref=read('run',OLD)
    battles=[]
    for i,groups in enumerate(run['battles']):
        assert groups[:2]==ref['battles'][i]
        battles.append([])
        for group in groups:
            assert any(min(b['deaths'])>0 for b in group)
            for j,b in enumerate(group):
                assert b['outcome'] and b['order']==j and b['events'][0]['command']
                hp={}
                for e in b['events'][1:]:
                    assert e['by'] and e['to'] and e['cause'] and e['effect']
                    assert e['before']==hp.get(e['to'],4)>0
                    hp[e['to']]=max(0,e['before']-len(e['by'])+e['blocked'])
                    assert hp[e['to']]==e['after']
                assert b['deaths']==[sum(e['after']==0 and e['blue']==side for e in b['events'][1:]) for side in (True,False)]
            battles[-1].append([{key:b[key] for key in ['deaths','outcome','ticks']} for b in group])
    metrics={}
    for cam in CAMERAS:
        plain=pic(cam,'plain',0)
        imgs={k:[pic(cam,k,i) for i in range(3)] for k in TYPES+['white']}
        if cam!='back':
            bare=pic(cam,'bare',0)
            for w in imgs['white']:assert diff(w,bare)>0
        metrics[cam]=dict(plain={k:[diff(a,plain) for a in imgs[k]] for k in TYPES},
            between={k:[diff(a,b) for a,b in itertools.combinations(imgs[k],2)] for k in TYPES},
            vsold={k:[diff(a,b) for a,b in zip(imgs[k],imgs['old'])] for k in TYPES})
    for cam in CAMERAS:
        r=metrics[cam]
        print(cam,'spread', {k:r['between'][k] for k in TYPES[:3]},'free/old',r['vsold']['free'],'vs empty',r['plain']['free'])
    report=dict(model=plans['model'],device=plans['device'],site=SITE,sets=run['sets'],tests=tests,battles=battles,metrics=metrics,kinds=TYPES)
    return report,run
def performance(report,run):
    timing=read('timing')
    combat=read('combat')
    old=read('timing',OLD)
    fps={}
    bymode={}
    live=[]
    for sample in timing['samples']+combat['samples']:
        k=sample['mode']
        i=sample['profile']
        a=np.loadtxt(OUT/(k+str(i)+'.csv'),delimiter=',',skiprows=1)
        dt=np.diff(a[:,0])/1000
        assert len(dt)==sample['frames'] and dt.min()>0 and abs(dt.sum()-sample['duration'])<.01
        bymode.setdefault(k,[]).extend(dt)
        fps[k+str(i)]=frame_summary(dt)
        if k=='live':
            p=sample['request']
            validate(p,i)
            assert sample['match_cache']==(p['commands']==read('plans')['profiles'][i]['commands'])
            live.append(dict(seconds=sample['duration']/1000,peak=p['peak']/2**30,mesh=sample['mesh_us']/1000,match=sample['match_cache']))
        elif k=='combat':assert sample['evidence']==run['battles'][0][2][1]
    for i,p in enumerate(combat['proposals']['profiles']):validate(p,i)
    for k,data in bymode.items():fps[k]=frame_summary(data)
    baseline=json.loads((OUT/'sync/report.js').read_text().split('=',1)[1].strip().rstrip(';'))
    assert combat['background']==timing['background']==True
    report.update(sync={k:baseline['fps'][k] for k in ['live','combat0','combat1']})
    report.update(fps=fps,live=live,startup=timing['startup_ms']/1000,cap=timing['cap'],
                  prior=[x['duration']/1000 for x in old['samples'] if x['mode']=='live'])
    print('live',live,'start',report['startup'],'prior',report['prior'])
    for k in ['white','rule','old','free','live','combat0','combat1']:print(k,fps[k])
if __name__=='__main__':
    report,run=summaries()
    performance(report,run)
    (OUT/'report.js').write_text('window.study='+json.dumps(report,ensure_ascii=False,separators=(',',':'))+';\n')
    print('PASS geometry, local input, MLX instructions, render, 72 battle results and frame samples')

