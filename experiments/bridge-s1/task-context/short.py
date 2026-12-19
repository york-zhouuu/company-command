"""Exploratory two-field condition after the primary run. Separate from the original table."""
from trial import *
from check import strip, prefix, audit

def two(c,first,p):
    expanded=card(c,first,p)
    if expanded is None:
        return None
    full=expanded['state']
    return dict(expanded,state=full.rsplit('\n',2)[0])

def simulate(case,fire,choose,reverse):
    with patch.object(play,'make_card',two):
        return play.match(case,fire,choose,reverse)

def test(k,root):
    meta,*rows=old.lines(RAW/(k+'.jsonl'))
    assert meta['lock']==fingerprint()
    with backend(k,root) as (answer,_,_),referee() as fire:
        data=[]
        for reverse in (False,True):
            for row in rows:
                game=simulate(row['case'],fire,answer,reverse)
                data.append(game)
    out=ROOT/'short'
    out.mkdir(exist_ok=True)
    old.dump(out/(k+'.json'),dict(script=bench.digest(ROOT/'short.py'),source=bench.digest(RAW/(k+'.jsonl')),games=data))
    print(k,[sum(g['success']for g in data if g['reverse']==r)for r in (False,True)],flush=True)

def validate():
    from copy import deepcopy
    with referee() as fire:
        for k in MODELS:
            result=old.read(ROOT/'short'/(k+'.json'))
            assert result['script']==bench.digest(ROOT/'short.py') and result['source']==bench.digest(RAW/(k+'.jsonl'))
            games=result['games']
            assert [(g['reverse'],g['case']) for g in games]==[(r,c) for r in [False,True] for c in CASES]
            _,*paired_rows=old.lines(RAW/(k+'.jsonl'))
            for i,g in enumerate(games):
                seq=iter(g['decisions'])
                def readback(req):
                    d=next(seq)
                    assert bench.encode(d['req'])==bench.encode(req)
                    assert '【任务进度】' in req['state'] and '【中断原因】' not in req['state']
                    return d['action'],{k:d[k] for k in ('ms','tokens','probs')}
                assert g==simulate(g['case'],fire,readback,g['reverse'])
                bare=deepcopy(g)
                for d in bare['decisions']:
                    d['req']=strip(d)
                audit.check(bare)
                prefix(paired_rows[i%10]['base_rev' if g['reverse'] else 'base'],g)
            print(k,[(sum(g['survived'] for g in games if g['reverse']==r),[g['case']for g in games if g['success'] and g['reverse']==r]) for r in (False,True)])
if __name__=='__main__':
    if len(sys.argv)==1:
        validate()
    else:
        test(sys.argv[1],Path(sys.argv[2]).resolve())
