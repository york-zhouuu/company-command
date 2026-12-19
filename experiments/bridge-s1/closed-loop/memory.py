"""Exploratory addendum after finding repeated inputs. Only changes personal memory."""
from play import *
CASES_M=('E','HP','HW')
WORDS='零一两三四五六七八九'
STILL={'停一下，看清前面的路。','继续留在这里，看清街口的动静。'}

def augment(choose):
    n=0
    def choose_with_count(req):
        nonlocal n
        if n>=2:
            req['state']+='\n\n我已经连续'+WORDS[n]+'次留在原地观察了。'
        label,details=choose(req)
        n=n+1 if label in STILL else 0
        return label,details
    return choose_with_count

def run(key,root):
    original=old.lines(RAW/(key+'.jsonl'))[0]
    assert stamp()==original['lock']
    bench.verify(root,key)
    score,_,backend,close=bench.tdecision(root) if key=='t' else bench.strands(root,key)
    assert backend==original['backend']
    try:
        for _ in range(3):
            score(bench.neutral())
        rows=[]
        with referee() as resolve:
            for reverse in (False,True):
                for case in CASES_M:
                    row=match(case,resolve,augment(infer(score)),reverse)
                    print(key,reverse,case,[d['pick'] for d in row['decisions']],row['end'],flush=True)
                    rows.append(row)
        meta={k:v for k,v in original.items() if k!='load_ms'}
        save(key+'-memory',dict(meta,addon=bench.digest(HERE/'memory.py')),rows)
    finally:
        close()
if __name__=='__main__':
    key=sys.argv[1]
    root=Path(sys.argv[2]).resolve()
    with tempfile.TemporaryDirectory() as hf:
        if key=='v1':
            snap=Path(hf)/'models--Qwen--Qwen3.5-2B-Base'/'snapshots'/bench.WEIGHTS['q']['revision']
            snap.parent.mkdir(parents=True)
            snap.symlink_to(root/'q',target_is_directory=True)
        os.environ['HF_HUB_CACHE']=hf
        run(key,root)
