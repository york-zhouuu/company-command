"""One local combatant, one episode. Only the text request reaches the adapter."""
from importlib.metadata import version
from pathlib import Path
import sys
import yard
HERE=Path(__file__).resolve().parent
BASE=HERE.parent
sys.path.insert(0,str(BASE/'scale-up'))
import evaluate as local
from evaluate import old, bench, trial, WEIGHTS

RAW=HERE/'raw'
NAMES={**trial.MODELS, **local.MODELS}


def signature():
    sources = [HERE/x for x in ['yard.py','drive.py','约定.md']]
    sources += [BASE/x for x in ['bench.py','weights.json','scale-up/evaluate.py','scale-up/weights.json',
        'task-context/trial.py','task-context/extra.json','task-context/reference/engagement.gd',
        'task-context/reference/field.gd','closed-loop/engine.py','closed-loop/play.py','closed-loop/exchange.gd']]
    sources += [trial.MEMBER/n for n in ('models.py','weights.json')]
    return {str(p.relative_to(BASE.parent)):bench.digest(p) for p in sources}


def drive(key, root):
    source = signature()
    w = WEIGHTS[key]
    load = local.backend if key in local.EXTRA else trial.backend
    print('loading',key,w['repo'],flush=True)
    with load(key,root) as (ask,backend,checks),trial.referee() as fire:
        meta = dict(model=key, name=NAMES[key], repo=w['repo'], revision=w['revision'], source=source,
                    backend=backend, adapter_checks=checks,
                    versions={n:version(n) for n in ('mlx','mlx-lm','torch','strands-decider','transformers','tokenizers')})
        report=yard.run(fire,ask)
    assert signature()==source
    RAW.mkdir(exist_ok=True)
    path = RAW/(key+'.json')
    temp=path.with_suffix('.tmp')
    old.dump(temp,dict(meta=meta,**report))
    temp.replace(path)
    print(key, report['end'],len(report['steps']),report['final'],
          ' '.join(r['pick'] for r in report['steps']),flush=True)


if __name__=='__main__':
    key, cache = sys.argv[1:]
    assert __debug__ and key in NAMES
    drive(key,Path(cache).resolve())
