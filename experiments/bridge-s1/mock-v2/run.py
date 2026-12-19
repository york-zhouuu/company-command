"""Single-card local inference, using the previously verified readouts."""
import argparse, hashlib, itertools, json, math, os, random, re, sys, tempfile, time
from pathlib import Path
from importlib.metadata import version
HERE = Path(__file__).resolve().parent
BASE = HERE.parent
sys.path.insert(0,str(BASE))
import bench
SOURCE = BASE / "review-v2" / "模型输入.md"
PREVIEW = SOURCE.with_name("输入预览.html")
OUT = HERE / "raw"
KEYS = ('t','v1','v2')
NAMES = {'t':'T-Decision-1 0.8B','v1':'Strands 2B v1','v2':'Strands E2B v2'}
def read(path):
    return json.loads(path.read_text())
def lines(path):
    return [json.loads(x) for x in path.read_text().splitlines()]
def dump(path,value):
    path.write_text(json.dumps(value,ensure_ascii=False,indent=2)+'\n')
def fingerprint():
    paths=[SOURCE,PREVIEW,SOURCE.with_name('README.md'),HERE/'protocol.md',BASE/'weights.json',BASE/'bench.py',HERE/'run.py']
    return {str(p.relative_to(BASE)):bench.digest(p) for p in paths}
def cards():
    assert bench.digest(SOURCE)=='4cb294e78b4ab402bd12f4bfd492cdf8fcc89e87a8c2407a5654d2635147166e'
    review=json.JSONDecoder().raw_decode(PREVIEW.read_text().split('const data=',1)[1])[0]
    blocks=re.findall(r'^### (\w+)[^\n]*\n\n\x60{3}text\n(.*?)\n\x60{3}',SOURCE.read_text(),re.M|re.S)
    assert blocks==[(r['code'],r['input']) for s in review for r in s['rounds']]
    index={}
    for ident,raw in blocks:
        state,question,choices=raw.rsplit('\n\n',2)
        items=dict(line.split('　',1) for line in choices.splitlines())
        assert ''.join(items)=='ABCD'[:len(items)] and 2<=len(items)<=4
        assert len(set(items.values()))==len(items)
        assert raw==state+'\n\n'+question+'\n\n'+'\n'.join(k+'　'+v for k,v in items.items())
        index[ident]=dict(state=state,question=question,options=items)
    assert len(index)==24 and len(review)==8
    for p in 'GH':
        a,b=(index[p+'2'+tail] for tail in 'ab')
        assert a['options']==b['options'] and a['question']==b['question'] and a['state']!=b['state']
    return index,review
def schedule(index):
    orig=[(i,''.join(c['options'])) for i,c in index.items()]
    extra=[(i,''.join(order)) for i,s in orig for order in itertools.permutations(s) if ''.join(order)!=s]
    assert len(extra)==98
    rng=random.Random(1219)
    rng.shuffle(extra)
    again=orig[:]
    rng.shuffle(again)
    return [(tag,i,s) for tag,batch in [('main',orig),('reorder',extra),('repeat',again)] for i,s in batch]
def request(card,order):
    options=[card['options'][k] for k in order]
    return dict(state=card['state'],questions=dict(contact=dict(
        type='choice',instructions=card['question'],criteria=dict.fromkeys(options))))
def evaluate(key,root):
    index,_=cards()
    sign=fingerprint()
    assert sign==read(HERE/'lock.json')
    previous=read(BASE/'results'/(key+'-check.json'))
    assert previous['bench']==sign['bench.py']
    assert previous['revision']==bench.WEIGHTS[key]['revision']
    bench.verify(root,key)
    print(key,'verified',flush=True)
    start=time.perf_counter()
    score,_,backend,close=bench.tdecision(root) if key=='t' else bench.strands(root,key)
    assert backend==previous['backend']
    load=bench.timer(start)
    for _ in range(3):
        score(bench.neutral())
    meta=dict(model=key,repo=bench.WEIGHTS[key]['repo'],revision=previous['revision'],backend=backend,
        lock=bench.digest(HERE/'lock.json'),load_ms=load,
        versions={n:version(n) for n in ['mlx','mlx-lm','torch','strands-decider','transformers','tokenizers']})
    OUT.mkdir(exist_ok=True)
    dest=OUT/(key+'.jsonl')
    tmp=dest.with_suffix('.tmp')
    with tmp.open('w') as out:
        print(bench.encode(meta),file=out,flush=True)
        for n,(phase,ident,order) in enumerate(schedule(index)):
            c=index[ident]
            req=request(c,order)
            reverse={c['options'][letter]:letter for letter in order}
            started=time.perf_counter()
            pick,probs,tokens=score(req)
            elapsed=bench.timer(started)
            assert list(probs)==list(reverse) and pick in probs
            assert all(math.isfinite(x) and 0<=x<=1 for x in probs.values())
            assert abs(sum(probs.values())-1)<.001 and probs[pick]==max(probs.values())
            row=dict(phase=phase,id=ident,order=order,pick=reverse[pick],action=pick,
                scores={reverse[label]:v for label,v in probs.items()},ms=elapsed,tokens=tokens)
            print(bench.encode(row),file=out,flush=True)
            if n in (23,121,145): print(key,phase,n+1,flush=True)
    close()
    tmp.replace(dest)
if __name__=='__main__':
    parser=argparse.ArgumentParser()
    parser.add_argument('key',choices=KEYS)
    parser.add_argument('cache',type=Path)
    args=parser.parse_args()
    root=args.cache.resolve()
    with tempfile.TemporaryDirectory() as hf:
        if args.key=='v1':
            snap=Path(hf)/'models--Qwen--Qwen3.5-2B-Base'/'snapshots'/bench.WEIGHTS['q']['revision']
            snap.parent.mkdir(parents=True)
            snap.symlink_to(root/'q',target_is_directory=True)
        os.environ['HF_HUB_CACHE']=hf
        evaluate(args.key,root)
