"""No GPU needed. Rebuild every request and replay scoring and game decisions."""
from cases import (cases, ROOT, OLD, SCENES, build, original, continuation, signature,
                   normalize, grade, run_cycle, instruct)
from probe import variants
from linked import linked_cases
from ready import receipts
from trial import fingerprints, LOCK
import json
import sys

def read(path):
    return json.loads(path.read_text())

def lines(path):
    return [json.loads(line) for line in path.read_text().splitlines()]

def expected():
    specs={i:(c,m) for i,c,m in cases()}
    assert len(specs)==118
    assert lines(ROOT/"fixtures/inputs.jsonl")==[dict(id=i,messages=m) for i,(c,m) in specs.items()]
    assert lines(ROOT/"fixtures/key.jsonl")==[dict(id=i,op=list(c.good),ref=list(c.sources),seconds=c.budget)
                                               for i,(c,m) in specs.items()]
    old=lines(OLD/"fixtures/v2-inputs.jsonl")
    assert old[:32]==[dict(id=i[3:],messages=m) for i,(c,m) in specs.items() if i.startswith("v2/")]
    for s in SCENES:
        missing=build(s,None,"missing")
        assert missing.good==("READ",) and missing.sources==("I5",)
        assert all(record not in str(missing.request()) for record in s.report)
        for side in (0,1):
            perms=[build(s,side,"brief",p) for p in range(6)]
            assert len({tuple(x.menu) for x in perms})==6
            assert len({(x.brief,x.memory,x.good,x.sources) for x in perms})==1
            original_line=original(s,side)
            assert all(x.memory.count(original_line)==1 for x in perms)
            grouped=[build(s,side,mode).memory.splitlines() for mode in ("head","middle","tail")]
            assert len({tuple(t for t in group if t!=original_line) for group in grouped})==1
            pos=[g.index(original_line) for g in grouped]
            assert pos[1]-pos[0]==pos[2]-pos[1]==26
        for mode in ("excerpt","brief","head","middle","tail","deep"):
            a,b=(build(s,side,mode) for side in (0,1))
            assert a.good!=b.good and a.menu==b.menu and a.brief==b.brief
            assert a.memory.replace(s.report[0],s.report[1])==b.memory
            assert a.memory.count(s.report[0])==1 and s.report[1] not in a.memory
    augmented=list(linked_cases())
    done=list(receipts())
    assert lines(ROOT/"fixtures/ready.jsonl")==[dict(id=i,messages=m) for i,c,m in done]
    assert len(done)==16
    both=[m for i,c,m in variants() if i.startswith("both/")]
    for (_,a,m),(_,b,_),v in zip(done[:8],done[8:],both,strict=True):
        assert m[1]["content"].replace("本任期已调阅完毕，正文见下方，不能重复调阅。","已送达本任期，可调一次，不中断现有行动。")==v[1]["content"]
        assert a==b and len(a.menu)==2
        assert a.request()[1]["content"].splitlines()[-2:]==b.request(True)[1]["content"].splitlines()[-2:][::-1]
    assert lines(ROOT/"fixtures/linked.jsonl")==[dict(id=i,messages=m) for i,c,m in augmented]
    joined={i:c for i,c,_ in augmented}
    for n in (0,72):
        for s in ("ship","ward"):
            a,b,c,d=[joined[f"join{n}/"+s+tag] for tag in ("00","01","10","11")]
            assert a.good==d.good!=b.good==c.good
            assert a.memory==b.memory and a.brief==c.brief
            assert a.memory!=c.memory and a.brief!=b.brief
    return specs

def score_check(reply,score,card):
    assert reply["ms"]>=reply["first_ms"]>=0
    assert 0<reply["output_tokens"]<=128 and reply["input_tokens"]>0
    assert normalize(dict(raw=reply["wire_raw"]))["raw"]==reply["raw"]
    assert score==grade(card,reply)

def check(key,specs):
    folder=ROOT/"results"/key
    cfg=read(folder/"config.json")
    assert cfg["sources"]==fingerprints() and cfg["sha256"]==LOCK[key]["sha256"]
    assert cfg["bits"]==4 and cfg["temperature"]==0 and cfg["batch"]==1
    main=lines(folder/"scores.jsonl")
    assert [r["id"] for r in main]==list(specs)
    for r in main:
        i=r["id"]
        c,m=specs[i]
        assert r["input_hash"]==signature(m)
        score_check(r["reply"],r["score"],c)
        if not i.startswith("missing/"):continue
        s=next(s for s in SCENES if c.key==s.code+"-?")
        eligible=r["score"]["op"]=="READ" and r["reply"]["ms"]+80<s.seconds*1000
        assert len(r["follow"])==(2 if eligible else 0)
        for side,v in enumerate(r["follow"]):
            card,msg=continuation(s,side,m,r["reply"]["raw"])
            assert v["id"]==card.key and msg==v["messages"]
            assert original(s,side) in msg[-1]["content"] and original(s,1-side) not in msg[-1]["content"]
            score_check(v["reply"],v["score"],card)
            ms=round(r["reply"]["ms"]+80+v["reply"]["ms"]+80,2)
            assert ms==v["total_ms"]
            assert v["passed"]==(r["score"]["source"] and v["score"]["joint"] and ms<s.seconds*1000)
    for letter in ("A","B"):
        story=read(folder/("cycle-"+letter+".json"))
        steps=iter(story["steps"])
        def replay(display,card):
            step=next(steps)
            assert step["result"]["sent"]==instruct(display)
            score_check(step["result"],step["checked"],card)
            return step["result"]
        assert run_cycle(replay,variant=letter=="B")==story
        world=story["world"]
        assert world["带回伤员"]+world["待救者死亡"]==6
        assert world["渡口脱险"]+world["渡口未救出"]==7
    opts=lines(folder/"options.jsonl")
    assert len(opts)==24
    for r,(i,c,m) in zip(opts,variants(),strict=True):
        assert r["id"]==i and r["input_hash"]==signature(m)
        score_check(r["reply"],r["score"],c)
    prefix=lines(folder/"prefix.jsonl")
    standard={r["id"]:r for r in main if r["id"].startswith(("deep/","tail/"))}
    assert len(prefix)==10 and [r["id"] for r in prefix]==list(standard)
    for a,b in zip(prefix[::2],prefix[1::2]):
        assert a["prefix_hash"]==b["prefix_hash"]
    for r in prefix:
        i=r["id"]
        assert 0<r["reused"]==r["prefix_tokens"]<standard[i]["reply"]["input_tokens"]
        assert r["reply"]["prompt_sha256"]==standard[i]["reply"]["prompt_sha256"]
        assert r["input_hash"]==standard[i]["input_hash"]
        score_check(r["reply"],r["score"],specs[i][0])
    more=lines(folder/"linked.jsonl")
    for r,(i,c,m) in zip(more,linked_cases(),strict=True):
        assert r["id"]==i and r["input_hash"]==signature(m)
        score_check(r["reply"],r["score"],c)
    ready=lines(folder/"ready.jsonl")
    for r,(i,c,m) in zip(ready,receipts(),strict=True):
        assert r["id"]==i and r["input_hash"]==signature(m)
        score_check(r["reply"],r["score"],c)
    print(key,"verified",len(ready)+len(main)+len(opts)+len(prefix)+len(more)+12+sum(len(r.get("follow",[])) for r in main))

if __name__=="__main__":
    if not __debug__:raise RuntimeError("Run with assertions enabled")
    specs=expected()
    for k in sys.argv[1:] or LOCK:
        check(k,specs)
