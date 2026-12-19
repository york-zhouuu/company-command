"""Offline MLX inference. One prefill, no generation, sampling or fine-tuning."""
import hashlib
import json
import os
from pathlib import Path
import re
import sys
import zipfile

os.environ.update(HF_HUB_OFFLINE="1", HF_HUB_DISABLE_TELEMETRY="1", TOKENIZERS_PARALLELISM="false")
import mlx.core as mx
from mlx.utils import tree_flatten
from mlx_lm.models import qwen3_5
from mlx_lm.utils import load_model
import numpy as np
from tokenizers import Tokenizer
from transformers import AutoTokenizer

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent/"zero-hour-dispatch"))
from backend import Engine
from local import Nano

def checked(root, name):
    directory = root/name
    files = json.loads((HERE/"weights.json").read_text())[name]
    for f, digest in files.items():
        with (directory/f).open("rb") as stream:
            assert hashlib.file_digest(stream, "sha256").hexdigest() == digest, f
    assert {p.name for p in directory.glob("*.safetensors")} == {n for n in files if n.endswith(".safetensors")}
    return directory

def kev(root):
    base = checked(root, "Qwen/Qwen3.5-0.8B-Base")
    folder = checked(root, "jaredpalmer/kev-0.8b")
    net = load_model(base)[0]
    cfg = json.loads((folder/"adapter_config.json").read_text())
    assert not cfg.get("use_rslora") and not cfg.get("trainable_token_indices")
    weights = mx.load(str(folder/"adapter_model.safetensors"))
    params = dict(tree_flatten(net.parameters()))
    merged = {}
    for name, a in weights.items():
        if not name.endswith(".lora_A.weight"):
            continue
        target = name.removesuffix(".lora_A.weight").replace("base_model.model.", "language_model.model.", 1)+".weight"
        b = weights[name.replace(".lora_A.", ".lora_B.")]
        w = params[target]
        delta = b.astype(mx.float32) @ a.astype(mx.float32)
        merged[target] = (w.astype(mx.float32)+delta*(cfg["lora_alpha"]/cfg["r"])).astype(w.dtype)
        mx.eval(merged[target])
    assert 2*len(merged) == len(weights) == 372
    net.load_weights(list(merged.items()), strict=False)
    net.eval()
    # Only the pinned file layout. Read raw float32 buffers, never deserialize pickle.
    with zipfile.ZipFile(folder/"head.pt") as z:
        assert z.read("head/byteorder") == b"little"
        qw, qb, kw, kb = [mx.array(np.frombuffer(z.read("head/data/"+str(i)), "<f4").reshape(shape))
                          for i, shape in enumerate([(256,1024), (256,), (256,1024), (256,)])]
    tok = Tokenizer.from_file(str(folder/"tokenizer.json"))
    markers = [tok.token_to_id("<|"+x+"|>") for x in ("fim_prefix","fim_middle","box_start","box_end","fim_suffix")]
    assert len(set(markers)) == 5 and None not in markers
    state, question, start, stop, decide = markers
    def encode(s):
        s = re.sub(r"<\|([A-Za-z0-9_]+)\|>", r"<¦\1¦>", s)
        return tok.encode(s, add_special_tokens=False).ids
    def score(s, q, opts):
        ids = [state]+encode(s)+[question]+encode(q)
        ends = []
        for letter, desc in opts.items():
            ids.extend([start]+encode(letter+": "+desc)+[stop])
            ends.append(len(ids)-1)
        ids.append(decide)
        assert len(ids) <= 8192
        h = net.language_model.model(mx.array([ids]))[0,mx.array([len(ids)-1]+ends)].astype(mx.float32)
        logits = ((h[1:] @ kw.T + kb) @ (qw @ h[0] + qb)) / (16 * 2.3510958125672174)
        return mx.softmax(logits).tolist(), len(ids)
    return score

def letter(key, root):
    if key == "zh":
        path = checked(root, "quincyqiang/chinese-decision-0.8b")
        config = json.loads((path/"config.json").read_text())
        choice = json.loads((path/"decision_config.json").read_text())
        net = qwen3_5.Model(qwen3_5.ModelArgs.from_dict(config))
        net.load_weights(list(net.sanitize(mx.load(str(path/"model.safetensors"))).items()), strict=True)
        net.eval()
        tok = AutoTokenizer.from_pretrained(path, local_files_only=True)
        def render(msg):
            prompt = tok.apply_chat_template(msg, tokenize=False, add_generation_prompt=True, enable_thinking=False)
            return tok.encode(prompt, add_special_tokens=False)
        temp = choice["temperature"]
        assert net.language_model.args.tie_word_embeddings
    else:
        e = Engine(key, root/key)
        net, tok, render, temp = e.model, e.tok, e.render, 1.
        assert net.language_model.tie_word_embeddings
    labels = [tok.encode(a, add_special_tokens=False) for a in "ABCDEFG"]
    assert all(len(j)==1 for j in labels)
    def score(s, q, opts):
        menu = "\n".join(f"{a}: {i} — {v}" if key=="zh" else f"{a}: {v}"
                         for i,(a,v) in enumerate(opts.items()))
        content = f"待判断的上下文：\n{s}\n\n问题：\n{q}\n\n候选项：\n{menu}\n只返回候选项对应的字母。"
        ids = render([dict(role="user",content=content)])
        assert len(ids) <= 16384
        # Last-position LM projection. The Gemma soft cap is applied after projection.
        lm = net.language_model
        hidden = lm.model(mx.array([ids]))[0,-1]
        logits = lm.model.embed_tokens.as_linear(hidden)
        logits = logits[mx.array([v[0] for v in labels[:len(opts)]])]
        cap = getattr(lm,"final_logit_softcapping",None)
        if cap:
            logits = mx.tanh(logits/cap)*cap
        return mx.softmax(logits.astype(mx.float32)/temp).tolist(), len(ids)
    return score

def reranker(root):
    e = Engine("rr", root/"rr")
    labels = [e.tok.encode(k, add_special_tokens=False) for k in ("no","yes")]
    assert all(len(v)==1 for v in labels)
    def score(s,q,opts):
        # Batch the real excerpts. The last slot can be anywhere in the menu.
        real = [a for a,v in opts.items() if v != SKIP]
        def tokens(a):
            msgs = [dict(role="system",content=q.split("若没有")[0]),
                    dict(role="query",content=s),dict(role="document",content=opts[a])]
            return e.render(msgs)
        rows = [tokens(k) for k in real]
        width = max(map(len,rows))
        x = mx.array([r+[0]*(width-len(r)) for r in rows])
        h = e.model.model(x)[mx.arange(len(rows)),mx.array([len(r)-1 for r in rows])]
        z = e.model.model.embed_tokens.as_linear(h)[:,mx.array([v[0] for v in labels])]
        yes = mx.softmax(z.astype(mx.float32),axis=-1)[:,1].tolist()
        scores = dict(zip(real,yes))
        return [scores.get(k,0.5) for k in opts], sum(map(len,rows))
    return score

SKIP = "不补充，保留未知"
def load(key, root):
    mx.set_cache_limit(1<<30)
    if key == "kev":
        return kev(root)
    if key == "rr":
        return reranker(root)
    if key == "nano":
        e = Nano(root/key)
        def score(s,q,opts):
            result = e.choose(dict(state=s,instructions=q,criteria=opts))
            return list(result["relative"].values()),result["input_tokens"]
        return score
    return letter(key,root)
