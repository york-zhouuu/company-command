"""Local paired rollout and teacher-forced state comparison. No game writes."""
import argparse
import os
import sys
import tempfile
from contextlib import contextmanager
from importlib.metadata import version
from pathlib import Path
from unittest.mock import patch

ROOT=Path(__file__).resolve().parent
CL=ROOT.parent/'closed-loop'
MEMBER=ROOT.parents[1]/'member-engine'
sys.path.insert(0,str(CL))
import play
from play import old, bench, CASES, KEYS
import engine
from context import addition

RAW=ROOT/'raw'
EXTRA=old.read(ROOT/'extra.json')
MODELS={**play.NAMES,'t2':'T-Decision-1 2B','kev':'Kev 0.8B','zh':'Chinese Decision 0.8B'}
SOURCE={**bench.WEIGHTS,**EXTRA}

REFERENCE=ROOT/'reference'

@contextmanager
def referee():
    with patch.object(engine,'SOURCE',REFERENCE), engine.referee() as fire:
        yield fire

def fingerprint():
    related=[ROOT/f for f in ['context.py','trial.py','protocol.md','extra.json']]
    related += [MEMBER/'models.py',MEMBER/'weights.json']
    related += [CL/'raw'/(k+'.jsonl') for k in KEYS]
    with patch.object(play,'SOURCE',REFERENCE):
        manifest=play.stamp()
    prefix=str(REFERENCE.relative_to(ROOT.parents[2]))+'/'
    base={n.replace(prefix,'game/bridges/'):h for n,h in manifest.items()}
    assert all(old.lines(CL/'raw'/(k+'.jsonl'))[0]['lock']==base for k in KEYS)
    return {**base,**{str(f.relative_to(ROOT.parents[2])):bench.digest(f) for f in related}}

def card(c,first,p):
    original=play_card(c,first,p)
    if original is None:
        return None
    extra=addition(c,p)
    assert len(extra.splitlines())==4
    assert not any(label in extra for label in original['options'].values())
    return dict(original,state=original['state']+'\n\n'+extra)

play_card=play.make_card
def rollout(case,fire,choose,reverse,enhanced):
    # A one-process card adapter. All actions and transitions remain in play.match.
    with patch.object(play,'make_card',card if enhanced else play_card):
        return play.match(case,fire,choose,reverse)

def paired(base,fire,answer):
    # Rerun the baseline actions, asking the new question on each pre-action state.
    # Only the actual baseline action is returned to the simulated world.
    observed=[]
    steps=iter(base['decisions'])
    def at_old_state(req):
        d=next(steps)
        assert req['state'].startswith(d['req']['state']+'\n\n【当前任务】')
        assert bench.encode(req['questions'])==bench.encode(d['req']['questions'])
        choice,details=answer(req)
        idx=list(req['questions']['contact']['criteria']).index(choice)
        observed.append(dict(turn=d['turn'],req=req,pick=d['order'][idx],action=choice,**details))
        return d['action'],{}
    copy=rollout(base['case'],fire,at_old_state,False,True)
    assert copy['log']==base['log'] and len(observed)==len(base['decisions'])
    return observed

def local_heads(k,root):
    # The older adapter imports independent scripts named battle, trial and run.
    # Isolate their import scope, then restore these evaluation modules.
    paths=sys.path[:]
    saved={n:sys.modules.pop(n) for n in ('battle','run','trial') if n in sys.modules}
    sys.path.insert(0,str(MEMBER))
    try:
        import models
        assert Path(models.__file__)==MEMBER/'models.py'
    finally:
        sys.modules.update(saved)
        sys.path[:]=paths
    fn=models.kev(root) if k=='kev' else models.letter('zh',root)
    def score(req):
        q=req['questions']['contact']
        labels=list(q['criteria'])
        opts={chr(65+j):label for j,label in enumerate(labels)}
        values,n=fn(req['state'],q['instructions'],opts)
        return labels[values.index(max(values))],dict(zip(labels,values,strict=True)),n
    return score,('MLX Kev LoRA + pointer' if k=='kev' else 'MLX Chinese Decision letter head'),lambda:None

@contextmanager
def backend(k,root):
    tests=[]
    with tempfile.TemporaryDirectory() as tmp:
        os.environ['HF_HUB_CACHE']=tmp
        if k=='v1':
            snap=Path(tmp)/'models--Qwen--Qwen3.5-2B-Base'/'snapshots'/bench.WEIGHTS['q']['revision']
            snap.parent.mkdir(parents=True)
            snap.symlink_to(root/'q',target_is_directory=True)
        if k in KEYS:
            bench.verify(root,k)
            fn,_,name,close=bench.tdecision(root) if k=='t' else bench.strands(root,k)
            assert old.lines(CL/'raw'/(k+'.jsonl'))[0]['backend']==name
        elif k=='t2':
            assert EXTRA[k]['sha256']['src/tdecision_adapter.py']==bench.WEIGHTS['t']['sha256']['src/tdecision_adapter.py']
            # Same verified upstream adapter and official label profile as the smaller size.
            (Path(tmp)/'t').symlink_to(root/'t2',target_is_directory=True)
            with patch.dict(bench.WEIGHTS,{'t':EXTRA[k]}):
                bench.verify(Path(tmp),'t')
                fn,validate,name,close=bench.tdecision(Path(tmp))
                tests=validate()
        else:
            fn,name,close=local_heads(k,root)
        try:
            for _ in range(3):
                fn(bench.neutral())
            yield play.infer(fn),name,tests
        finally:
            close()

def evaluate(k,root):
    lock=fingerprint()
    with backend(k,root) as (answer,backend_name,tests), referee() as fire:
        print(k,backend_name,'ready',flush=True)
        manifest=dict(key=k,repo=SOURCE[k]['repo'],revision=SOURCE[k]['revision'],lock=lock,
                      backend=backend_name,checks=tests,
                      versions={name:version(name) for name in ('mlx','mlx-lm','torch','strands-decider','transformers','tokenizers')})
        rows=[]
        for case in CASES:
            data=dict(case=case)
            for reverse,plain,expanded in ((False,'base','task'),(True,'base_rev','task_rev')):
                for key in (plain,expanded):
                    r=rollout(case,fire,answer,reverse,key==expanded)
                    data[key]=r
                print(k,case,plain,*['+' if data[key]['success'] else '-' for key in (plain,expanded)],
                      ' '.join(d['pick'] for d in data[expanded]['decisions']),flush=True)
            data['paired']=paired(data['base'],fire,answer)
            rows.append(data)
        assert fingerprint()==lock
        RAW.mkdir(exist_ok=True)
        path=RAW/(k+'.jsonl')
        temp=path.with_suffix('.tmp')
        temp.write_text(''.join(bench.encode(row)+'\n' for row in [manifest]+rows))
        temp.replace(path)

if __name__=='__main__':
    parser=argparse.ArgumentParser()
    parser.add_argument('key',choices=MODELS)
    parser.add_argument('cache',type=Path)
    args=parser.parse_args()
    evaluate(args.key,args.cache.resolve())
