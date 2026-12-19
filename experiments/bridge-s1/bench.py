"""Only local, publisher-specific, closed-set decision checkpoints. No training."""
from pathlib import Path
import argparse, os, sys, json, hashlib, random, time, math, resource, tempfile
from threading import Lock
from importlib.metadata import version
import importlib.util
from capture import digest
from freeze import encode, ROOT

os.environ.update(HF_HUB_DISABLE_TELEMETRY="1",HF_HUB_OFFLINE="1",TRANSFORMERS_OFFLINE="1",
                  TOKENIZERS_PARALLELISM="false",HF_HUB_DISABLE_PROGRESS_BARS="1")
DATA=ROOT/"golden"
WEIGHTS=json.loads((ROOT/'weights.json').read_text())
def verify(root,key):
    for k in ([key,'q'] if key=='v1' else [key]):
        folder=root/k
        expected=WEIGHTS[k]['sha256']
        for name,sha in expected.items():
            with (folder/name).open("rb") as stream:
                assert hashlib.file_digest(stream,'sha256').hexdigest()==sha,name
        assert {p.relative_to(folder).as_posix() for p in folder.rglob('*.safetensors')}=={
            n for n in expected if n.endswith('.safetensors')}
    if key=='v1':
        assert json.loads((root/key/'provenance.json').read_text())['base_model_revision']==WEIGHTS['q']['revision']

def neutral():
    return dict(state="I want my payment fixed.",questions={"contact":dict(
        type="choice",instructions="Who can fix this?",criteria=dict(billing=None,sales=None,delivery=None))})

def strands(root,key):
    import torch
    torch.set_num_threads(4)
    if key=='v1':
        from strands_decider.mlx_engine import load_mlx_engine
        from strands_decider.schema import SystemOneRequest as Request
        engine=load_mlx_engine(str(root/key))
        backend="strands-decider MLX BF16 + fp32 pointer"
    else:
        from strands_decider.decision import load_decision_engine
        from strands_decider.core import Request
        engine=load_decision_engine(str(root/key),device="mps")
        backend="strands-decider PyTorch MPS BF16 prefix_bidir"
    def score(req):
        out=engine.evaluate(Request.model_validate(req))
        ans=out.answers['contact']
        return ans.choice,ans.probabilities,out.usage.input_tokens
    def check():
        if key=='v1':
            # Manufacturer's example, restricted to its one choice question.
            req=neutral()
            req.update(state='Help! My payouts have been failing for 3 days! ')
            req['questions']['contact'].update(instructions="Which team should handle this?",
                                                criteria=dict(billing=None,sales=None,retail=None))
            pick,probs,n=score(req)
            assert pick=='billing' and n<4096
            return dict(example=pick,confidence=(3*probs[pick]-1)/2,reference_top='billing')
        # Golden vectors shipped by the publisher, kept outside the game sample.
        from strands_decider.core import render
        checks=[]
        for idx,l in enumerate((root/key/'golden_vectors.jsonl').open()):
            r=json.loads(l)
            if r['images'] or len(r['state_ids'])>500:continue
            for name,value in r['request']['questions'].items():
                if value.get('type')!='choice': continue
                raw=dict(state=r['request']['state'],questions=dict(contact=value))
                obj=Request.model_validate(raw)
                part=render(obj,engine.tokenizer,max_length=engine.max_length)
                expected=r['questions'][name]
                assert list(part.state_ids)==r['state_ids']
                assert list(part.questions['contact'].question_ids)==expected['question_ids']
                pick,probs,_=score(raw)
                values=expected['probabilities']
                keys=list(value['criteria'])
                assert len(keys)==len(values)
                gap=max(abs(probs[k]-v)for k,v in zip(keys,values))
                ref=keys[values.index(max(values))]
                assert ref==pick and gap<0.07,(idx,gap,ref,pick)
                checks.append(dict(vector=idx,question=name,reference=ref,pick=pick,max_delta=gap))
                break
            if len(checks)==3:break
        assert len(checks)==3
        return checks
    return score,check,backend,getattr(engine,"close",lambda:None)

