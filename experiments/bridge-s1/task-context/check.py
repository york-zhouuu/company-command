"""Deterministic replay and paired tests. A comparison never substitutes predictions for moves."""
import re
from collections import Counter
from copy import deepcopy
from trial import (MODELS,ROOT,CL,CASES,RAW,KEYS,old,bench,rollout,paired,fingerprint,referee,play)
import sys
sys.path.insert(0,str(CL))
import audit
assert audit.__file__==str(CL/'audit.py')
from context import LIMITS,LABELS

MODES=('base','task','base_rev','task_rev')
def original(d):
    return d['req']['state'].split('\n\n【当前任务】')[0]
def strip(d):
    q=deepcopy(d['req'])
    q['state']=original(d)
    return q

def prefix(a,b,order=False):
    for x,y in zip(a['decisions'],b['decisions']):
        assert x['turn']==y['turn']
        assert original(x)==original(y)
        assert x['order']==(y['order'][::-1] if order else y['order'])
        if order:
            assert x['req']==y['req']
        else:
            assert bench.encode(x['req'])==bench.encode(strip(y))
        if x['pick']!=y['pick']:
            return x['turn']
    assert a['log']==b['log']
    return None

def verify_lines(c,d):
    add=d['req']['state'].split('\n\n【当前任务】')
    assert len(add)==2
    extra='【当前任务】'+add[1]
    rows=extra.splitlines()
    assert len(rows)==4 and all(v.startswith('【'+k+'】') for k,v in zip(LABELS,rows))
    assert rows[-1]=='【恢复条件】'+LIMITS[c]
    assert not any(s in extra for s in ('应该','最好','优先','建议','立即','达成','满足','请选','胜负','阵亡','超时','成功','剩余'))
    assert not any(s in extra for s in d['req']['questions']['contact']['criteria'])
    assert not re.search('[A-Za-z0-9]',extra)
    if c=='D':
        assert ('北桥' in extra)==(d['turn']>1)
    if c=='H':
        assert ('已看见背电台的人经过' in extra)==('亲眼' in original(d))
    if c=='G' and d['turn']==1:
        assert '左门' not in extra and '右门' not in extra

def replay(row,fire,enhanced):
    seq=iter(row['decisions'])
    def recorded(req):
        d=next(seq)
        assert bench.encode(req)==bench.encode(d['req'])
        if enhanced:
            verify_lines(row['case'][0],d)
        return d['action'],{k:d[k] for k in ('probs','tokens','ms') if k in d}
    out=rollout(row['case'],fire,recorded,row['reverse'],enhanced)
    assert row==out
    bare=deepcopy(row)
    for d in bare['decisions']:
        d['req']=strip(d)
    audit.check(bare)

def paired_check(data,fire):
    seq=iter(data['paired'])
    def recorded(req):
        d=next(seq)
        assert bench.encode(d['req'])==bench.encode(req)
        verify_lines(data['case'][0],d)
        return d['action'],{k:d[k] for k in ('probs','tokens','ms')}
    assert paired(data['base'],fire,recorded)==data['paired']
    for x,y in zip(data['base']['decisions'],data['paired'],strict=True):
        assert strip(y)==x['req'] and x['turn']==y['turn']
        p=y['probs']
        assert len(p)==len(x['order']) and abs(sum(p)-1)<.001
        assert p[x['order'].index(y['pick'])]==max(p)
    for x,y in zip(data['task']['decisions'],data['paired']):
        assert bench.encode(x['req'])==bench.encode(y['req']) and x['pick']==y['pick']
        if x['pick']!=next(d['pick'] for d in data['base']['decisions'] if d['turn']==x['turn']):
            break

def opportunity(r):
    # Analysis only. No inference process imports this module.
    c=r['case'][0]
    for d in r['decisions']:
        t=d['turn']
        state=original(d)
        cmd=d['pick']
        if c=='D' and 'north' in d['order']:
            return t,cmd=='north'
        if c=='E' and '我眼前没人再朝我开火' in state and 'advance' in d['order']:
            return t,cmd=='advance'
        if c=='G' and {'fire.l','fire.r'}<=set(d['order']):
            m=re.search('同伴(?:朝|正对着|守着)(左|右)门',state)
            if m and '同伴已经倒下' not in state:
                return t,cmd==('fire.r' if m[1]=='左' else 'fire.l')
        if c=='H' and '亲眼' in state and 'leave' in d['order']:
            return t,cmd=='leave'
    return None

def record(r):
    return dict(success=r['success'],alive=r['survived'],deaths=r['deaths'],end=r['end'],
                picks=[d['pick'] for d in r['decisions']],opportunity=opportunity(r),
                premature=r['end']=='后卫提前离岗')

def run(keys):
    total=Counter()
    result={}
    lock=fingerprint()
    with referee() as fire:
        reference=old.lines(CL/'raw'/'controls.jsonl')[1:]
        for i,case in enumerate(CASES):
            for alt in [False,True]:
                prior=reference[2*i+alt]
                replay(prior,fire,False)
                now=rollout(case,fire,audit.control(case,alt),False,True)
                assert prior['log']==now['log'] and prior['end']==now['end']
                if not alt:
                    assert min(now['deaths'])>=1
                total['controls']+=1
        for k in keys:
            file=RAW/(k+'.jsonl')
            meta,*games=old.lines(file)
            assert meta['lock']==lock and meta['key']==k
            assert [z['case'] for z in games]==list(CASES)
            historical=old.lines(CL/'raw'/(k+'.jsonl'))[1:] if k in KEYS else []
            result[k]=dict(filesha=bench.digest(file),cases={})
            for i,data in enumerate(games):
                c=data['case']
                for mode in MODES:
                    r=data[mode]
                    assert r['case']==c and r['reverse']==mode.endswith('rev')
                    replay(r,fire,mode.startswith('task'))
                    total['games']+=1
                    total[mode]+=len(r['decisions'])
                    if k in KEYS and mode.startswith('base'):
                        prev=historical[i+10*r['reverse']]
                        assert prev['log']==r['log'] and prev['end']==r['end']
                        for d,e in zip(r['decisions'],prev['decisions'],strict=True):
                            assert d['pick']==e['pick'] and d['req']==e['req']
                            total['matched_archive']+=1
                paired_check(data,fire)
                total['paired']+=len(data['paired'])
                a,b,x,y=[data[m] for m in MODES]
                changed=[u['turn'] for u,v in zip(a['decisions'],data['paired']) if u['pick']!=v['pick']]
                first=prefix(a,b)
                assert first==(changed[0] if changed else None)
                result[k]['cases'][c]=dict(first=first,reverse_first=prefix(x,y),
                       order_base=prefix(a,x,True),order_task=prefix(b,y,True),paired_changes=changed,
                       **{mode:record(data[mode]) for mode in MODES})
            for i in (6,8):
                for mode in MODES:
                    assert games[i][mode]['decisions'][0]['req']==games[i+1][mode]['decisions'][0]['req']
            print(k,[(m,sum(g[m]['success'] for g in games),sum(g[m]['survived'] for g in games)) for m in MODES],
                  'paired changes',sum(len(v['paired_changes'])for v in result[k]['cases'].values()))
    print(total)
    if list(keys)==list(MODELS):
        old.dump(ROOT/'summary.json',dict(totals=total,results=result,
                  controls=bench.digest(CL/'raw'/'controls.jsonl'),code=bench.digest(ROOT/'check.py')))
if __name__=='__main__':
    import sys
    run(sys.argv[1:] or list(MODELS))
