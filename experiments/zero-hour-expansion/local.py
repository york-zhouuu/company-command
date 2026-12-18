"""Offline models. No updates to parameters, no repository Python, no network."""
import os
import math
import time
import json
from pathlib import Path
from importlib.metadata import version
from arena import ROOT, CONTEXT, messages, signature
from trial import Engine, digest
os.environ.update(HF_HUB_OFFLINE="1", HF_HUB_DISABLE_TELEMETRY="1", TOKENIZERS_PARALLELISM="false")
META=json.loads((ROOT/"weights.json").read_text())

def validate(path,key):
    spec=META[key]
    for name,want in spec["sha256"].items():
        if digest(path/name)!=want:raise ValueError(f"Wrong local file {key}/{name}")
    if key!="dip":
        actual={str(p.relative_to(path)) for p in path.rglob("*.safetensors")}
        if actual!={n for n in spec["sha256"] if n.endswith(".safetensors")}:
            raise ValueError("Unexpected weight files")
    return sum((path/n).stat().st_size for n in spec["sha256"] if n.endswith(".safetensors"))

def env(mx):
    return dict(device=str(mx.default_device()),packages={p:version(p) for p in
              ["mlx","mlx-lm","mlx-vlm","transformers","tokenizers"]},batch=1,seed=7,training=False)

def apply_released_module(net,folder,mx):
    """Evaluate the published PEFT residual on each named projection; base weights stay intact."""
    import mlx.nn as nn
    meta=json.loads((folder/"adapter_config.json").read_text())
    if not (meta["base_model_name_or_path"]=="Qwen/Qwen3-8B" and meta["r"]==16 and
            meta["lora_alpha"]==32 and not meta["use_dora"] and not meta["use_rslora"] and
            meta["bias"]=="none" and meta["inference_mode"]):
        raise ValueError("Unexpected Diplomacy checkpoint")
    class ReleasedProjection(nn.Module):
        def __init__(self,projection,a,b):
            super().__init__()
            self.projection=projection
            self.a=a.astype(mx.float32)
            self.b=b.astype(mx.float32)
        def __call__(self,x):
            y=self.projection(x)
            delta=(x.astype(mx.float32) @ self.a.T) @ self.b.T
            return y+(delta*(meta["lora_alpha"]/meta["r"])).astype(y.dtype)
    state=mx.load(str(folder/"adapter_model.safetensors"))
    enabled=0
    for i,block in enumerate(net.model.layers):
        for name in meta["target_modules"]:
            kind="mlp" if name in ("up_proj","gate_proj") else "self_attn"
            owner=getattr(block,kind)
            prefix=f"base_model.model.model.layers.{i}.{kind}.{name}"
            a,b=[state.pop(prefix+f".lora_{letter}.weight") for letter in "AB"]
            old=getattr(owner,name)
            if a.shape[0]!=16 or b.shape[1]!=16 or old.weight.shape[0]!=b.shape[0] or old.weight.shape[1]*8!=a.shape[1]:
                raise ValueError(prefix)
            setattr(owner,name,ReleasedProjection(old,a,b))
            enabled+=1
    if state or enabled!=216:raise ValueError("Adapter placement mismatch")
    return enabled

class Chat:
    ask=Engine.ask
    def __init__(self,key,base,extra=None):
        import mlx.core as mx
        from mlx_lm.sample_utils import make_sampler
        self.mx=mx
        mx.random.seed(7)
        base=Path(base).resolve(strict=True)
        base_key="base8" if key=="dip" else key
        n=validate(base,base_key)
        modules=0
        if key=="dip":
            extra=Path(extra).resolve(strict=True)
            n+=validate(extra,"dip")
        config=json.loads((base/"config.json").read_text())
        self.options=dict(sampler=make_sampler(temp=0.))
        self.lm=base_key=="base8"
        if self.lm:
            import mlx_lm as package
        else:
            import mlx_vlm as package
            self.options.update(temperature=0.,repetition_penalty=1.)
        start=time.perf_counter()
        self.model,self.proc=package.load(str(base),**({} if self.lm else {"trust_remote_code":False}))
        if key=="dip":
            modules=apply_released_module(self.model,extra,mx)
        self.model.eval()
        self.tok=getattr(self.proc,"tokenizer",self.proc)
        self.generate=package.stream_generate
        self.info=dict(env(mx),key=key,metadata=META[key],base=META[base_key],
             bytes=n,bits=config["quantization"]["bits"],backend=package.__name__,
             max_input=config.get("text_config",config)["max_position_embeddings"],adapter_projections=modules,
             load_ms=round((time.perf_counter()-start)*1000,2),max_tokens=128,thinking=False,temperature=0,
             cache=False)
        self.info["warmup"]=self.ask([dict(role="user",content="仅回复数字7。")],12)
        print(key,"warmup",repr(self.info["warmup"]["wire_raw"][:70]),flush=True)

    def choose(self,item):
        """Greedy choice conditional on A/B/C as the first token. No repair or chain of thought."""
        mx=self.mx
        mx.synchronize()
        mx.reset_peak_memory()
        start=time.perf_counter()
        prompt=self.tok.apply_chat_template(messages(item),tokenize=False,
                                            add_generation_prompt=True,enable_thinking=False,tools=None)
        ids=[self.tok.encode(l,add_special_tokens=False) for l in item["criteria"]]
        if any(len(i)!=1 for i in ids):raise ValueError("Expected one-token labels")
        token_ids=mx.array([i[0] for i in ids])
        captured=[]
        def select(log_prob):
            values=mx.take(log_prob,token_ids,axis=-1)
            if not captured:captured.append(values)
            return mx.take(token_ids,mx.argmax(values,axis=-1))
        for step in self.generate(self.model,self.proc,prompt,max_tokens=1,
                                  **dict(self.options,sampler=select)):
            pass
        probs=mx.softmax(captured[0].astype(mx.float32).reshape(-1)).tolist()
        if len(probs)!=len(ids):raise ValueError("Unexpected batch")
        mx.synchronize()
        return decision(item,probs,step.prompt_tokens,start,mx)

