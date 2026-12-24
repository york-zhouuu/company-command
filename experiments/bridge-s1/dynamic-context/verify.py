"""Verify the complete trajectories, then compute metrics outside the decision process."""
from collections import Counter
from copy import deepcopy
from statistics import median
import sys
from experiment import (BASE, RAW, HERE, CASES, MODELS, VERSIONS, trial, referee, previous,
                        lock, game, probe, old, bench, play)
from gates import Organizer
from context import LABELS
from check import audit, original, strip, verify_lines, opportunity

def recorded(seq):
    it=iter(seq)
    def choose(req):
        d=next(it)
        assert bench.encode(d['req'])==bench.encode(req)
        idx=list(req['questions']['contact']['criteria']).index(d['action'])
        probs=d['probs']
        assert len(probs)==len(req['questions']['contact']['criteria'])
        assert max(probs)==probs[idx] and abs(sum(probs)-1)<.001
        assert d['tokens']>0 and d['ms']>=0
        return d['action'],{k:d[k] for k in ['ms','tokens','probs']}
    return choose

def replay(r,mode,fire):
    exact=game(mode,r['case'],fire,recorded(r['decisions']),r['reverse'])
    assert r==exact
    check_battle(r)

def check_battle(r):
    temp=deepcopy(r)
    for d in temp['decisions']:
        d['req']=strip(d)
    audit.check(temp)

def match_states(data,fire):
    r=data['dynamic']
    for mode in ('two','four'):
        ds=data['fixed'][mode]
        assert probe(r,mode,fire,recorded(ds))==ds
    for i,d in enumerate(r['decisions']):
        q=data['fixed']['two'][i]
        t=data['fixed']['four'][i]
        full=t['req']['state'].split('\n\n【当前任务】')
        assert len(full)==2
        parts=('【当前任务】'+full[1]).splitlines()
        assert q['req']['state']==full[0]+'\n\n'+'\n'.join(parts[:2])
        verify_lines(r['case'][0],t)
        info=d['gate']
        include=[True,True,bool(info['why']),bool(info['when'])]
        assert info['included']==[k for k,b in zip(LABELS,include) if b]
        assert d['req']['state']==full[0]+'\n\n'+'\n'.join(v for v,b in zip(parts,include) if b)
        if d['turn']==1:
            assert d['req']==q['req']
        for other in (q,t):
            if other['req']==d['req']:
                assert other['pick']==d['pick'],(r['case'],d['turn'])
        if '【' in original(d):
            raise AssertionError('base text changed')

def divergence(x,y,order=False):
    for a,b in zip(x['decisions'],y['decisions']):
        assert a['turn']==b['turn'] and strip(a)==strip(b)
        assert a['order']==(b['order'][::-1] if order else b['order'])
        if order:
            assert a['req']==b['req']
        if 'probs' in a and a['req']==b['req'] and a['order']==b['order']:
            assert a['pick']==b['pick']
        if a['pick']!=b['pick']:
            return a['turn']
    assert x['log']==y['log']
    return None

def sensitivity():
    # Change a hidden branch first, then visible facts. Even the latter must
    # not switch header presence based on which side or passage is observed.
    from cards import view
    from battle import Battle
    from scenes import FIRST
    with referee() as fire:
        for left,right in [('GL','GR'),('HP','HW')]:
            for initial in FIRST[left[0]]:
                a,b=Battle(left,fire),Battle(right,fire)
                def parts(world):
                    p=view(world)
                    given,trace=Organizer().make(world.c,p)
                    card=trial.play_card(world.c,play.OPEN[world.c],p)
                    return given,trace,card
                assert parts(a)==parts(b)
                a.advance(initial)
                b.advance(initial)
                u,v=parts(a),parts(b)
                assert u[1]==v[1]
                if left=='HP' and initial=='fire.r':
                    assert u==v and a.route!=b.route
                if left=='GL' and initial=='watch':
                    assert u[0]!=v[0] and u[2]['options']==v[2]['options']
                if left=='HP' and initial in ('mouth','watch'):
                    assert u[0]!=v[0] and u[2]['options']==v[2]['options']