def tdecision(root):
    # The official adapter's label and prompt contract, without its HTTP transport.
    # The exact source must match the pinned SHA256 before this function is called.
    import mlx.core as mx
    from mlx_lm.utils import load_model
    from transformers import AutoTokenizer
    path=root/'t'
    spec=importlib.util.spec_from_file_location('tdecision',path/'src/tdecision_adapter.py')
    api=importlib.util.module_from_spec(spec)
    spec.loader.exec_module(api)
    client=object.__new__(api.TDecisionClient)
    profile=json.loads((path/'new256-profile.json').read_text())
    assert profile['status']=='verified' and profile['contract_id']=='oss-new256-ascii-v1'
    assert list(api.LABELS)==profile['labels']
    client.model=WEIGHTS['t']['repo']
    client.token_ids=profile['token_ids']
    client.tokenizer=AutoTokenizer.from_pretrained(path,local_files_only=True)
    client.processor=None
    client._vllm=client._llama=False
    client._tokenizer_lock=Lock()
    mx.set_cache_limit(1<<30)
    net=load_model(path)[0]
    net.eval()
    lm=net.language_model
    assert not lm.args.tie_word_embeddings
    cfg=json.loads((path/'config.json').read_text())['text_config']
    assert cfg['is_causal'] is False
    assert ['linear_attention' if layer.is_linear else 'full_attention' for layer in lm.model.layers]==cfg['layer_types']
    mx.eval(net.parameters())
    def score(req):
        payload,plans=client._plan(req)
        [ids]=payload['input_ids']
        [labels]=payload['token_ids_logprob']
        assert len(ids)<262144
        # T-Decision sees the entire single unpadded prompt in each full
        # attention layer. Stock MLX-LM would install a triangular mask.
        # DeltaNet is recurrent internally and stays causal without padding.
        h=lm.model.embed_tokens(mx.array([ids]))
        for layer in lm.model.layers:
            h=layer(h,mask=None,cache=None)
        h=lm.model.norm(h[:,-1:,:])
        logits=lm.lm_head(h)[0,0].astype(mx.float32)
        vals=(logits[mx.array(labels)]-mx.logsumexp(logits)).tolist()
        row=dict(meta_info=dict(prompt_tokens=len(ids),output_token_ids_logprobs=[
            [[v,label] for v,label in zip(vals,labels)]]))
        result=client._answer(payload,plans,[row])
        ans=result['answers']['contact']
        return ans['choice'],ans['probabilities'],len(ids)
    def check():
        # Independent text forward on the same official tensors. No game labels.
        import torch
        from transformers import Qwen3_5ForConditionalGeneration
        torch.set_num_threads(5)
        reference=Qwen3_5ForConditionalGeneration.from_pretrained(
            path,local_files_only=True,dtype=torch.bfloat16,attn_implementation="eager").eval()
        checks=[]
        for topic in ["I want my payment fixed.","The parcel has not arrived."]:
            req=neutral()
            req['state']=topic
            payload,_=client._plan(req)
            pick,probs,n=score(req)
            labels=payload['token_ids_logprob'][0]
            with torch.inference_mode():
                z=reference(input_ids=torch.tensor(payload['input_ids']),logits_to_keep=1,use_cache=False)
                ref=torch.softmax(z.logits[0,-1,labels].float(),-1).tolist()
            keys=list(req['questions']['contact']['criteria'])
            best=keys[ref.index(max(ref))]
            gap=max(abs(probs[k]-v)for k,v in zip(keys,ref))
            assert best==pick and gap<0.1,(gap,probs,ref)
            checks.append(dict(reference=best,pick=pick,max_delta=gap))
        return checks
    return score,check,"T-Decision official New256 adapter + MLX BF16 bidirectional full attention",lambda:None

