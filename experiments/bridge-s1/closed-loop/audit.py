"""Replay every stored choice against Godot and check branch and visibility invariants."""
from memory import augment, CASES_M
from play import *
from scenes import HOSTILE, LIMIT
from collections import Counter

def control(case,alt):
    # Only consult the displayed options and personal text. Change one decision,
    # then use the same conditional policy for all later steps.
    c=case[0]
    n=0
    def pick(req):
        nonlocal n
        n+=1
        opts=list(req['questions']['contact']['criteria'])
        at=0
        if c=='A' and n==2:
            at=-1 if alt else 0
        if c in 'BCE' and n==1:
            at={'B':(0,2),'C':(0,1),'E':(1,0)}[c][alt]
        if c=='D':
            if n==1:
                at=1
            if n==2 and alt:
                at=1
        if c=='F':
            at=-1
            if n==3 and not alt:
                at=next(i for i,s in enumerate(opts) if '一起' in s)
        if c=='G':
            if n==1:
                at=2
            elif n==2:
                at=0 if alt else 1
            else:
                at=next((i for i,s in enumerate(opts) if '右门' in s and '左门' not in s),0)
        if c=='H':
            if n==1:
                at=2 if alt else 1
            else:
                state=req['state']
                term=('深处' if '亲眼' in state else '继续留在') if '退到了巷口' in state else '街对面'
                at=next((i for i,s in enumerate(opts) if term in s),0)
        return opts[at],{}
    return pick

def check(r):
    c=r['case'][0]
    enemy=set(HOSTILE[c])
    hp={i:2 for i in r['names']}
    decisions={d['turn']:d for d in r['decisions']}
    assert r['log'][-1]['turn']<=LIMIT[c] and len(decisions)==len(r['decisions'])
    for s in r['log']:
        d=decisions.get(s['turn'])
        if d:
            assert hp['me'] and d['pick']==s['order']
            q=d['req']['questions']['contact']
            options=list(q['criteria'])
            assert len(options)>=2 and len(options)==len(set(d['order']))
            assert d['action']==options[d['order'].index(d['pick'])]
            assert all(not k.startswith('fire.') or hp[k[5:]] for k in d['order'])
            assert not any(w in d['req']['state'] for w in ['阵亡','射杀','命中值','坐标','剩余时间'])
            if d['turn']==1:
                card=OPEN[c]
                assert d['req']==old.request(card,list(card['options'])[::-1 if r['reverse'] else 1])
            if 'probs' in d:
                scores=d['probs']
                assert max(scores)==scores[d['order'].index(d['pick'])]
                assert len(scores)==len(options) and abs(sum(scores)-1)<.001
                assert d['ms']>0 and d['tokens']>0
            if c=='D' and d['turn']>1:
                assert 'south' not in d['order'] and 'north' in d['order']
            if c=='H' and '亲眼' in d['req']['state']:
                assert r['confirmed'] and r['first_pass']<d['turn']
            if c=='F' and 'send.down' in d['order']:
                assert hp['l']==0
        else:
            assert s['order'] in ('auto','approach')
        for e in s['events']:
            for shot in e['shots']:
                assert hp[shot['by']] and hp[shot['to']]
                assert (shot['by'] in enemy)!=(shot['to'] in enemy)
            assert Counter((x['by'],x['to']) for x in e['shots'])==Counter(
                (who,v['id']) for v in e['losses'] for who in v['by'])
            for loss in e['losses']:
                i=loss['id']
                hp[i]=max(0,hp[i]-len(loss['by']))
                assert hp[i]==loss['hp']
        assert hp=={i:u['hp'] for i,u in s['after'].items()}
        if c=='H' and s['turn'] and s['post']=='mouth' and s['turn']<r['log'][-1]['turn']:
            assert 'mouth' not in decisions[s['turn']+1]['order']
    assert r['deaths']==[sum(not h and (i in enemy)==side for i,h in hp.items()) for side in (False,True)]

def replay(r,resolve,extra=False):
    turns=iter(r['decisions'])
    def recorded(req):
        d=next(turns)
        assert bench.encode(d['req'])==bench.encode(req),(r['case'],d['turn'])
        return d['action'],{k:d[k] for k in ('ms','probs','tokens') if k in d}
    rebuilt=match(r['case'],resolve,augment(recorded) if extra else recorded,r['reverse'])
    assert r==rebuilt
    check(r)

def diff(a,b):
    # Stop at the first same-state selection difference.
    for x,y in zip(a['decisions'],b['decisions']):
        assert x['turn']==y['turn'] and x['req']==y['req']
        assert x['order']==y['order'][::-1]
        if x['pick']!=y['pick']:
            return x['turn']
    assert len(a['decisions'])==len(b['decisions']) and a['log']==b['log']
    return None

def audit():
    counts=Counter()
    ref=[]
    summary={}
    with referee() as resolve:
        for case in CASES:
            x,y=[match(case,resolve,control(case,alt)) for alt in (False,True)]
            for r in (x,y):
                replay(r,resolve)
            pair=[(a,b) for a,b in zip(x['decisions'],y['decisions']) if a['pick']!=b['pick']]
            a,b=pair[0]
            assert a['req']==b['req'] and x['initial']==y['initial']
            assert min(x['deaths'])>=1
            assert x['log']!=y['log']
            print(case,a['turn'],x['end'],x['deaths'],y['end'],y['deaths'])
            ref.extend([x,y])
        for key in KEYS:
            meta,*rows=old.lines(RAW/(key+'.jsonl'))
            assert meta['lock']==stamp()
            assert [(r['reverse'],r['case']) for r in rows]==[(v,k) for v in [False,True] for k in CASES]
            previous={r['id']:r['action'] for r in old.lines(old.OUT/(key+'.jsonl'))[1:] if r['phase']=='main'}
            info=summary[key]={}
            for r in rows:
                replay(r,resolve)
                counts['reverse' if r['reverse'] else 'main']+=len(r['decisions'])
                if not r['reverse']:
                    assert r['decisions'][0]['action']==previous[r['case'][0]+'1']
            for i,case in enumerate(CASES):
                x,y=rows[i],rows[i+10]
                info[case]=dict(first_diff=diff(x,y),main=len(x['decisions']),reverse=len(y['decisions']))
            more,*mem=old.lines(RAW/(key+'-memory.jsonl'))
            assert more['lock']==stamp() and more['addon']==bench.digest(HERE/'memory.py')
            assert [(r['reverse'],r['case']) for r in mem]==[(v,k) for v in [False,True] for k in CASES_M]
            for r in mem:
                replay(r,resolve,True)
                counts['memory']+=len(r['decisions'])
                base=next(x for x in rows if (r['case'],r['reverse'])==(x['case'],x['reverse']))
                for d,e in zip(r['decisions'],base['decisions']):
                    if d['req']!=e['req']:
                        assert d['req']['state'].startswith(e['req']['state']+'\n\n我已经连续')
                        break
                    assert d['pick']==e['pick']
            print(key,[(c,i['first_diff']) for c,i in info.items() if i['first_diff']])
    save('controls',dict(lock=stamp(),audit=bench.digest(HERE/'audit.py')),ref)
    old.dump(HERE/'audit.json',dict(decisions=counts,models=summary,files={f.name:bench.digest(f) for f in sorted(RAW.glob('*.jsonl'))}))
    print(counts)

if __name__=='__main__':
    audit()