def decision(item,probs,tokens,start,mx):
    labels=list(item["criteria"])
    return dict(choice=labels[probs.index(max(probs))],relative=dict(zip(labels,probs)),
                ms=round((time.perf_counter()-start)*1000,2),input_tokens=tokens,
                peak_gb=round(mx.get_peak_memory()/1e9,3))

class Nano:
    """Qwen3 causal backbone, EOS pooling and NanoJev's attention head for a single candidate set."""
    def __init__(self,root):
        import mlx.core as mx
        from mlx_lm.models.qwen3 import ModelArgs,Qwen3Model
        from tokenizers import Tokenizer
        self.mx=mx
        root=Path(root).resolve(strict=True)
        n=validate(root,"nano")
        cfg=json.loads((root/"backbone_config/config.json").read_text())
        spec=json.loads((root/"config.json").read_text())
        if spec["set_head"]!="attention":raise ValueError("Unexpected decision head")
        start=time.perf_counter()
        self.model=Qwen3Model(ModelArgs.from_dict(cfg))
        self.tok=Tokenizer.from_file(str(root/"tokenizer/tokenizer.json"))
        self.eos=self.tok.token_to_id("<|im_end|>")
        if self.eos!=cfg["eos_token_id"]:raise ValueError("EOS mismatch")
        state=mx.load(str(root/"best.safetensors"))
        self.model.load_weights([(n[9:],v) for n,v in state.items() if n.startswith("backbone.")],strict=True)
        self.head={n:v for n,v in state.items() if not n.startswith("backbone.")}
        if len(self.head)!=12:raise ValueError("Unexpected NanoJev tensors")
        self.model.eval()
        self.info=dict(env(mx),key="nano",metadata=META["nano"],bytes=n,backend="mlx_lm.qwen3 + MLX attention head",
                       dtype=str(self.head["norm.weight"].dtype),max_input=spec["max_length"],
                       load_ms=round((time.perf_counter()-start)*1000,2),cache=False)
        self.info["warmup"]=self.choose(dict(state="It is raining.",instructions="Choose a color.",
                                             criteria=dict(A="Blue",B="Green",C="Red")))
        print("NanoJev warmup",self.info["warmup"],flush=True)

    def encode(self,text):
        return self.tok.encode(text,add_special_tokens=False).ids

    def choose(self,item):
        mx=self.mx
        mx.synchronize()
        mx.reset_peak_memory()
        start=time.perf_counter()
        prefix=self.encode("State:\n"+item["state"]+"\n")+self.encode(
                "Question type: choice\nQuestion:\n"+item["instructions"]+"\n")
        paths=[prefix+self.encode(f"Candidate:\n{k}: {v}\nDecision:")+[self.eos]
               for k,v in item["criteria"].items()]
        k=len(paths)
        width=max(map(len,paths))
        if width>self.info["max_input"]:raise ValueError("Overlong input")
        # Right-padding occurs after EOS and is masked by the causal attention of the backbone.
        tokens=mx.array([p+[151643]*(width-len(p)) for p in paths])
        h=self.model(tokens)[mx.arange(k),mx.array([len(p)-1 for p in paths])].astype(mx.float32)
        p=self.head
        h=mx.fast.layer_norm(h,p["norm.weight"],p["norm.bias"],1e-5)
        def affine(x,n):return x@p[n+".weight"].T+p[n+".bias"]
        z=affine(h,"scalar")
        u=affine(mx.concatenate([h,mx.full((k,1),math.log(k))],axis=-1),"set_project")
        qkv=u@p["set_attention.in_proj_weight"].T+p["set_attention.in_proj_bias"]
        q,key,v=[a.reshape(k,4,32).transpose(1,0,2) for a in mx.split(qkv,3,axis=-1)]
        context=mx.softmax((q@key.transpose(0,2,1))/math.sqrt(32),axis=-1)@v
        mixed=affine(context.transpose(1,0,2).reshape(k,128),"set_attention.out_proj")
        logits=z+affine(mx.tanh(u+mixed),"set_output")
        probs=mx.softmax(logits.reshape(-1)).tolist()
        mx.synchronize()
        return dict(decision(item,probs,sum(map(len,paths)),start,mx),max_path=width)
