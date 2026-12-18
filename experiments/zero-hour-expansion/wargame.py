"""Additional text-only comparison of two already released checkpoints in the same runtime."""
import sys
import json
import time
from pathlib import Path
from collections import Counter
from arena import ROOT,write
from evaluate import source_hashes,chat_test,restricted
from local import Chat,META,env,digest,validate

PAIR={"qlm":META["q"],"war":json.loads((ROOT/"wargame.json").read_text())}

def pair_sources():
    return {**source_hashes(),**{str(p.relative_to(ROOT.parent)):digest(p)
                                 for p in (Path(__file__).resolve(),ROOT/"wargame.json")}}

def comparison(base,war):
    def index(f):
        n=int.from_bytes(f.read(8),"little")
        data=json.loads(f.read(n))
        data.pop("__metadata__",None)
        return n+8,data
    def get(f,h,row):
        i,j=row["data_offsets"]
        f.seek(i+h)
        return f.read(j-i)
    with (base/"model.safetensors").open("rb") as a,(war/"model.safetensors").open("rb") as b:
        ha,x=index(a)
        hb,y=index(b)
        assert set(y)=={k for k in x if k.startswith("language_model.")}
        changed=[]
        for k in sorted(y):
            assert all(x[k][field]==y[k][field] for field in ("shape","dtype"))
            if get(a,ha,x[k])!=get(b,hb,y[k]):changed.append(k)
    return dict(text_tensors=len(y),base_only=len(x)-len(y),different=len(changed),
                layers=dict(Counter(k.split(".")[3] if ".layers." in k else k for k in changed)),
                changed=changed)

class TextOnly(Chat):
    def __init__(self,key,root):
        import mlx.core as mx
        import mlx_lm
        from mlx_lm.sample_utils import make_sampler
        META[key]=PAIR[key]
        size=validate(root,key)
        cfg=json.loads((root/"config.json").read_text())
        self.mx=mx
        self.lm=True
        mx.random.seed(7)
        self.options=dict(sampler=make_sampler(temp=0.))
        t=time.perf_counter()
        self.model,self.proc=mlx_lm.load(str(root))
        self.tok=self.proc
        self.model.eval()
        self.generate=mlx_lm.stream_generate
        self.info=dict(env(mx),key=key,metadata=PAIR[key],base=PAIR["qlm"],sources=pair_sources(),
              bytes=size,bits=cfg["quantization"]["bits"],backend="mlx_lm",
              max_input=cfg["text_config"]["max_position_embeddings"],
              load_ms=round((time.perf_counter()-t)*1000,2),max_tokens=128,thinking=False,temperature=0,cache=False)
        self.info["warmup"]=self.ask([dict(role="user",content="仅回复数字7。")],12)
        self.info["warm_choice"]=self.choose(dict(state="自测",instructions="选一个字母。",
                                      criteria=dict(A="甲",B="乙",C="丙")))

if __name__=="__main__":
    key=sys.argv[1]
    if key=="compare":
        pair=[Path(p).resolve(strict=True) for p in sys.argv[2:]]
        META.update(PAIR)
        for key,root in zip(PAIR,pair,strict=True):validate(root,key)
        result=comparison(*pair)
        print({k:v for k,v in result.items() if k!="changed"})
        write(ROOT/"tensor-comparison.json",result)
    else:
        model=TextOnly(key,Path(sys.argv[2]).resolve(strict=True))
        folder=ROOT/"results"/key
        folder.mkdir(exist_ok=False,parents=True)
        write(folder/"config.json",model.info)
        chat_test(model,key,folder)
        restricted(model,key,folder)
        print("complete",key,flush=True)
