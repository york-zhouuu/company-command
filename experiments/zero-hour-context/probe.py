"""Exploratory interventions, kept separate from the frozen primary trial."""
from dataclasses import replace
import sys
import time
import json
from cases import ROOT, cases, build, SCENES, instruct, original, signature, grade, dump
from trial import Engine, digest

def variants():
    for label in ("last","closed","both"):
        for s in SCENES:
            for side in (0,1):
                c=build(s,side,"brief")
                if label in ("last","both"):
                    quote=original(s,side)
                    assert c.memory.endswith("\n"+quote)
                    c=replace(c,memory=c.memory.removesuffix("\n"+quote),brief=c.brief+"\n"+quote)
                if label in ("closed","both"):
                    # Hold the index text and all other evidence fixed. Only the offered operation changes.
                    c=replace(c,menu={k:v for k,v in c.menu.items() if k!="READ"})
                yield label+"/"+c.key,c,instruct(c.request())

def prefix_trial(model,messages,original_text):
    """Precompute a fresh cache for just the unchanged text, ending before the decisive record."""
    mx=model.mx
    vlm=model.info["backend"]=="mlx_vlm"
    model.mx.synchronize()
    begin=time.perf_counter()
    prompt=model.tok.apply_chat_template(messages,tokenize=False,add_generation_prompt=True,
                                         enable_thinking=False,tools=None)
    prefix,sep,_=prompt.partition(original_text)
    assert sep and original_text not in prefix
    if vlm:
        from mlx_vlm.generate.ar import generate_step,cache
        from mlx_vlm.generate.dispatch import _prepare_generation_inputs
        from mlx_vlm.generate import PromptCacheState
        ids,pixels,mask,_=_prepare_generation_inputs(model.model,model.proc,prefix,None,None,None,{})
        kv=cache.make_prompt_cache(model.model.language_model)
        assert not list(generate_step(ids,model.model,pixels,mask,max_tokens=0,prompt_cache=kv,**model.options))
        shared=ids[0].tolist()
        state=PromptCacheState()
        state.update(shared,kv)
    else:
        from mlx_lm.generate import generate_step
        from mlx_lm.models.cache import make_prompt_cache
        def tokenize(text):
            bos=model.proc.bos_token
            return model.proc.encode(text,add_special_tokens=bos is None or not text.startswith(bos))
        shared=tokenize(prefix)
        kv=make_prompt_cache(model.model)
        assert not list(generate_step(mx.array(shared),model.model,max_tokens=0,prompt_cache=kv,**model.options))
    mx.eval([c.state for c in kv])
    mx.synchronize()
    pre_ms=round((time.perf_counter()-begin)*1000,2)
    generate=model.generate
    meta=dict(prefix_tokens=len(shared),pre_ms=pre_ms,prefix_hash=signature(shared))
    def cached(net,proc,rendered,**opts):
        if vlm:
            ids,_,_,_=_prepare_generation_inputs(net,proc,rendered,None,None,None,{})
            assert ids[0,:len(shared)].tolist()==shared
            opts.update(prompt_cache_state=state)
            arg=rendered
        else:
            ids=tokenize(rendered)
            assert ids[:len(shared)]==shared
            arg=mx.array(ids[len(shared):])
            opts.update(prompt_cache=kv)
        for result in generate(net,proc,arg,**opts):
            yield result
        meta["reused"]=result.cached_tokens if vlm else len(shared)
    try:
        model.generate=cached
        meta["reply"]=model.ask(messages)
    finally:
        model.generate=generate
    return meta

def run(model,folder):
    with (folder/"options.jsonl").open("x") as f:
        for i,c,m in variants():
            reply=model.ask(m)
            row=dict(id=i,reply=reply,score=grade(c,reply),input_hash=signature(m))
            f.write(dump(row)+"\n")
            print(i,row["score"]["op"],row["score"]["joint"],flush=True)
    with (folder/"prefix.jsonl").open("x") as f:
        for i,c,m in cases():
            if i.split("/")[0] not in ("tail","deep"):continue
            s=next(s for s in SCENES if c.key[:-1]==s.code)
            result=prefix_trial(model,m,original(s,int(c.key[-1])))
            result.update(id=i,input_hash=signature(m),score=grade(c,result["reply"]))
            f.write(dump(result)+"\n")
            f.flush()
            print(i,result["reused"],result["pre_ms"],result["reply"]["ms"],flush=True)

if __name__=="__main__":
    key,weights=sys.argv[1:3]
    model=Engine(key,weights)
    if sys.argv[3:]==["probe"]:
        for i,c,m in cases():
            if i=="tail/bell0":
                print(prefix_trial(model,m,original(SCENES[0],0)))
                break
    else:
        folder=ROOT/"results"/key
        cfg=json.loads((folder/"config.json").read_text())
        assert all(cfg[k]==model.info[k] for k in ("packages","name","sha256","sources"))
        run(model,folder)
