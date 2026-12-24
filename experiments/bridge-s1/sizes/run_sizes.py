"""Run the same personal-view combat loop with two local T-Decision Q4_K_M models."""
import hashlib
import importlib.util
import platform
import re
from threading import Lock
import subprocess
import sys
import time
from contextlib import contextmanager
from importlib.metadata import version
from pathlib import Path

HERE = Path(__file__).resolve().parent
PREV = HERE.parent / 'intent'
sys.path.insert(0, str(PREV))
import run_intent as run
from run_intent import CASES, RUNS, TITLES, trial, bench, old, description

RAW = HERE/'raw'
WEIGHTS = old.read(HERE/'weights.json')
COMMIT = '4c92c5bfb7cab395af9fc0fe0939e34ae5083345'
LIMIT = 2048
ARGS = dict(limit=LIMIT, sequences=1, flash_attention=True, full_prompt=True, prompt_reuse=False)

def signature():
    return {**run.lock(),**{'bridge-s1/sizes/'+p:bench.digest(HERE/p)
                            for p in ('run_sizes.py','decide.cpp','weights.json','约定.md')}}


def verify(folder, key):
    for name, expected in WEIGHTS[key]['sha256'].items():
        with (folder / name).open('rb') as f:
            assert hashlib.file_digest(f,'sha256').hexdigest()==expected, name
    return folder/f'T-Decision-1-{key}B-Q4_K_M.gguf'


@contextmanager
def engine(binary, model, log):
    start = time.perf_counter()
    with log.open('w') as stream:
        proc = subprocess.Popen([str(binary),str(model),str(LIMIT)],stdin=subprocess.PIPE,
                                stdout=subprocess.PIPE,stderr=stream,text=True,bufsize=1)
        try:
            greeting = proc.stdout.readline()
            if not greeting.startswith('READY '):
                raise RuntimeError(log.read_text()[-1250:])
            loaded = bench.timer(start)
            lines = log.read_text()
            assert re.search(r'causal attn\s*=\s*0\b',lines)
            assert 'metal' in lines.lower() and re.search(r'offloaded [1-9]\d*/[1-9]\d* layers',lines)
            yield proc, loaded
        finally:
            proc.stdin.close()
            try:
                proc.wait(timeout=10)
            except subprocess.TimeoutExpired:
                proc.kill()
                proc.wait()


@contextmanager
def decisions(folder, proc):
    from transformers import AutoTokenizer
    spec = importlib.util.spec_from_file_location('tdecision', folder/'src/tdecision_adapter.py')
    adapter = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(adapter)
    # Same New256 input and output functions used by the previous MLX 4B loop.
    client = object.__new__(adapter.TDecisionClient)
    profile = old.read(folder/'tokenizer'/'new256-profile.json')
    assert profile['status']=='verified' and profile['contract_id']=='oss-new256-ascii-v1'
    assert list(adapter.LABELS)==profile['labels']
    client.token_ids = profile['token_ids']
    client.model = folder.name
    client.tokenizer = AutoTokenizer.from_pretrained(folder/'tokenizer',local_files_only=True)
    client.processor = None
    client._vllm = client._llama = False
    client._tokenizer_lock = Lock()

    def score(req):
        payload, plans = client._plan(req)
        [tokens] = payload['input_ids']
        [labels] = payload['token_ids_logprob']
        n = len(tokens)
        assert 0<n<LIMIT
        proc.stdin.write(' '.join(map(str,[n,len(labels),*tokens,*labels]))+'\n')
        proc.stdin.flush()
        count,*values = proc.stdout.readline().split()
        assert int(count)==n and len(values)==len(labels)
        scores = [[float(v),idx] for v,idx in zip(values,labels)]
        row = dict(meta_info=dict(prompt_tokens=n,output_token_ids_logprobs=[scores]))
        answer = client._answer(payload,plans,[row])['answers']['contact']
        return answer['choice'],answer['probabilities'],n

    ask = trial.play.infer(score)
    warm = [ask(bench.neutral())[1]['ms'] for _ in range(3)]
    yield ask, warm


def main(key, root, binary):
    signature_at_start = signature()
    assert run.lock()==old.read(run.RAW/'t4-A0-1.json')['meta']['source']
    folder = root/key
    model = verify(folder,key)
    print(time.strftime('%T'),key,'weights verified',flush=True)
    RAW.mkdir(exist_ok=True)
    chip = subprocess.check_output(['sysctl','-n','machdep.cpu.brand_string'],text=True).strip()
    mem = int(subprocess.check_output(['sysctl','-n','hw.memsize']))
    meta = dict(model=f'T-Decision-1-{key}B',key=key,source=signature_at_start,
                repo=WEIGHTS[key]['repo'],revision=WEIGHTS[key]['revision'],file=model.name,
                bytes=model.stat().st_size,quant='Q4_K_M',backend='llama.cpp Metal',commit=COMMIT,
                binary=bench.digest(binary),arguments=ARGS,cpu=chip,ram=mem,system=platform.mac_ver()[0],
                versions={m:version(m) for m in ['httpx','transformers','tokenizers']})
    with engine(binary,model,root/(key+'-native.log')) as (proc,load_ms), \
            decisions(folder,proc) as (ask,warm), trial.referee() as fire:
        print(time.strftime('%T'), key,'load',load_ms,'warmup', warm, flush=True)
        for i, j in enumerate(RUNS):
            for c in CASES[i*5:]+CASES[:i*5]:
                path = RAW/f'{key}-{c}-{j}.json'
                if path.exists():
                    existing = old.read(path)
                    assert existing['meta']==meta and existing['case']==c and existing['run']==j
                    continue
                g = run.play(c,fire,ask,j=='R')
                assert signature()==signature_at_start
                tmp = path.with_suffix('.tmp')
                tmp.write_text(bench.encode(dict(meta=meta,load_ms=load_ms,warm_ms=warm,case=c,run=j,**g))+'\n')
                tmp.replace(path)
                ds = g['steps']
                print(time.strftime('%T'),key,c,j,g['end'],g['final']['t']/10,len(ds),
                      round(sum(d['ms'] for d in ds)/len(ds),1),' '.join(d['pick'] for d in ds[:10]),flush=True)


if __name__=='__main__':
    assert __debug__ and sys.argv[1] in WEIGHTS
    main(sys.argv[1],Path(sys.argv[2]).resolve(),Path(sys.argv[3]).resolve())
