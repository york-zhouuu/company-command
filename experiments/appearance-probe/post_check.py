"""Validate saved decisions & post-draw timestamps. No screenshot synthesis."""
from pathlib import Path
import itertools,json
import numpy as np
import cv2
from post_plan import OUT,CFG,SITE,IMAGE,sha,brief
def read(name):return json.loads((OUT/(name+'.json')).read_text())
def picture(path):
    img=cv2.imread(str(OUT/'shots'/(path+'.png')),cv2.IMREAD_COLOR)
    assert img is not None and img.shape==(820,1280,3),path
    return img
def diff(a,b):
    d=cv2.absdiff(a,b)
    return round(100*float((d.max(2)>=16).mean()),3)
def validate(row):
    plan=row['plan']
    assert len(plan)*SITE['cost']<=SITE['minutes']
    left=SITE['stock'].copy()
    free=list(SITE['slots'])
    tokens=row['choices']
    assert len(tokens) in (2*len(plan),2*len(plan)+1)
    for j,(s,k) in enumerate(plan):
        allowed=[m for m in left if left[m]>0 and any(m!='箱' or SITE['slots'][c][3]>=2 for c in free)]+['停']
        slots=[c for c in free if k!='箱' or SITE['slots'][c][3]>=2]
        assert tokens[2*j]==dict(legal=''.join(allowed),pick=k) and k in allowed
        assert tokens[2*j+1]==dict(legal=''.join(slots),pick=s) and s in slots
        left[k]-=1
        free.remove(s)
    assert row['raw'].split('、')[:len(plan)]==[c[::-1] for c in plan]
def frame_summary(data):
    return dict(fps=round(1000/float(np.mean(data)),2),p95=round(float(np.percentile(data,95)),2),
                p99=round(float(np.percentile(data,99)),2),peak=round(float(max(data)),2),
                count=len(data),slow=int(np.sum(np.array(data)>1000/30)))
def main():
    choice=read('plans')
    one=read('onepass/plans')
    trial=read('timing')
    trial_data=read('run')
    plans=trial_data['sets']
    assert choice['site']==sha(CFG) and choice['image']==sha(IMAGE)==trial['image']
    metrics={}
    for view in ['street','near','left','far']:
        images={}
        plain=picture(view+'_plain')
        bare=picture(view+'_bare')
        for k in ['model','rule','white','rulewhite']:
            images[k]=[picture(f'{view}_{i}_{k}') for i in range(3)]
        for i in range(3):
            assert diff(images['white'][i],bare)>0
            assert diff(images['rulewhite'][i],bare)>0
        row={'diff':[diff(x,y) for x,y in zip(images['rule'],images['model'])],
             'plain':{s:[diff(x,plain) for x in images[s]] for s in ['model','rule']}}
        for s in ['model','rule']:
            row[s]=[diff(*ab) for ab in itertools.combinations(images[s],2)]
        metrics[view]=row
    fps={}
    intervals={}
    for r in trial['samples']:
        name=r['mode']
        i=r['profile']
        a=np.loadtxt(OUT/(name+str(i)+'.csv'),delimiter=',',skiprows=1)
        dt=np.diff(a[:,0])/1000
        assert len(dt)==r['frames'] and dt.min()>0
        intervals.setdefault(name,[]).extend(dt)
        fps[name+str(i)]=frame_summary(dt)
        if name=='live':
            validate(r['request'])
            assert r['match_cache']==(r['request']['plan']==plans[i][1]['actions'])
    for k,v in intervals.items():fps[k]=frame_summary(v)
    combat=read('combat')
    assert combat['proposals']['image']==choice['image']
    for k,s in enumerate(combat['samples']):
        assert s['evidence']==trial_data['battles'][0][1][1]
        raw=np.loadtxt(OUT/f'combat{k}.csv',delimiter=',',skiprows=1)
        it=np.diff(raw[:,0])/1000
        assert len(it)==s['frames'] and min(it)>0
        fps[f'combat{k}']=frame_summary(it)
        assert cv2.imread(str(OUT/f'combat{k}.png')).shape==(820,1280,3)
        print('combat',k,fps[f'combat{k}'])
    for k,res in enumerate(combat['proposals']['profiles']):
        validate(res[0])
    print('combat: repeated decisions', [res[0]['plan']==plans[i][1]['actions'] for i,res in enumerate(combat['proposals']['profiles'])])
    records=[]
    for i,(rule,model) in enumerate(plans):
        request=choice['profiles'][i][0]
        assert request['instruction'].startswith(brief(i))
        validate(request)
        assert request['plan']==model['actions']
        assert not rule['refused'] and not model['refused']
        for state in (rule,model):
            assert state['minutes']<=SITE['minutes'] and state['minutes']==SITE['cost']*len(state['actions'])
            assert len(state['used'])==len(state['actions'])
            for kind,total in SITE['stock'].items():
                assert state['left'][kind]==total-sum(x[1]==kind for x in state['actions'])>=0
        pairs=trial_data['battles'][i]
        for group in pairs:
            assert any(min(b['deaths'])>0 for b in group)
            for b in group:
                events=b['events']
                assert b['outcome'] and events[0]['command']
                for e in events[1:]:
                    assert e['cause'] and e['by'] and e['effect'] and e['to'] and e['before']>=e['after']
                assert b['deaths']==[sum(e['blue']==side and e['after']==0 for e in events[1:]) for side in (True,False)]
        live=next(r for r in trial['samples'] if r['mode']=='live' and r['profile']==i)
        records.append(dict(plans=[rule,model],note=request['note'],standalone=request['ms'],fast=one['profiles'][i][0]['plan'],
            match=live['match_cache'],same=len(set(rule['actions'])&set(model['actions'])),ms=live['duration'],peak=live['request']['peak'],mesh=live['mesh_us']/1000,rule_ms=trial['prep'][i]['rule_us']/1000,
            battle=[[{k:b[k] for k in ['order','outcome','ticks','deaths']} for b in group] for group in pairs]))
    data=dict(views=metrics,fps=fps,profiles=records,model=choice['model'],startup=trial['startup_ms'],site=SITE)
    (OUT/'report.js').write_text('window.study='+json.dumps(data,ensure_ascii=False,indent=1)+';\n')
    print('Visuals',metrics)
    print('Frames',{k:v for k,v in fps.items() if k in intervals})
    print('Same placements across methods',[r['same'] for r in records])
    print('PASS input hashes, legal choices, budget, 18 rounds and casualty records')
if __name__=='__main__':main()
