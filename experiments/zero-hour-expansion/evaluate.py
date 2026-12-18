"""One serial evaluation. Re-use prior frozen scores for the three smaller models only."""
from arena import (ROOT, CONTEXT, SCENES, tasks, control, write, dump, messages,
                   signature, run_cycle, continuation, grade, instruct)
from local import Chat,Nano,digest,META
from pathlib import Path
import json
import sys

BASELINES=("q","g2","g4")
SRC=[ROOT/s for s in ["evaluate.py","arena.py","local.py","weights.json"]]+[
    CONTEXT/s for s in ["cases.py","trial.py","ready.py","linked.py"]]+[
    ROOT.parent/"zero-hour"/s for s in ["battle.py","cycle.py","protocol.py","run.py"]]

def source_hashes():
    return {str(p.relative_to(ROOT.parent)):digest(p) for p in SRC}

def requested(key):
    return [(i,c,m) for i,c,m in tasks() if key not in BASELINES or i.startswith("station")]

def score(c,r):
    graded=grade(c,r)
    return dict(graded,accepted=graded["joint"] and round(r["ms"])+80<c.budget*1000)

def follow(row,c,m,model):
    r=row["reply"]
    row["follow"]=[]
    if row["score"]["op"]!="READ" or r["ms"]+80>=c.budget*1000:return
    scene=next(s for s in SCENES if c.key==s.code+"-?")
    for side in (0,1):
        nxt,wire=continuation(scene,side,m,r["raw"])
        resp=model.ask(wire)
        val=grade(nxt,resp)
        total=round(r["ms"]+80+resp["ms"]+80,2)
        row["follow"].append(dict(id=nxt.key,messages=wire,reply=resp,score=val,total_ms=total,
            passed=row["score"]["source"] and val["joint"] and total<c.budget*1000))

def chat_test(model,key,dest):
    with (dest/"answers.jsonl").open("x") as out:
        for i,c,m in requested(key):
            r=model.ask(m)
            row=dict(id=i,input_hash=signature(m),reply=r,score=score(c,r))
            if i.startswith("missing/"):follow(row,c,m,model)
            out.write(dump(row)+"\n")
            out.flush()
            print(i,r["input_tokens"],r["ms"],row["score"]["op"],row["score"]["accepted"],flush=True)
    if key not in BASELINES:
        for letter in "AB":
            def send(msgs,card):
                sent=instruct(msgs)
                return dict(model.ask(sent),sent=sent)
            result=run_cycle(send,variant=letter=="B")
            write(dest/("cycle-"+letter+".json"),result)

def restricted(model,key,dest):
    with (dest/"choices.jsonl").open("x") as out:
        for i,c,item,labels in control():
            r=model.choose(item)
            op=labels[r["choice"]]
            timely=round(r["ms"])+80<c.budget*1000
            row=dict(id=i,input_hash=signature(item),reply=r,op=op,correct=op in c.good,in_time=timely)
            out.write(dump(row)+"\n")
            out.flush()
            print("choice",i,r["ms"],op,row["correct"],flush=True)

if __name__=="__main__":
    key,root=sys.argv[1:3]
    path=Path(root).resolve()
    model=Nano(path) if key=="nano" else Chat(key,path,path.parent/"dip" if key=="dip" else None)
    model.info["sources"]=source_hashes()
    if key!="nano":
        model.info["warm_choice"]=model.choose(dict(state="自测",instructions="选一个字母。",
                                                criteria=dict(A="甲",B="乙",C="丙")))
    if sys.argv[3:]==["probe"]:
        print(model.choose(next(control())[2]))
        if key!="nano":print(model.ask(next(tasks())[2]))
    else:
        dest=ROOT/"results"/key
        dest.mkdir(exist_ok=False,parents=True)
        write(dest/"config.json",model.info)
        if key!="nano":chat_test(model,key,dest)
        restricted(model,key,dest)
        print("complete",key,flush=True)
