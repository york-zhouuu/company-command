"""Only the personal request crosses into the model. One independent row per person."""
from pathlib import Path
from importlib.metadata import version
from threading import Lock
from time import perf_counter as clock
import hashlib, importlib.util, json, os, random, subprocess

HERE = Path(__file__).resolve().parent
ARCH = HERE.parent
os.environ.update(HF_HUB_OFFLINE="1", TRANSFORMERS_OFFLINE="1",
                  TOKENIZERS_PARALLELISM="false", HF_HUB_DISABLE_TELEMETRY="1")

def read(path):
    return json.loads(path.read_text())

def digest(path):
    with path.open('rb') as f:
        return hashlib.file_digest(f,'sha256').hexdigest()

def corpus():
    pools = {k:{} for k in 'ABCDY'}
    sources = {}
    for directory, prefix in [('intent', 't4'), ('sizes', 'bf9')]:
        paths = sorted((ARCH/directory/'raw').glob(prefix+'-*.json'))
        assert len(paths)==68
        for p in paths:
            name = str(p.relative_to(ARCH))
            sources[name] = digest(p)
            record = read(p)
            for idx,step in enumerate(record['steps']):
                req = step['req']
                assert set(req)=={'state','questions'} and set(req['questions'])=={'contact'}
                options = req['questions']['contact']['criteria']
                assert all(v is None for v in options.values())
                if len(options)>1:
                    pools[record['case'][0]].setdefault(json.dumps(req,ensure_ascii=False),
                        (p.stem+'/'+str(idx+1),req,step['tokens']))
    rng = random.Random(20261220)
    data = {}
    for k,items in pools.items():
        data[k] = list(items.values())
        rng.shuffle(data[k])
    return data,sources

def job(data,n,actor,wave):
    # Every sequence of five actors includes one input from each scenario.
    k = 'ABCDY'[actor%5]
    return data[k][(wave*(n//5)+actor//5)%len(data[k])]

def init(size,path):
    if size=='0.8':
        profile=read(ARCH/'weights.json')['t']
    elif size=='2':
        profile=read(ARCH/'task-context/extra.json')['t2']
    else:
        profile=read(ARCH/'scale-up/weights.json')['t4'] if size=='4' else read(ARCH/'sizes/bf16.json')
    assert size in ('0.8','2','4','9') and profile['repo']==f't-tech/T-Decision-1-{size}B'
    for file,expected in profile['sha256'].items():
        assert digest(path/file)==expected,file
    assert {p.name for p in path.glob('*.safetensors')}=={k for k in profile['sha256'] if k.endswith('.safetensors')}
    import mlx.core as mx
    from mlx_lm.utils import load_model
    from transformers import AutoTokenizer
    start=clock()
    spec=importlib.util.spec_from_file_location('local_td',path/'src/tdecision_adapter.py')
    api=importlib.util.module_from_spec(spec)
    spec.loader.exec_module(api)
    client=object.__new__(api.TDecisionClient)
    new=read(path/'new256-profile.json')
    assert new['status']=='verified' and new['contract_id']=='oss-new256-ascii-v1'
    assert list(api.LABELS)==new['labels']
    client.model=profile['repo']
    client.token_ids=new['token_ids']
    client.tokenizer=AutoTokenizer.from_pretrained(path,local_files_only=True)
    client.processor=None
    client._vllm=client._llama=False
    client._tokenizer_lock=Lock()
    mx.set_cache_limit(1<<30)
    net=load_model(path)[0]
    net.eval()
    lm=net.language_model
    cfg=read(path/'config.json')['text_config']
    assert not lm.args.tie_word_embeddings and cfg['is_causal'] is False
    assert ['linear_attention' if l.is_linear else 'full_attention' for l in lm.model.layers]==cfg['layer_types']
    mx.eval(net.parameters())
    assert lm.model.embed_tokens.weight.dtype==mx.bfloat16
    assert lm.lm_head.weight.dtype==(mx.bfloat16 if size=='9' else mx.float32)
    meta=dict(repo=client.model,revision=profile['revision'],load_s=clock()-start,
              machine=subprocess.check_output(['sysctl','-n','machdep.cpu.brand_string'],text=True).strip(),
              memory=int(subprocess.check_output(['sysctl','-n','hw.memsize'])),
              backend=str(mx.default_device()),dtype=str(lm.model.embed_tokens.weight.dtype),
              head=str(lm.lm_head.weight.dtype),
              versions={k:version(k) for k in ('mlx','mlx-lm','transformers')})

    def score(rows):
        begin=clock()
        plans=[client._plan(r[1]) for r in rows]
        ids=[p['input_ids'][0] for p,_ in plans]
        labs=[p['token_ids_logprob'][0] for p,_ in plans]
        lengths=[len(x) for x in ids]
        assert lengths==[r[2] for r in rows]
        width=max(lengths)
        batch=len(rows)
        before_gpu=clock()
        lens=mx.array(lengths)
        h=lm.model.embed_tokens(mx.array([x+[0]*(width-len(x)) for x in ids]))
        # No causal triangle in full attention. Right padding only, never cached.
        valid=mx.arange(width)[None,:]<lens[:,None]
        mask=valid[:,None,None,:] if min(lengths)<width else None
        for layer in lm.model.layers:
            # Recurrent linear layers cannot read future padding.
            h=layer(h,mask=None if layer.is_linear else mask,cache=None)
        last=h[mx.arange(batch),lens-1][:,None,:] if mask is not None else h[:,-1:,:]
        z=lm.lm_head(lm.model.norm(last))[:,0,:].astype(mx.float32)
        count=max(map(len,labs))
        indices=mx.array([x+[0]*(count-len(x)) for x in labs])
        values=(mx.take_along_axis(z,indices,axis=1)-mx.logsumexp(z,axis=-1,keepdims=True)).tolist()
        decoded=clock()
        out=[]
        for i,(p,plan) in enumerate(plans):
            row=dict(meta_info=dict(prompt_tokens=lengths[i],output_token_ids_logprobs=[
                [[v,idx] for v,idx in zip(values[i],labs[i])]]))
            ans=client._answer(p,plan,[row])['answers']['contact']
            opts=rows[i][1]['questions']['contact']['criteria']
            out.append((list(opts).index(ans['choice']),[ans['probabilities'][k] for k in opts]))
        return out,(before_gpu-begin,decoded-before_gpu,clock()-decoded)
    return score,meta,mx
