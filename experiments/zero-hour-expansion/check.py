"""Offline audit. No inference packages or model files required."""
from collections import Counter
import sys
import math
from previous import SMALL,prior_sources
from wargame import PAIR,pair_sources
from evaluate import (BASELINES,source_hashes,score,META)
from arena import (ROOT,CONTEXT,INCIDENTS,SCENES,tasks,fresh,control,messages,
                   normalize,grade,continuation,run_cycle,instruct,signature)
import json

PRIOR=BASELINES+SMALL
KEYS=("g2","g4","g12","q2","q","q9","m2","m15","lfm","base8","dip","qlm","war","nano")
def read(path):
    return json.loads(path.read_text())

def lines(path):
    return [json.loads(line) for line in path.read_text().splitlines()]

def fixtures():
    data={i:(c,m) for i,c,m in tasks()}
    assert len(data)==122 and len(list(control()))==36
    assert lines(ROOT/"fixtures/input.jsonl")==[dict(id=i,messages=m) for i,(c,m) in data.items()]
    assert lines(ROOT/"fixtures/answers.jsonl")==[dict(id=i,accepted=list(c.good),sources=list(c.sources),seconds=c.budget)
                                                   for i,(c,m) in data.items()]
    assert lines(ROOT/"fixtures/choices.jsonl")==[dict(id=i,item=x,messages=messages(x),labels=l)
                                                   for i,c,x,l in control()]
    assert read(ROOT/"fixtures/last-seat.json")==[m for i,c,m in fresh() if i.startswith("station0/seat")]
    for f in ("inputs","ready","linked"):
        for r in lines(CONTEXT/"fixtures"/(f+".jsonl")):
            if r["id"] in data:
                assert data[r["id"]][1]==r["messages"]
    # 3 possible facts, 3 answer slots, 3 rotations. Only the delivered receipt changes.
    for s in INCIDENTS:
        counts=Counter()
        for order in range(3):
            a=[data[f"station{order}/{s.key}{j}"][0] for j in range(3)]
            assert len({x.good for x in a})==3 and all(x.menu==a[0].menu for x in a)
            assert len({x.memory for x in a})==1
            for j,c in enumerate(a):
                assert c.brief.count(s.variants[j])==1
                assert all(v not in c.brief for v in s.variants if v!=s.variants[j])
                assert c.brief.replace(s.variants[j],s.variants[0])==a[0].brief
                counts[j,list(c.menu).index(c.good[0])]+=1
        assert len(counts)==9 and set(counts.values())=={1}
    return data

def response(r):
    assert 0<r["output_tokens"]<=128 and 0<r["first_ms"]<=r["ms"]
    assert r["input_tokens"]>0 and r["peak_gb"]>0
    assert normalize(dict(raw=r["wire_raw"]))["raw"]==r["raw"]

def check(k,data):
    folder=ROOT/"results"/k
    cfg=read(folder/"config.json")
    assert cfg["key"]==k and not cfg["training"]
    assert cfg["sources"]==(prior_sources() if k in SMALL else pair_sources() if k in PAIR else source_hashes())
    if k in SMALL:assert cfg["sha256"]==read(CONTEXT/"snapshots.json")[k]["sha256"]
    elif k in PAIR:
        assert cfg["metadata"]==PAIR[k] and cfg["base"]==PAIR["qlm"]
        assert cfg["backend"]=="mlx_lm" and cfg["bits"]==4
        for f in ("chat_template.jinja","tokenizer.json"):
            assert PAIR["war"]["sha256"][f]==PAIR["qlm"]["sha256"][f]
        audit=read(ROOT/"tensor-comparison.json")
        assert audit["different"]==len(set(audit["changed"]))==93
        assert audit["text_tensors"]==924 and audit["base_only"]==297
        assert Counter(x.split('.')[3] for x in audit["changed"])==audit["layers"]=={"28":24,"29":24,"30":24,"31":21}
    else:assert cfg["metadata"]==META[k]
    if k=="dip":
        assert cfg["adapter_projections"]==216
        assert cfg["base"]==read(ROOT/"results/base8/config.json")["base"]
    n=0
    choices=lines(folder/"choices.jsonl")
    for (i,c,item,labels),r in zip(control(),choices,strict=True):
        assert r["id"]==i and r["input_hash"]==signature(item)
        reply=r["reply"]
        rel=reply["relative"]
        assert set(rel)==set(labels) and abs(sum(rel.values())-1)<1e-5
        assert all(0<=prob<=1 and math.isfinite(prob) for prob in rel.values())
        assert max(rel,key=rel.get)==reply["choice"]
        assert labels[reply["choice"]]==r["op"]
        assert (r["op"] in c.good)==r["correct"]
        assert 0<reply["ms"] and r["in_time"]==(round(reply["ms"])+80<c.budget*1000)
        n+=1
    if k!="nano":
        answers=lines(folder/"answers.jsonl")
        assert [r["id"] for r in answers]==[i for i in data if k not in PRIOR or i.startswith("station")]
        if k=="qlm" and (ROOT/"results/war/answers.jsonl").exists():
            reference=lines(ROOT/"results/war/answers.jsonl")
            assert [(r["id"],r["reply"]["prompt_sha256"],r["reply"]["input_tokens"]) for r in answers]==[
                (r["id"],r["reply"]["prompt_sha256"],r["reply"]["input_tokens"]) for r in reference]
        for row in answers:
            c,m=data[row["id"]]
            assert row["input_hash"]==signature(m)
            response(row["reply"])
            assert row["score"]==score(c,row["reply"])
            n+=1
            if not row["id"].startswith("missing/"):continue
            s=next(s for s in SCENES if s.code+"-?"==c.key)
            eligible=row["score"]["op"]=="READ" and row["reply"]["ms"]+80<c.budget*1000
            assert len(row["follow"])==(2 if eligible else 0)
            for side,v in enumerate(row["follow"]):
                nxt,wire=continuation(s,side,m,row["reply"]["raw"])
                assert v["messages"]==wire and v["id"]==nxt.key
                response(v["reply"])
                assert v["score"]==grade(nxt,v["reply"])
                total=round(row["reply"]["ms"]+80+v["reply"]["ms"]+80,2)
                assert total==v["total_ms"]
                assert v["passed"]==(row["score"]["source"] and v["score"]["joint"] and total<c.budget*1000)
                n+=1
    if k not in PRIOR and k!="nano":
        for letter in "AB":
            story=read(folder/f"cycle-{letter}.json")
            it=iter(story["steps"])
            def replay(m,c):
                step=next(it)
                assert step["result"]["sent"]==instruct(m)
                response(step["result"])
                return step["result"]
            assert run_cycle(replay,variant=letter=="B")==story
            w=story["world"]
            assert w["待救者死亡"]+w["带回伤员"]==6
            assert w["渡口脱险"]+w["渡口未救出"]==7
            n+=len(story["steps"])
    if k in PRIOR:
        cfg2=read(CONTEXT/"results"/k/"config.json")
        assert cfg2["packages"].items()<=cfg["packages"].items()
        assert cfg2["sha256"]==META.get(k,cfg).get("sha256")
        for file in ("scores","ready","linked"):
            for r in lines(CONTEXT/"results"/k/(file+".jsonl")):
                if r["id"] in data:
                    c,m=data[r["id"]]
                    assert r["input_hash"]==signature(m) and r["score"]==grade(c,r["reply"])
    print(k,n,"verified")
    return n

if __name__=="__main__":
    if not __debug__:raise RuntimeError("Run with assertions enabled")
    data=fixtures()
    print("total",sum(check(k,data) for k in sys.argv[1:] or KEYS))