def rule_runs(fire):
    originals=old.lines(trial.CL/'raw'/'controls.jsonl')[1:]
    runs=[]
    for i,c in enumerate(CASES):
        for alt in (False,True):
            r=game('dynamic',c,fire,audit.control(c,alt),False)
            assert r['log']==originals[2*i+alt]['log']
            check_battle(r)
            if not alt:
                assert min(r['deaths'])>=1
            runs.append(r)
        assert divergence(*runs[-2:]) is not None
    return runs

def stats(games):
    ds=[d for g in games for d in g['decisions']]
    action={}
    for c in 'DEGH':
        opp=[opportunity(g) for g in games if g['case'][0]==c]
        action[c]=[sum(bool(v and v[1]) for v in opp),sum(v is not None for v in opp)]
    return dict(completed=sum(r['success'] for r in games),alive=sum(r['survived'] for r in games),
        casualties=[sum(r['deaths'][j] for r in games)for j in range(2)],
        early=sum(r['end']=='后卫提前离岗' for r in games),actions=action,
        calls=len(ds),ms=round(median(d['ms'] for d in ds),2),tokens=median(d['tokens']for d in ds),
        ties=sum(d['probs'].count(max(d['probs']))>1 for d in ds))

def summarize(rows):
    summary={}
    for label,side in [('main',False),('reverse',True)]:
        block=[z for z in rows if z['reverse']==side]
        v={m:stats([r[m] for r in block])for m in VERSIONS}
        ds=[d for r in block for d in r['dynamic']['decisions']]
        v['fields']=dict(Counter(''.join(['I' if d['gate']['why'] else '-','R' if d['gate']['when'] else '-']) for d in ds))
        for m in ('two','four'):
            compare=[]
            for z in block:
                r=z['dynamic']
                compare.extend(zip(r['decisions'],z['fixed'][m],strict=True))
            v[m]['comparison']=dict(changed=sum(x['pick']!=y['pick']for x,y in compare),
                distinct=sum(x['req']!=y['req']for x,y in compare),
                gained=sum(z['dynamic']['success'] and not z[m]['success'] for z in block),
                lost=sum(z[m]['success'] and not z['dynamic']['success']for z in block))
        summary[label]=v
    summary['order_changes']={m:sum(divergence(a[m],b[m],True) is not None
        for a,b in zip(rows[:len(rows)//2],rows[len(rows)//2:]))for m in VERSIONS}
    return summary

def main(keys):
    sensitivity()
    frozen=lock()
    counts=Counter()
    models={}
    with referee() as fire:
        rules=rule_runs(fire)
        for k in keys:
            meta,*rows=old.lines(RAW/(k+'.jsonl'))
            prior,sha,history=previous(k)
            assert meta['archive']==sha and meta['lock']==frozen
            assert all(meta[n]==prior[n] for n in ['repo','revision','backend','versions'])
            assert [(z['case'],z['reverse'])for z in rows]==[(c,x)for x in (False,True)for c in CASES]
            for z in rows:
                case,rev=z['case'],z['reverse']
                for m in VERSIONS:
                    r=z[m]
                    assert r['case']==case and r['reverse']==rev
                    replay(r,m,fire)
                    counts['games']+=1
                    counts[m]+=len(r['decisions'])
                    if m!='dynamic':
                        h=history[case,rev][m]
                        assert r['log']==h['log'] and r['end']==h['end'],(k,case,m,rev)
                        for d,e in zip(r['decisions'],h['decisions'],strict=True):
                            assert d['pick']==e['pick'] and d['req']==e['req']
                            counts['archive']+=1
                        first=divergence(r,z['dynamic'])
                        diff=next((d['turn'] for d,t in zip(z['dynamic']['decisions'],z['fixed'][m]) if d['pick']!=t['pick']),None)
                        assert first==diff
                match_states(z,fire)
                counts['fixed']+=len(z['dynamic']['decisions'])*2
            models[k]=summarize(rows)
            models[k]['sha']=bench.digest(RAW/(k+'.jsonl'))
            print(k,[[models[k][s][m]['completed'] for m in VERSIONS] for s in ('main','reverse')],models[k]['main']['fields'])
    print(counts)
    if list(keys)==list(MODELS):
        old.dump(HERE/'controls.json',rules)
        old.dump(HERE/'summary.json',dict(counts=counts,models=models,controls=bench.digest(HERE/'controls.json'),
                   verifier=bench.digest(HERE/'verify.py')))

if __name__=='__main__':
    main(sys.argv[1:] or list(MODELS))
