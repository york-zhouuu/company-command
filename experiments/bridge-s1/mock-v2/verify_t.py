"""Independent Transformers CPU forward on original order; never rescore from it."""
import sys
from pathlib import Path
from run import cards, lines, read, request, OUT, HERE, dump, bench
import torch
from transformers import AutoTokenizer, Qwen3_5ForConditionalGeneration

def verify(root):
    assert read(HERE/'lock.json')['bench.py']==bench.digest(HERE.parent/'bench.py')
    bench.verify(root,'t')
    path=root/'t'
    spec=bench.importlib.util.spec_from_file_location('adapter',path/'src/tdecision_adapter.py')
    api=bench.importlib.util.module_from_spec(spec)
    spec.loader.exec_module(api)
    client=object.__new__(api.TDecisionClient)
    client.model=bench.WEIGHTS['t']['repo']
    client.token_ids=read(path/'new256-profile.json')['token_ids']
    client.tokenizer=AutoTokenizer.from_pretrained(path,local_files_only=True)
    client.processor=None
    client._vllm=client._llama=False
    client._tokenizer_lock=bench.Lock()
    torch.set_num_threads(5)
    model=Qwen3_5ForConditionalGeneration.from_pretrained(
        path,local_files_only=True,dtype=torch.bfloat16,attn_implementation='eager').eval()
    assert model.config.text_config.is_causal is False
    index,_=cards()
    observed=[]
    with torch.inference_mode():
        for r in lines(OUT/'t.jsonl')[1:]:
            if r['phase']!='main':continue
            payload,_=client._plan(request(index[r['id']],r['order']))
            ids=payload['input_ids']
            assert len(ids[0])==r['tokens']
            labels=payload['token_ids_logprob'][0]
            z=model(input_ids=torch.tensor(ids),logits_to_keep=1,use_cache=False)
            probs=torch.softmax(z.logits[0,-1,labels].float(),-1).tolist()
            scores=dict(zip(r['order'],probs,strict=True))
            pick=max(scores,key=scores.get)
            observed.append(dict(id=r['id'],pick=pick,mlx=r['pick'],scores=scores,
                delta=max(abs(scores[k]-r['scores'][k]) for k in scores)))
    assert len(observed)==len(index)
    dump(OUT/'t-cpu.json',observed)
    print('same',sum(r['pick']==r['mlx'] for r in observed),'/',len(index),'max delta',max(r['delta'] for r in observed))
if __name__=='__main__':verify(Path(sys.argv[1]))
