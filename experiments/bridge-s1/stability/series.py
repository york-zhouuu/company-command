"""One process per checkpoint. No output from previous games enters a request."""
from pathlib import Path
import sys
from importlib.metadata import version
from unittest.mock import patch
from missions import CASES, TITLES, episode, description

HERE=Path(__file__).resolve().parent
sys.path.insert(0,str(HERE.parent/'yard'))
import drive, yard
from drive import trial, bench, old, local, WEIGHTS
RAW=HERE/'raw'
MODELS=dict(t4='T-Decision-1 4B',v2='Strands E2B v2')
RUNS=('1','2','3','R')


def lock():
    files=[HERE/f for f in ('series.py','missions.py','约定.md')]
    return {**drive.signature(),**{str(p.relative_to(HERE.parents[1])):bench.digest(p) for p in files}}


def play(case,fire,ask,reverse):
    if case!='Y0':
        return episode(case,fire,ask,reverse)
    original=yard.menu
    def ordered(view):
        a=original(view)
        return dict(reversed(a.items())) if reverse else a
    with patch.object(yard,'menu',ordered):
        game=yard.run(fire,ask)
    return dict(game,names=yard.NAMES)


def main(key,root):
    source=lock()
    loader=local.backend if key=='t4' else trial.backend
    RAW.mkdir(exist_ok=True)
    print(key,'loading',flush=True)
    with loader(key,root) as (ask,backend,checks),trial.referee() as fire:
        meta=dict(key=key,model=MODELS[key],source=source,backend=backend,checks=checks,
                  repo=WEIGHTS[key]['repo'],revision=WEIGHTS[key]['revision'],
                  versions={n:version(n) for n in ('torch','transformers','mlx','mlx-lm','strands-decider')})
        # Interleave scenarios over repetitions. Reverse menu order alone on the fourth pass.
        for j,run in enumerate(RUNS):
            order=CASES[j*5:]+CASES[:j*5]
            for case in order:
                path=RAW/f'{key}-{case}-{run}.json'
                if path.exists():
                    assert old.read(path)['meta']['source']==source
                    continue
                result=play(case,fire,ask,run=='R')
                assert lock()==source
                temp=path.with_suffix('.tmp')
                temp.write_text(bench.encode(dict(meta=meta,case=case,run=run,**result))+'\n')
                temp.replace(path)
                print(key,case,run,result['end'],result['final']['t']/10,len(result['steps']),
                      ' '.join(d['pick'] for d in result['steps'][:10]),flush=True)


if __name__=='__main__':
    assert __debug__ and sys.argv[1] in MODELS
    main(sys.argv[1],Path(sys.argv[2]).resolve())
