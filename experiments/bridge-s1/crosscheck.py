"""Diagnostic after freezing MLX results. CPU reference is not a second attempt."""
from bench import verify, ROOT, Lock, importlib, WEIGHTS
from analyze import rows, read, OUT, dump, ranks
from pathlib import Path
import sys, json, torch
from transformers import AutoTokenizer, Qwen3_5ForConditionalGeneration

def main(root):
    verify(root,'t')
    path=root/'t'
    spec=importlib.util.spec_from_file_location('adapter',path/'src/tdecision_adapter.py')
    api=importlib.util.module_from_spec(spec)
    spec.loader.exec_module(api)
    c=object.__new__(api.TDecisionClient)
    c.model=WEIGHTS['t']['repo']
    c.token_ids=read(path/'new256-profile.json')['token_ids']
    c.tokenizer=AutoTokenizer.from_pretrained(path,local_files_only=True)
    c.processor=None
    c._vllm=c._llama=False
    c._tokenizer_lock=Lock()
    torch.set_num_threads(5)
    ref=Qwen3_5ForConditionalGeneration.from_pretrained(
        path,local_files_only=True,dtype=torch.bfloat16,attn_implementation='eager').eval()
    req={r['id']:r['request'] for folder in ['golden','paired'] for r in rows(ROOT/folder/'requests.jsonl')}
    preds=rows(OUT/'t.jsonl')[1:]
    # One canonical example per menu size, every primary mismatch, and
    # the same two instants under swapped identities. Always test both orders.
    keys={k['id']:k for k in rows(ROOT/'golden/key.jsonl')}
    subset={next(i for i in keys if len(req[i]['questions']['contact']['criteria'])==n) for n in range(2,6)}
    subset.update(r['id'] for r in preds if r['id'] in keys and r['pick'] not in keys[r['id']]['accepted'])
    subset.update(['P01','P02','P03','P04'])
    preds=[r for r in preds if r['id'] in subset]
    print('checking',len(preds),sorted(subset),flush=True)
    assert ref.config.text_config.is_causal is False and len(preds)==2*len(subset)
    results=[]
    with torch.inference_mode():
        for r in preds:
            obj=json.loads(json.dumps(req[r['id']]))
            obj['questions']['contact']['criteria']=dict.fromkeys(r['scores'])
            payload,_=c._plan(obj)
            labels=payload['token_ids_logprob'][0]
            ids=payload['input_ids']
            assert len(ids[0])==r['tokens']
            z=ref(input_ids=torch.tensor(ids),logits_to_keep=1,use_cache=False)
            probs=torch.softmax(z.logits[0,-1,labels].float(),-1).tolist()
            scores=dict(zip(r['scores'],probs,strict=True))
            top=max(scores,key=scores.get)
            results.append(dict(id=r['id'],order=r['order'],pick=top,scores=scores,mlx=r['pick'],
                          delta=max(abs(scores[k]-p) for k,p in r['scores'].items())))
            if len(results)%10==0:print(len(results),flush=True)
    print('same',sum(r['pick']==r['mlx'] for r in results),'of',len(results),ranks([r['delta'] for r in results]))
    dump(OUT/'t-cpu.json',results)
if __name__=='__main__':main(Path(sys.argv[1]))
