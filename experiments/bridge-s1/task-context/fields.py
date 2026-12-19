"""Exploratory, post-run ablation. Fixed personal states only, no rollout scores."""
from trial import *
from copy import deepcopy

CASES_F=(('v1','E',3),('v2','HP',2),('v2','HW',2))
def run(root,key):
    records=[]
    if key in ('v1','v2'):
        meta,*games=old.lines(RAW/(key+'.jsonl'))
        assert fingerprint()==meta['lock']
        with backend(key,root) as (answer,_,_):
            for k,c,t in CASES_F:
                if key!=k:
                    continue
                g=next(z for z in games if z['case']==c)
                base=g['base']['decisions'][t-1]
                extra=g['task']['decisions'][t-1]
                assert g['paired'][t-1]['req']==extra['req']
                assert base['req']['questions']==extra['req']['questions']
                suffix=extra['req']['state'].removeprefix(base['req']['state']+'\n\n')
                four=suffix.splitlines()
                assert len(four)==4
                spec=dict(key=k,case=c,turn=t,original=base['req'],fields=four,order=base['order'],runs=[])
                for reverse in (False,True):
                    for mask in range(16):
                        req=deepcopy(base['req'])
                        q=req['questions']['contact']
                        order=base['order'][::(-1 if reverse else 1)]
                        if reverse:
                            q['criteria']=dict(reversed(list(q['criteria'].items())))
                        if mask:
                            req['state']+='\n\n'+'\n'.join(s for i,s in enumerate(four) if mask & (1<<i))
                        selected,details=answer(req)
                        code=order[list(q['criteria']).index(selected)]
                        if not reverse and mask in (0,15):
                            orig=extra if mask else base
                            assert req==orig['req']
                            print(k,c,mask,orig['pick'],orig['probs'],code,details['probs'],flush=True)
                            if code!=orig['pick']:
                                print("different fixed-state choice",k,c,mask,flush=True)
                        spec['runs'].append(dict(mask=mask,reverse=reverse,code=code,action=selected,**details))
                records.append(spec)
                print(k,c,[(r['mask'],r['code']) for r in spec['runs']],flush=True)
    old.dump(ROOT/('fields-'+key+'.json'),dict(source=bench.digest(RAW/(key+'.jsonl')),items=records))
if __name__=='__main__':
    run(Path(sys.argv[1]).resolve(),sys.argv[2])
