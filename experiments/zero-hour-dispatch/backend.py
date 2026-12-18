"""Local MLX LM runner. One model per key and independent KV state per request."""
import hashlib, json, os, sys, time
from pathlib import Path
from importlib.metadata import version

os.environ.update(HF_HUB_OFFLINE="1",HF_HUB_DISABLE_TELEMETRY="1",TOKENIZERS_PARALLELISM="false")
ROOT=Path(__file__).resolve().parent
OUT=ROOT/"results"
SRC=ROOT.parent/"zero-hour-expansion"
sys.path.insert(0,str(SRC))
from arena import fresh, control, messages, grade, normalize
from evaluate import score
CLOCK=time.perf_counter
def elapsed(t):return round((CLOCK()-t)*1000,3)
def dumps(x):return json.dumps(x,ensure_ascii=False,separators=(',',':'))
def read(p):return json.loads(p.read_text())
def digest(p):
    with p.open("rb") as f:return hashlib.file_digest(f,'sha256').hexdigest()
def save(p,x):
    p.parent.mkdir(exist_ok=True,parents=True)
    with p.open('x') as f:f.write(json.dumps(x,ensure_ascii=False,indent=2)+'\n')
def log(f,x):
    f.write(dumps(x)+'\n')
    f.flush()
def fingerprints():
    return {str(p.relative_to(ROOT.parent)):digest(p) for p in
            (ROOT/'models.json',ROOT/'backend.py',SRC/'arena.py',SRC/'fixtures/input.jsonl',SRC/'fixtures/choices.jsonl')}

CARDS={i:c for i,c,m in fresh()}
TASKS={"command":{i:m for i,c,m in fresh()},"fast":{i:messages(item) for i,c,item,l in control()}}
LABELS={i:lab for i,c,it,lab in control()}
IDS=list(CARDS)
DELAY=80
def mark(kind,i,res):
    if kind=='command':
        v=grade(CARDS[i],normalize(dict(raw=res['text'],ms=res['ms'])))
        return dict(op=v['op'],valid=bool(v['op']),right=v['right'],source=v['source'])
    op=LABELS[i].get(res["text"])
    return dict(op=op,valid=bool(op),right=op in CARDS[i].good,source=None)

class Engine:
    def __init__(self,key,base):
        import mlx.core as mx, mlx_lm
        self.key=key
        self.mx=mx
        meta=read(ROOT/"models.json")[key]
        path=Path(base).resolve(strict=True)
        assert {p.name for p in path.glob("*.safetensors")}=={s for s in meta['sha256'] if s.endswith("safetensors")}
        for name,h in meta['sha256'].items():
            if digest(path/name)!=h:raise ValueError(name)
        mx.random.seed(7)
        t=CLOCK()
        self.model,self.tok=mlx_lm.load(str(path))
        self.model.eval()
        mx.synchronize()
        self.info=dict(key=key,files=meta,sources=fingerprints(),device=mx.device_info(),
            versions={p:version(p) for p in ("mlx","mlx-lm","transformers","tokenizers")},
            load_ms=elapsed(t),seed=7,training=False,temperature=0,cache_reuse=False,prefill_limit=8)
        self.stop=[[i] for i in self.tok.eos_token_ids]
        lab=[self.tok.encode(i,add_special_tokens=False) for i in 'ABC']
        if any(len(x)!=1 for x in lab):raise ValueError(lab)
        self.letters=mx.array([x[0]for x in lab])
        mx.eval(self.letters)
    def render(self,m):
        return self.tok.apply_chat_template(m,tokenize=True,add_generation_prompt=True,enable_thinking=False,tools=None)
    def choose(self,logprobs):
        mx=self.mx
        z=mx.take(logprobs,self.letters,axis=-1)
        return mx.take(self.letters,mx.argmax(z,axis=-1))
    def run(self,pack,kind):
        from mlx_lm.generate import BatchGenerator
        mx=self.mx
        mx.synchronize()
        mx.reset_peak_memory()
        start=CLOCK()
        inputs=[self.render(prompt) for prompt in pack]
        size=len(pack)
        fast=kind=='fast'
        cap=1 if fast else (48 if kind=='sort' else 96)
        gen=BatchGenerator(self.model,max_tokens=cap,stop_tokens=self.stop,
            sampler=self.choose if fast else None,completion_batch_size=size,prefill_batch_size=min(size,8))
        uids=gen.insert(inputs)
        result={}
        outputs={i:[] for i in uids}
        first={}
        try:
            while rs:=gen.next_generated():
                for r in rs:
                    k=r.uid
                    if k not in first:first[k]=elapsed(start)
                    if r.finish_reason!='stop':outputs[k].append(r.token)
                    if r.finish_reason:
                        txt=self.tok.decode(outputs[k])
                        result[k]=dict(text=txt,ms=elapsed(start),first_ms=first[k],
                                       tokens=len(outputs[k]),reason=r.finish_reason)
        finally:gen.close()
        mx.synchronize()
        assert set(result)==set(uids)
        rows=[dict(result[k],input=len(p)) for p,k in zip(inputs,uids)]
        return dict(ms=elapsed(start),peak=round(mx.get_peak_memory()/1e9,4),rows=rows)
    def wave(self,kind,ids):
        batch=self.run([TASKS[kind][i] for i in ids],kind)
        for i,r in zip(ids,batch["rows"]):
            r.update(id=i,**mark(kind,i,r))
        return batch
