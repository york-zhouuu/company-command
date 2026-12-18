"""Reproducible offline trial. Run one model at a time, using pinned local snapshots."""
import os
import sys
import time
import hashlib
import json
from pathlib import Path
from importlib.metadata import version
from cases import (ROOT, OLD, cases, SCENES, continuation, normalize, signature, dump,
                   write, run_cycle, grade, instruct)

os.environ.update(HF_HUB_OFFLINE="1",HF_HUB_DISABLE_TELEMETRY="1",TOKENIZERS_PARALLELISM="false")
LOCK=json.loads((ROOT/"snapshots.json").read_text())
SOURCE=[ROOT/"cases.py",ROOT/"trial.py",ROOT/"snapshots.json",
        *(OLD/name for name in ("battle.py","run.py","protocol.py","cycle.py"))]

def digest(filename):
    with filename.open("rb") as f:
        return hashlib.file_digest(f,"sha256").hexdigest()

def fingerprints():
    return {str(p.relative_to(ROOT.parent)):digest(p) for p in SOURCE}

class Engine:
    def __init__(self,key,path):
        path=Path(path).resolve(strict=True)
        info=LOCK[key]
        hashes={p.name:digest(p) for p in path.iterdir() if p.suffix in (".safetensors",".json",".jinja")}
        if hashes!=info["sha256"]:
            raise ValueError("Snapshot does not match snapshots.json: "+key)
        import mlx.core as mx
        from mlx_lm.sample_utils import make_sampler
        self.mx=mx
        self.options=dict(sampler=make_sampler(temp=0.))
        mx.random.seed(7)
        if key=="m2":
            import mlx_lm as package
        else:
            import mlx_vlm as package
            self.options.update(temperature=0.,repetition_penalty=1.)
        start=time.perf_counter()
        self.model,self.proc=package.load(str(path),**({} if key=="m2" else dict(trust_remote_code=False)))
        self.generate=package.stream_generate
        self.tok=getattr(self.proc,"tokenizer",self.proc)
        cfg=json.loads((path/"config.json").read_text())
        self.info=dict(name=info["name"],device=str(mx.default_device()),sha256=hashes,
                       weights_bytes=sum((path/f).stat().st_size for f in hashes if f.endswith(".safetensors")),
                       max_positions=cfg.get("text_config",cfg).get("max_position_embeddings"),
                       bits=cfg["quantization"]["bits"],backend=package.__name__,
                       packages={p:version(p) for p in ["mlx","mlx-lm","mlx-vlm","transformers"]},
                       load_ms=round((time.perf_counter()-start)*1000,2),sources=fingerprints(),
                       batch=1,max_tokens=128,temperature=0,enable_thinking=False,seed=7,prefix_cache=False)
        self.info["warmup"]=self.ask([dict(role="user",content="只回复数字7。")],12)
        print(key,"warmup",self.info["warmup"]["wire_raw"][:60],flush=True)

    def ask(self,messages,limit=128):
        self.mx.synchronize()
        self.mx.reset_peak_memory()
        t=time.perf_counter()
        prompt=self.tok.apply_chat_template(messages,tokenize=False,add_generation_prompt=True,
                                            enable_thinking=False,tools=None)
        first=None
        output=[]
        for step in self.generate(self.model,self.proc,prompt,max_tokens=limit,**self.options):
            if first is None:first=time.perf_counter()
            output.append(step.text)
        self.mx.synchronize()
        end=time.perf_counter()
        return normalize(dict(raw="".join(output),ms=round((end-t)*1000,2),
                   first_ms=round((first-t)*1000,2),prompt_sha256=hashlib.sha256(prompt.encode()).hexdigest(),
                   input_tokens=step.prompt_tokens,output_tokens=step.generation_tokens,
                   input_tps=round(step.prompt_tps,1),output_tps=round(step.generation_tps,1),
                   peak_gb=round(self.mx.get_peak_memory()/1e9,3),finish=step.finish_reason))

def measure(model,folder):
    write(folder/"config.json",model.info)
    with (folder/"scores.jsonl").open("x") as out:
        for i,card,msgs in cases():
            r=model.ask(msgs)
            score=grade(card,r)
            item=dict(id=i,input_hash=signature(msgs),reply=r,score=score)
            if i.startswith("missing/"):
                # Both worlds are identical before the lookup. Branch on the SAME first response.
                s=next(s for s in SCENES if s.code==card.key.split("-")[0])
                item["follow"]=[]
                if score["op"]=="READ" and r["ms"]+80<s.seconds*1000:
                    for side in (0,1):
                        new,msg=continuation(s,side,msgs,r["raw"])
                        resp=model.ask(msg)
                        combined=round(r["ms"]+80+resp["ms"]+80,2)
                        checked=grade(new,resp)
                        item["follow"].append(dict(id=new.key,messages=msg,reply=resp,score=checked,
                          total_ms=combined,passed=score["source"] and checked["joint"] and combined<s.seconds*1000))
            out.write(dump(item)+"\n")
            out.flush()
            print(i,r["input_tokens"],r["ms"],score["op"],score["joint"],r["raw"][:75].replace("\n"," "),flush=True)
    for v in (False,True):
        def send(msgs,card):
            sent=instruct(msgs)
            return dict(model.ask(sent),sent=sent)
        story=run_cycle(send,variant=v)
        write(folder/("cycle-B.json" if v else "cycle-A.json"),story)
        print(story["id"],story["acceptance"],flush=True)

if __name__=="__main__":
    key,weights=sys.argv[1:3]
    model=Engine(key,weights)
    if sys.argv[3:]==["probe"]:
        print(model.ask(next(m for i,c,m in cases() if i=="brief/ward0")))
    else:
        dest=Path(sys.argv[3]) if len(sys.argv)>3 else ROOT/"results"/key
        dest.mkdir(parents=True,exist_ok=False)
        measure(model,dest)
