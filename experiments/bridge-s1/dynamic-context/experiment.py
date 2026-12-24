"""Reproduce both controls, then compare them to the live gated episode."""
import sys
from pathlib import Path
from unittest.mock import patch
from importlib.metadata import version

HERE=Path(__file__).resolve().parent
BASE=HERE.parent/'task-context'
sys.path.insert(0,str(BASE))
import trial, short
from trial import old, bench, play, CASES, MODELS, referee
from gates import Organizer

RAW=HERE/'raw'
VERSIONS=('two','four','dynamic')
def lock():
    inputs=[HERE/p for p in ('protocol.md','gates.py','experiment.py')]
    inputs+=[BASE/p for p in ('short.py','check.py')]
    inputs+=[trial.CL/'audit.py',trial.CL/'raw'/'controls.jsonl']
    sign=trial.fingerprint()
    return {**sign,**{str(f.relative_to(HERE.parents[2])):bench.digest(f) for f in inputs}}

def previous(key):
    a=BASE/'raw'/(key+'.jsonl')
    b=BASE/'short'/(key+'.json')
    meta,*games=old.lines(a)
    compact=old.read(b)
    assert meta['lock']==trial.fingerprint()
    assert compact['source']==bench.digest(a) and compact['script']==bench.digest(BASE/'short.py')
    assert [row['case'] for row in games]==list(CASES)
    assert [(r['reverse'],r['case']) for r in compact['games']]==[(r,c) for r in (False,True) for c in CASES]
    return (meta,dict(four=bench.digest(a),two=bench.digest(b)),
        {(c,r):{'two':compact['games'][i+len(CASES)*r],'four':games[i]['task_rev' if r else 'task']}
        for i,c in enumerate(CASES) for r in (False,True)})

def run_dynamic(case,fire,choose,reverse):
    organizer=Organizer()
    decisions=[]
    def make(c,first,p):
        plain=trial.play_card(c,first,p)
        if plain is None:
            return None
        text,trace=organizer.make(c,p)
        decisions.append(trace)
        return dict(plain,state=plain['state']+'\n\n'+text)
    with patch.object(play,'make_card',make):
        row=play.match(case,fire,choose,reverse)
    for d,trace in zip(row['decisions'],decisions,strict=True):
        d['gate']=trace
    return row

def game(mode,case,fire,choose,reverse):
    if mode=='two':
        return short.simulate(case,fire,choose,reverse)
    if mode=='four':
        return trial.rollout(case,fire,choose,reverse,True)
    assert mode=='dynamic'
    return run_dynamic(case,fire,choose,reverse)

def probe(dynamic,mode,fire,ask):
    # Inputs rebuilt on the dynamic path. Only the original action advances play.
    assert mode in ('two','four')
    seq=iter(dynamic['decisions'])
    out=[]
    def question(req):
        d=next(seq)
        assert bench.encode(req['questions'])==bench.encode(d['req']['questions'])
        assert req['state'].split('【当前任务】')[0]==d['req']['state'].split('【当前任务】')[0]
        label,info=ask(req)
        ix=list(req['questions']['contact']['criteria']).index(label)
        out.append(dict(turn=d['turn'],pick=d['order'][ix],action=label,req=req,**info))
        return d['action'],{}
    ref=game(mode,dynamic['case'],fire,question,dynamic['reverse'])
    assert ref['log']==dynamic['log'] and len(out)==len(dynamic['decisions'])
    return out

def evaluate(key,cache):
    frozen=lock()
    prior,sha,_=previous(key)
    with trial.backend(key,cache) as (ask,backend,tests),referee() as fire:
        assert backend==prior['backend']
        meta=dict(model=key,repo=prior['repo'],revision=prior['revision'],backend=backend,
            lock=frozen,archive=sha,checks=tests,versions={n:version(n) for n in prior['versions']})
        rows=[]
        print(key,'ready',flush=True)
        for reverse in (False,True):
            for i,case in enumerate(CASES):
                item=dict(case=case,reverse=reverse)
                # Rotate version order to spread warm-cache and load effects.
                start=(i+int(reverse))%3
                for m in VERSIONS[start:]+VERSIONS[:start]:
                    item[m]=game(m,case,fire,ask,reverse)
                item['fixed']={m:probe(item['dynamic'],m,fire,ask) for m in VERSIONS[:2]}
                rows.append(item)
                print(key,'rev' if reverse else 'main',case,
                      *[int(item[m]['success']) for m in VERSIONS],
                      ' '.join(d['pick'] for d in item['dynamic']['decisions']),flush=True)
        assert lock()==frozen
        RAW.mkdir(exist_ok=True)
        dest=RAW/(key+'.jsonl')
        temp=dest.with_suffix('.tmp')
        temp.write_text(''.join(bench.encode(x)+'\n' for x in [meta]+rows))
        temp.replace(dest)
if __name__=='__main__':
    evaluate(sys.argv[1],Path(sys.argv[2]).resolve())
