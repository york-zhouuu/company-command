"""Independent Transformers CPU forward on primary paths and narrow reversed margins; never rescore from it."""
import sys
from pathlib import Path
from play import RAW, old, bench, stamp
from run import lines, read, HERE, dump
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
    meta,*games=lines(RAW/'t.jsonl')
    assert meta['lock']==stamp()
    observed=[]
    with torch.inference_mode():
        for game in games:
            for d in game['decisions']:
                a,b=sorted(d['probs'])[-2:]
                if game['reverse'] and b-a>.01:
                    continue
                payload,_=client._plan(d['req'])
                ids=payload['input_ids']
                assert len(ids[0])==d['tokens']
                labels=payload['token_ids_logprob'][0]
                z=model(input_ids=torch.tensor(ids),logits_to_keep=1,use_cache=False)
                probs=torch.softmax(z.logits[0,-1,labels].float(),-1).tolist()
                scores=dict(zip(d['order'],probs,strict=True))
                top=[k for k,p in scores.items() if p==max(probs)]
                observed.append(dict(case=game['case'],turn=d['turn'],reverse=game['reverse'],
                                     cpu=top,mlx=d['pick'],scores=scores,
                                     delta=max(abs(x-y) for x,y in zip(d['probs'],probs))))
    dump(RAW/'t-cpu.json',dict(source=bench.digest(RAW/'t.jsonl'),observed=observed))
    print(len(observed),'max delta',max(r['delta'] for r in observed))
    print([r for r in observed if r['cpu']!=[r['mlx']]])
if __name__=='__main__':
    verify(Path(sys.argv[1]))
