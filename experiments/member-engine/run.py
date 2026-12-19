"""One model per process, all requests serialized. Prints a complete JSONL stream."""
from pathlib import Path
import hashlib
from importlib.metadata import version
import json
import random
import sys
import time

from scenarios import HERE, STATION, orders, cases, chain_input, SKIP
import models
from models import load, mx

def timing():
    return time.perf_counter_ns()

def write(file,obj):
    print(json.dumps(obj,ensure_ascii=False,separators=(",",":")),file=file,flush=True)

def main(key, directory, output):
    assert SKIP == models.SKIP
    score = load(key, directory)
    requests = list(cases())
    if key=="rr":
        requests = [t for t in requests if t["group"].startswith("B3")]
    mx.synchronize()
    # Unrelated warmups, including the empty-evidence slot.
    for _ in range(3):
        score("我有一本书。","手上有什么？",dict(A="一支笔",B="一本书",C=SKIP))
    mx.synchronize()
    tasks = [(t,i,o) for t in requests for i,o in enumerate(orders(t["menu"]))]
    random.Random(241).shuffle(tasks)
    started = timing()
    out = {}
    with output.open("w") as f:
        write(f,dict(model=key,device=mx.device_info(),
                    versions={n:version(n) for n in ["mlx","mlx-lm","transformers","tokenizers"]},
                    inputs=hashlib.sha256(json.dumps(requests,ensure_ascii=False).encode()).hexdigest(),
                    sources={n:hashlib.sha256((HERE/n).read_bytes()).hexdigest()
                             for n in ["scenarios.py","station.json","models.py","run.py","weights.json","export.gd"]}))
        def attempt(t, i, order, state, group):
            opts = dict(zip("ABCDEFG",[t["menu"][j] for j in order]))
            mx.synchronize()
            mx.reset_peak_memory()
            begin = timing()
            scores, length = score(state,t["question"],opts)
            mx.synchronize()
            duration = (timing()-begin)/1e6
            assert len(scores)==len(opts) and all(0<=v<=1 for v in scores)
            chosen = order[scores.index(max(scores))]
            r = dict(group=group,id=t["id"],n=i,order=order,pick=chosen,
                     scores=[round(j,7) for j in scores],ms=round(duration,3),
                     tokens=length,peakMB=round(mx.get_peak_memory()/1e6))
            write(f,r)
            out[group,t["id"],i]=r
        for t,i,o in tasks:
            attempt(t,i,o,t["state"],t["group"])
        # Additional real calls when the upstream excerpt differs, even when
        # the gold was "unknown". Only the returned quote enters the next call.
        if key!="rr":
            for t in requests:
                if t["group"]!="C3-battle":
                    continue
                b = next(b for b in requests if b["group"]=="B3-battle" and b["id"]==t["id"])
                for i,o in enumerate(orders(t["menu"])):
                    r = out["B3-battle",b["id"],i%len(orders(b["menu"]))]
                    if r["pick"]!=b["gold"]:
                        attempt(t,i,o,chain_input(t,b["menu"][r["pick"]]),"chain")
        print(key,len(out),"requests",round((timing()-started)/1e9,1),"s",flush=True)

if __name__=="__main__":
    main(sys.argv[1],Path(sys.argv[2]),Path(sys.argv[3]))
