"""9B BF16 against archived 4B BF16 using the original MLX scorer and game loop."""
from importlib.metadata import version
import subprocess
import sys
import tempfile
import time
from pathlib import Path
from unittest.mock import patch

from run_sizes import HERE, RAW, run, trial, bench, old, CASES, RUNS

MODEL = old.read(HERE/'bf16.json')


def signature_bf():
    return {**run.lock(),**{'bridge-s1/sizes/'+p:bench.digest(HERE/p)
                           for p in ('run_bf.py','run_sizes.py','bf16.json','同精度对照.md')}}


def main(path):
    source = signature_bf()
    reference = old.read(run.RAW/'t4-A0-1.json')['meta']
    assert reference['source']==run.lock()
    assert MODEL['sha256']['src/tdecision_adapter.py']==run.WEIGHTS['t4']['sha256']['src/tdecision_adapter.py']
    versions = {k:version(k) for k in reference['versions']}
    assert reference['versions']==versions
    RAW.mkdir(exist_ok=True)
    with tempfile.TemporaryDirectory() as tmp, patch.dict(bench.WEIGHTS,{'t':MODEL}):
        root = Path(tmp)
        (root/'t').symlink_to(path,target_is_directory=True)
        bench.verify(root,'t')
        print(time.strftime('%T'),'9B BF16 verified',flush=True)
        start = time.perf_counter()
        score,_,backend,close = bench.tdecision(root)
        try:
            load_ms = bench.timer(start)
            assert backend==reference['backend']
            ask = trial.play.infer(score)
            warm = [ask(bench.neutral())[1]['ms'] for _ in range(3)]
            meta = dict(key='bf9',repo=MODEL['repo'],revision=MODEL['revision'],model='T-Decision-1-9B',
                        bytes=sum(p.stat().st_size for p in path.glob('*.safetensors')),
                        source=source,backend=backend,versions=versions,
                        cpu=subprocess.check_output(['sysctl','-n','machdep.cpu.brand_string'],text=True).strip())
            print(time.strftime('%T'),'9B BF16 load',load_ms,'warmup',warm,flush=True)
            with trial.referee() as fire:
                for i,j in enumerate(RUNS):
                    for c in CASES[i*5:]+CASES[:i*5]:
                        p = RAW/f'bf9-{c}-{j}.json'
                        if p.exists():
                            saved = old.read(p)
                            assert saved['meta']==meta and saved['case']==c and saved['run']==j
                            continue
                        g = run.play(c,fire,ask,j=='R')
                        assert signature_bf()==source
                        temp = p.with_suffix('.tmp')
                        temp.write_text(bench.encode(dict(meta=meta,case=c,run=j,load_ms=load_ms,
                                                         warm_ms=warm,**g))+'\n')
                        temp.replace(p)
                        ds = g['steps']
                        print(time.strftime('%T'),'bf9',c,j,g['end'],g['final']['t']/10,len(ds),
                              round(sum(d['ms'] for d in ds)/len(ds),1),' '.join(d['pick'] for d in ds[:10]),flush=True)
        finally:
            close()


if __name__=='__main__':
    assert __debug__
    main(Path(sys.argv[1]).resolve())
