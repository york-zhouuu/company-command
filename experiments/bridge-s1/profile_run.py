"""Fresh process, same requests. Capture allocator readings outside latency measurement."""
import os, sys, time, tempfile, json, random
from pathlib import Path
from bench import ROOT, verify, tdecision, strands, neutral, WEIGHTS, timer, rss
from analyze import read, rows, dump, OUT, digest, ranks

def replay(key,root):
    verify(root,key)
    ref,*lines=rows(OUT/(key+'.jsonl'))
    assert ref['bench']==digest(ROOT/'bench.py') and ref['weights']==digest(ROOT/'weights.json')
    q={}
    for folder,field in [('golden','request_hash'),('paired','paired_hash')]:
        p=ROOT/folder/'requests.jsonl'
        assert digest(p)==ref[field]
        q.update({r['id']:r['request']for r in rows(p)})
    score,_,backend,close=tdecision(root) if key=='t' else strands(root,key)
    assert ref['backend']==backend
    if key=='v2':
        import torch
        def device():
            torch.mps.synchronize()
            return dict(active=torch.mps.current_allocated_memory(),driver=torch.mps.driver_allocated_memory())
    else:
        import mlx.core as mx
        def device():
            mx.synchronize()
            return dict(active=mx.get_active_memory(),cache=mx.get_cache_memory(),peak=mx.get_peak_memory())
    mem=[device()]
    for _ in range(4):score(neutral())
    mem.append(device())
    random.Random(101).shuffle(lines)
    results=[]
    for r in lines:
        obj=json.loads(json.dumps(q[r['id']]))
        obj['questions']['contact']['criteria']=dict.fromkeys(r['scores'])
        start=time.perf_counter()
        top,prob,n=score(obj)
        elapsed=timer(start)
        mem.append(device())
        assert n==r['tokens'] and list(prob)==list(r['scores'])
        results.append(dict(id=r['id'],order=r['order'],pick=top,ms=elapsed,match=top==r['pick'],
                     delta=max(abs(prob[k]-v)for k,v in r['scores'].items())))
    peak={k:round(max(m[k] for m in mem)/2**30,3) for k in mem[0]}
    peak['rss']=round(rss()/1024,3)
    close()
    from tokenizers import Tokenizer
    tok=Tokenizer.from_file(str(root/key/'tokenizer.json'))
    tok.no_truncation()
    tok.no_padding()
    def count(s):return len(tok.encode(s,add_special_tokens=False).ids)
    lengths={}
    for i,obj in q.items():
        question=obj['questions']['contact']
        lengths[i]=dict(state=count(obj['state']),instruction=count(question['instructions']),
                        option_names=sum(count(name) for name in question['criteria']))
    stats=dict(model=key,GiB=peak,matched=sum(r['match']for r in results),n=len(results),
               max_score_delta=max(r['delta']for r in results),
               ms=ranks([r['ms']for r in results if r['id'][0]=='B']),
               text={k:ranks([x[k]for i,x in lengths.items()if i[0]=='B'])for k in lengths['B001']})
    print(stats,flush=True)
    dump(OUT/(key+'-profile.json'),dict(stats=stats,rows=results,segments=lengths))
if __name__=='__main__':
    key=sys.argv[1]
    root=Path(sys.argv[2]).resolve()
    with tempfile.TemporaryDirectory() as temp:
        if key=='v1':
            snap=Path(temp)/'models--Qwen--Qwen3.5-2B-Base'/'snapshots'/WEIGHTS['q']['revision']
            snap.parent.mkdir(parents=True)
            snap.symlink_to(root/'q',target_is_directory=True)
        os.environ['HF_HUB_CACHE']=temp
        replay(key,root)
