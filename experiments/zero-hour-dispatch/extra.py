"""Same frozen trials with an additional hybrid text model. Uses MLX LM's built-in loader."""
from study import *
from burst import plan
class Extra(Engine):
    def __init__(self,path):
        import mlx.core as mx,mlx_lm
        key="nv"
        meta=read(ROOT/"nv.json")
        for name,sha in meta["sha256"].items():assert digest(path/name)==sha
        assert not list(path.glob("*.py"))
        assert list(path.glob("*.safetensors"))==[path/"model.safetensors"]
        self.key=key
        self.mx=mx
        mx.random.seed(7)
        t=CLOCK()
        self.model,self.tok=mlx_lm.load(str(path))
        self.model.eval()
        mx.synchronize()
        self.stop=[[i] for i in set(self.tok.eos_token_ids)|{2,11}]
        self.info=dict(key=key,files=meta,sources=fingerprints(),device=mx.device_info(),
             versions={p:version(p) for p in ("mlx","mlx-lm","transformers","tokenizers")},
             load_ms=elapsed(t),seed=7,training=False,temperature=0,cache_reuse=False,prefill_limit=8,
             script=digest(Path(__file__)),stop=self.stop)
        lab=[self.tok.encode(i,add_special_tokens=False) for i in 'ABC']
        assert all(len(i)==1 for i in lab)
        self.letters=mx.array([i[0] for i in lab])
        mx.eval(self.letters)

def main_extra(g,f):
    e=Extra(Path(f)/"nv")
    for task in ('command','fast'):
        r=e.wave(task,IDS[:2])
        print("warm",r,flush=True)
        if task=='fast':assert all(row["valid"]for row in r['rows'])
    dest=OUT/'nv'
    save(dest/'environment.json',e.info)
    with (dest/'burst.jsonl').open("x")as out:
        for label,kind,size,trial,ids in plan('ibm'):
            z=e.wave(kind,ids)
            log(out,dict(key="nv",test=label,kind=kind,n=size,trial=trial,**z))
            print('nv',label,trial,kind,size,z['ms'],z['peak'],flush=True)
    base=Engine("g4",Path(g)/"g4")
    views=read(ROOT/'inputs.json')
    save(OUT/'study'/'nv.json',e.info)
    for org,judge,tag in [(None,e,"index-nv"),(e,base,"nv-g4")]:
        print("warm",tag,run_case(0,org,judge,views)['ms'])
        with (OUT/'study'/(tag+'.jsonl')).open("x") as out:
            for j,v in enumerate(views):
                r=run_case(j,org,judge,views)
                log(out,r)
                print(tag,v["id"],r["ms"],flush=True)
    print("complete extra")
if __name__=='__main__':main_extra(*sys.argv[1:])
