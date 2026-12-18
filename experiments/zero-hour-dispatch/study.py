"""Single-turn evidence selection and end-to-end reporting on frozen observations."""
from inbox import *
from collections import Counter
import gc

MODES=[("index","g4"),("g4","g4"),("g2","g4"),("rr","g4"),
       ("ibm","g4"),("index","ibm"),("g12","g4"),("index","g12")]
def paths(g,f,k):return Path(f if k in ['ibm','rr'] else g)/k
def rr_input(v,c):
    instruct="Find original statements relevant to the current question and its constraints. Include related corrections or denials. Ignore unrelated people and records."
    return ("<|im_start|>system\nJudge whether the Document meets the requirements based on the Query and the Instruct provided. Note that the answer can only be \"yes\" or \"no\".<|im_end|>\n"
        "<|im_start|>user\n<Instruct>: "+instruct+"\n<Query>: "+query(v)+"\n<Document>: "+line(c)+
        "<|im_end|>\n<|im_start|>assistant\n<think>\n\n</think>\n\n")
def rerank(e,v):
    mx=e.mx
    mx.synchronize()
    mx.reset_peak_memory()
    start=CLOCK()
    rows=[e.tok.encode(rr_input(v,c),add_special_tokens=False) for c in v['cards']]
    ys=[e.tok.encode(w,add_special_tokens=False) for w in ('no','yes')]
    assert all(len(t)==1 for t in ys)
    width=max(map(len,rows))
    x=mx.array([r+[0]*(width-len(r))for r in rows])
    # Right padding, causal attention. Only the actual terminal positions are scored.
    h=e.model.model(x)[mx.arange(len(rows)),mx.array([len(r)-1 for r in rows])]
    logits=e.model.model.embed_tokens.as_linear(h)
    logits=mx.take(logits,mx.array([t[0]for t in ys]),axis=-1)
    probs=mx.softmax(logits.astype(mx.float32),axis=-1)[:,1].tolist()
    ranks=sorted(zip(allids(v),probs),key=lambda a:-a[1])
    ids=[i for i,p in ranks if p>=0.5][:3]
    mx.synchronize()
    return dict(ids=ids,probs=dict(ranks),input=sum(map(len,rows)),ms=elapsed(start),
                peak=round(mx.get_peak_memory()/1e9,4))
def organize(model,v):
    if model is None:return dict(ids=allids(v),ms=0)
    if model.key=="rr":return rerank(model,v)
    z=model.run([sorting(v)],'sort')
    return dict(z['rows'][0],ids=parse(z['rows'][0]['text']),ms=z['ms'],peak=z["peak"])
def run_case(j,org,judge,views):
    start=CLOCK()
    v=views[j]
    s=organize(org,v)
    ids=accept(v,dict(id=v["id"],version=v["version"],ids=s['ids']))
    prompt=command(v,ids)
    before=elapsed(start)
    z=judge.run([prompt],'command')
    result=z["rows"][0]
    op=decode(result["text"])
    return dict(id=v["id"],method=org.key if org else "index",judge=judge.key,sort=s,kept=ids,
                prepare_ms=before,reply=result,peak=z["peak"],op=op,ms=elapsed(start))
def main(g,f):
    views=read(ROOT/'inputs.json')
    assert views==fixtures()[0]
    dest=OUT/"study"
    save(dest/'source.json',{s:digest(ROOT/s)for s in ["inbox.py","study.py","inputs.json","key.json"]})
    base=Engine("g4",paths(g,f,"g4"))
    base.run([command(views[0],allids(views[0]))],'command')
    for extra in (None,"g2","rr","ibm","g12"):
        if extra:
            secondary=Engine(extra,paths(g,f,extra))
            save(dest/(extra+".json"),secondary.info)
        else:
            secondary=None
            save(dest/'g4.json',base.info)
        for a,b in MODES:
            if (set([a,b])-{"index","g4"})!=({extra} if extra else set()):continue
            judge=base if b=="g4" else secondary
            org=None if a=="index" else base if a=="g4" else secondary
            warm=run_case(0,org,judge,views)
            print("warm",a,b,warm["sort"]["ids"],warm['op'],warm['ms'],flush=True)
            with (dest/f'{a}-{b}.jsonl').open('x')as out:
                for j in range(len(views)):
                    r=run_case(j,org,judge,views)
                    log(out,r)
                    print(a,b,r["id"],r["kept"],r["op"],r["ms"],flush=True)
            del judge,org
        del secondary
        gc.collect()
        base.mx.clear_cache()
    print('complete study')
if __name__=="__main__":main(*sys.argv[1:])