def timer(t):
    return round((time.perf_counter()-t)*1000,3)
def rss():
    return round(resource.getrusage(resource.RUSAGE_SELF).ru_maxrss/2**20,1)
def run(key,root,output,test_only):
    lock=json.loads((DATA/'lock.json').read_text())
    pair=ROOT/'paired'
    extra=json.loads((pair/'lock.json').read_text())
    for folder,manifest in [(DATA,lock),(pair,extra)]:
        for name,h in manifest['hashes'].items(): assert digest(folder/name)==h
        for name,h in manifest['sources'].items(): assert digest(ROOT/name)==h
    verify(root,key)
    print('verified',key,flush=True)
    start=time.perf_counter()
    score,check,backend,close=tdecision(root) if key=='t' else strands(root,key)
    load_time=timer(start)
    start=time.perf_counter()
    score(neutral())
    first=timer(start)
    print(key,backend,load_time,first,flush=True)
    assert rss()<24576
    if test_only:
        result=check()
        print(key,'reference',result,flush=True)
        output.write_text(json.dumps(dict(check=result,backend=backend,revision=WEIGHTS[key]['revision'],
            bench=digest(ROOT/'bench.py')),ensure_ascii=False,indent=2)+'\n')
        close()
        return
    audit=json.loads((output.parent/(key+'-check.json')).read_text())
    assert audit['revision']==WEIGHTS[key]['revision'] and audit['backend']==backend and audit['bench']==digest(ROOT/'bench.py')
    requests=[]
    for raw in ((DATA/'requests.jsonl').read_text()+(pair/'requests.jsonl').read_text()).splitlines():
        for order in ('original','reverse'):
            row=json.loads(raw)
            req=row['request']
            q=req['questions']['contact']
            if order=='reverse':
                q['criteria']=dict(reversed(list(q['criteria'].items())))
            requests.append((row['id'],order,req))
    random.Random(1219).shuffle(requests)
    for _ in range(3):score(neutral())
    meta=dict(model=key,revision=WEIGHTS[key]['revision'],backend=backend,load_ms=load_time,first_ms=first,
              packages={n:version(n) for n in ["strands-decider","mlx","mlx-lm","torch","transformers","tokenizers"]},
              request_hash=lock['hashes']['requests.jsonl'],bench=digest(ROOT/'bench.py'),
              paired_hash=extra['hashes']['requests.jsonl'],weights=digest(ROOT/'weights.json'))
    with output.open('w')as fd:
        print(encode(meta),file=fd,flush=True)
        for i,(ident,order,req) in enumerate(requests):
            options=list(req['questions']['contact']['criteria'])
            start=time.perf_counter()
            pick,probs,tokens=score(req)
            ms=timer(start)
            assert pick in options and list(probs)==options and abs(sum(probs.values())-1)<.001
            assert max(probs.values())-probs[pick]<1e-5
            assert rss()<24576
            r=dict(id=ident,order=order,pick=pick,scores=probs,ms=ms,tokens=tokens,rss_MiB=rss())
            print(encode(r),file=fd,flush=True)
            if i%20==0:print(key,i+1,ms,rss(),flush=True)
    close()

if __name__=='__main__':
    parser=argparse.ArgumentParser()
    parser.add_argument('key',choices=['v1','v2','t'])
    parser.add_argument('cache',type=Path)
    parser.add_argument('output',type=Path)
    parser.add_argument('--check',action='store_true')
    args=parser.parse_args()
    root=args.cache.resolve()
    with tempfile.TemporaryDirectory() as hf:
        if args.key=='v1':
            snap=Path(hf)/'models--Qwen--Qwen3.5-2B-Base'/'snapshots'/WEIGHTS['q']['revision']
            snap.parent.mkdir(parents=True)
            snap.symlink_to(root/'q',target_is_directory=True)
        os.environ['HF_HUB_CACHE']=hf
        run(args.key,root,args.output,args.check)
