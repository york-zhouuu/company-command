"""Personal, stateless, single-label decisions using company-onejev's workload."""
import sys,os,json,ctypes as ct,time,string,ast
from pathlib import Path
from collections import deque,Counter
from time import perf_counter as clock
from concurrent.futures import ThreadPoolExecutor,wait,FIRST_COMPLETED
import numpy as np
from graphs import P,cache,verify,layerpath,get,S
sys.path.insert(0,str(Path('../company-onejev').resolve()))
sys.path.append(os.environ['MLX_SITE'])
import run as previous
from run import pressure,burst,job
from burst import log
from pressure import percentile as quant
assert __debug__
spec=verify()
data,src,events=previous.workload()
ref=previous.read(Path('../company-onejev/raw/one-burst.json'))
data,events=previous.annotate(data,events,ref['lengths'])
rows=[job(data,120,a,0) for a in range(120)]
energy=ct.CDLL(str(cache/'energy.dylib'))
energy.snapshot.restype=ct.c_void_p
energy.release_sample.argtypes=[ct.c_void_p]
def sample():
    ptr=energy.snapshot()
    d=json.loads(ct.string_at(ptr))
    energy.release_sample(ptr)
    return {k:d[k+' (mJ)'] for k in ('ANE','GPU','CPU Energy')}
def timed(fn,*args):
    st=sample()
    t=clock()
    record=fn(*args)
    wall=clock()-t
    diff={k:v-st[k] for k,v in sample().items()}
    record.update(system_mJ=diff,wall_s=wall)
    log(fn.__name__,round(wall,3),diff)
    return record
def save(name,d):
    p=Path('raw',name+'.json')
    tmp=p.with_suffix('.part')
    tmp.write_text(json.dumps(d,separators=(',',':'),ensure_ascii=False)+'\n')
    tmp.replace(p)
# Use the exact prompt builder without importing unrelated frameworks.
ABC=string.ascii_uppercase
tree=ast.parse(Path('../compact/adapters.py').read_text())
f=next(f for f in tree.body if isinstance(f,ast.FunctionDef) and f.name=='one_messages')
exec(compile(ast.Module([f],type_ignores=[]),'one_messages','exec'))
class Format:
    def __init__(self):
        from transformers import AutoTokenizer
        self.tok=AutoTokenizer.from_pretrained(P,local_files_only=True,trust_remote_code=False)
        self.tok.chat_template=(P/'chat_template.jinja').read_text()
        self.slots=[]
        for c in ABC:
            [i]=self.tok.encode(c,add_special_tokens=False)
            self.slots.append(i)
    def encode(self,row):
        ref,r,length=row
        q=r['questions']['contact']
        opts=list(q['criteria'])
        msgs=one_messages(r['state'],q['instructions'],opts)
        prompt=self.tok.apply_chat_template(msgs,tokenize=False,add_generation_prompt=True,enable_thinking=False)
        ids=self.tok.encode(prompt,add_special_tokens=False)
        assert len(ids)==length<=S and 2<=len(opts)<=26,(ref,len(ids),length)
        return ids,len(opts)
def gpu():
    import mlx.core as mx
    from mlx_lm.models.qwen3_5 import Model,ModelArgs
    fmt=Format()
    mx.set_cache_limit(1<<30)
    cfg=previous.read(P/'config.json')
    model=Model(ModelArgs.from_dict(cfg))
    weights=mx.load(str(P/'model.safetensors'))
    weights={k:v for k,v in weights.items() if k.startswith('model.language_model.')}
    assert weights and all(v.dtype==mx.bfloat16 for v in weights.values())
    model.load_weights(list(model.sanitize(weights).items()),strict=True)
    model.eval()
    net=model.language_model.model
    assert model.language_model.args.tie_word_embeddings and mx.default_device()==mx.gpu
    head=net.embed_tokens.weight[mx.array(fmt.slots)].astype(mx.float32)
    mx.eval(model.parameters(),head)
    def score(rows):
        t=clock()
        ids,counts=zip(*(fmt.encode(r) for r in rows))
        lengths=list(map(len,ids))
        w=max(lengths)
        m=max(counts)
        a=clock()
        x=mx.array([v+[0]*(w-len(v)) for v in ids])
        h=net(x)
        last=h[mx.arange(len(ids)),mx.array(lengths)-1].astype(mx.float32)
        z=last@head[:m].T
        ok=mx.arange(m)[None,:]<mx.array(counts)[:,None]
        probs=mx.softmax(mx.where(ok,z,-float('inf')),axis=-1).tolist()
        b=clock()
        out=[]
        for p,n in zip(probs,counts):
            assert abs(sum(p[:n])-1)<.001 and not any(p[n:])
            out.append((p.index(max(p)),p[:n]))
        return out,(a-t,b-a,clock()-b)
    return score
def solo(name,score):
    rec=dict(model=spec,source=src,bursts=[],closed=[])
    if name=='gpu':rec['warm']=burst.warm(score,data)
    else:
        for r in rows[:4]:log(name,score([r]))
    for b in ([8,16,4,2,1] if name=='gpu' else [1]):
        rec['bursts'].append(timed(burst.burst,score,rows,b))
        save(name,rec)
    cap,costs=pressure.policy(rec['bursts'])
    assert costs[1]==min(costs.values())
    log('cap',cap,costs)
    rec.update(cap=cap,costs=costs)
    for rep in range(3):
        rec['closed'].append(timed(pressure.closed,score,data,120,4,cap))
        save(name,rec)
    rec['live']=timed(pressure.live,score,events,cap,costs)
    save(name,rec)
if __name__=='__main__' and sys.argv[1]=='gpu':
    solo('gpu',gpu())

def ane(cpu=False):
    fmt=Format()
    lib=ct.CDLL(str(cache/'native.dylib'))
    lib.attach.argtypes=[ct.c_int,ct.c_char_p,ct.c_bool]
    lib.forward.argtypes=[ct.c_int]+[ct.c_void_p]*4
    par=[]
    for i in range(25):
        assert lib.attach(i,os.fsencode(layerpath(i)),cpu)==0
        if i==24:break
        if i%4==3:
            v=[1+get('self_attn.'+k+'_norm.weight',i) for k in ('q','k')]
        else:
            v=[get('linear_attn.'+k,i).ravel() for k in ('conv1d.weight','norm.weight','A_log','dt_bias')]
        par.append(np.concatenate(v).astype('f'))
    ptrs=(ct.c_void_p*24)(*[r.ctypes.data for r in par])
    head=get('embed_tokens.weight',idx=fmt.slots)
    norm=1+get('norm.weight')
    def score(batch):
        assert len(par)==24 and len(batch)==1
        t=clock()
        ids,m=fmt.encode(batch[0])
        n=len(ids)
        x=np.zeros((1024,S),'e')
        x[:,:n]=get('embed_tokens.weight',idx=ids).T
        h=np.zeros(1024,'f')
        dur=np.zeros(2,'d')
        a=clock()
        err=lib.forward(n,x.ctypes.data,ptrs,h.ctypes.data,dur.ctypes.data)
        assert err==0 and np.isfinite(h).all() and h.any(),(err,batch[0][0],h[:8])
        y=(h/np.sqrt(np.mean(h*h)+1e-6))*norm
        logits=head[:m]@y
        p=np.exp(logits-logits.max())
        p/=p.sum()
        assert abs(sum(p)-1)<.001
        out=[(int(p.argmax()),p.tolist())]
        return out,(a-t,*dur.tolist(),clock()-a-sum(dur.tolist()))
    return score
if __name__=='__main__' and sys.argv[1]=='ane':
    solo('ane',ane())
