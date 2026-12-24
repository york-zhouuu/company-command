"""Isolated, local 0.8B replicas of the intent study."""
import sys, time, json
from importlib.metadata import version
from pathlib import Path
HERE=Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent/'intent'))
import run_intent as old
from run_intent import CASES,RUNS,TITLES,trial,bench,play
RAW=HERE/'raw'
NAMES=dict(t='T-Decision-1 0.8B',one='OneJev 1.6',jeff='Jeff v1.4',valen='Valen Decision 1.5')
def main(key, root):
    RAW.mkdir(exist_ok=True)
    source=old.lock()
    opening=old.old.read(old.RAW/'t4-A0-1.json')
    assert source==opening['meta']['source']
    first=opening['steps'][0]['req']
    print(key,'loading',flush=True)
    if key=='t':
        bench.verify(root,key)
        start=time.perf_counter()
        score,_,backend,close=bench.tdecision(root)
        checks=bench.WEIGHTS['t']
    else:
        from adapters import load
        start=time.perf_counter()
        score,backend,checks,close=load(key,root,first)
    import mlx.core as mx
    assert mx.default_device()==mx.gpu
    ask=trial.play.infer(score)
    load_ms=bench.timer(start)
    warm=[ask(first)[1]['ms'] for _ in range(3)]
    print(key,backend,load_ms,warm,flush=True)
    script={f:bench.digest(HERE/f) for f in ('rollouts.py','约定.md')}
    meta=dict(key=key,model=NAMES[key],source=source,script=script,backend=backend,
              checks=checks,load_ms=load_ms,warm=warm,
              versions={n:version(n) for n in ('torch','transformers','mlx','mlx-lm')})
    with trial.referee() as fire:
        for j,run in enumerate(RUNS):
            for case in CASES[j*5:]+CASES[:j*5]:
                path=RAW/f'{key}-{case}-{run}.json'
                assert not path.exists(),path
                result=play(case,fire,ask,run=='R')
                assert old.lock()==source
                temp=path.with_suffix('.tmp')
                temp.write_text(bench.encode(dict(meta=meta,case=case,run=run,**result))+'\n')
                temp.replace(path)
                ds=result['steps']
                print(key,case,run,result['end'],result['final']['t']/10,len(ds),
                      round(sum(d['ms'] for d in ds)/len(ds),2),
                      ' '.join(d['pick'] for d in ds[:9]),flush=True)
    print('peak MLX bytes',mx.get_peak_memory())
    close()
if __name__=='__main__':
    assert __debug__ and sys.argv[1] in NAMES
    main(sys.argv[1],Path(sys.argv[2]).resolve())
