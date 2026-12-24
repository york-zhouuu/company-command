"""Two fresh OneJev runs. Only the input checkpoint, manifest and destination vary."""
from pathlib import Path
from unittest.mock import patch
import sys
import json

HERE=Path(__file__).resolve().parent
PREV=HERE.parent/'compact'
sys.path.insert(0,str(PREV))
import rollouts
from rollouts import bench, old, CASES, RUNS, TITLES, trial
SIZES=('0.8B','4B')
RAW=HERE/'raw'

def spec(size):
    return json.loads((HERE/size/'weights.json').read_text())['one']

def provenance(size):
    return {str(p.relative_to(HERE.parent)):bench.digest(p) for p in
            (PREV/'adapters.py',PREV/'rollouts.py',PREV/'约定.md',HERE/'run_onejev.py',
             HERE/'约定.md',HERE/size/'weights.json')}

def run(size, root):
    import adapters
    import mlx.core as mx
    assert __debug__ and size in SIZES and spec(size)['repo']==f'OmniJev/OneJev1.6-{size}'
    src=provenance(size)
    baseline=old.old.read(PREV/'raw'/'one-A0-1.json')['meta']
    assert baseline['source']==old.lock()
    assert baseline['checks']['adapter']==bench.digest(PREV/'adapters.py')
    assert all(bench.digest(PREV/f)==sig for f,sig in baseline['script'].items())
    assert spec('0.8B')['sha256']['model.safetensors']==baseline['checks']['weights']
    RAW.mkdir(exist_ok=True)
    output=RAW/size
    if output.exists() and any(output.iterdir()):
        raise FileExistsError(output)
    # No prompts, attention settings, calibration or scores are patched.
    # adapters.HERE only locates the original loader's hash manifest.
    with patch.object(adapters,'HERE',HERE/size),patch.object(rollouts,'RAW',output),\
         patch.dict(rollouts.NAMES,{'one':'OneJev 1.6 '+size}):
        rollouts.main('one',root)
    assert src==provenance(size) and old.lock()==baseline['source']
    (HERE/size/'run.json').write_text(json.dumps(dict(size=size,source=src,peak_mlx_bytes=mx.get_peak_memory()),
                                                  ensure_ascii=False,indent=2)+'\n')

if __name__=='__main__':
    run(sys.argv[1],Path(sys.argv[2]).resolve())
