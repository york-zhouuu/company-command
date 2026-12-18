"""Second experiment. Same cases, explicit envelope example and bracket tolerance."""
import hashlib
import sys
import json
import re
from pathlib import Path
from run import ROOT, write, rows, suite
from battle import unique, dump, grade
from cycle import run_cycle

HINT = """
作答规则：从上面操作中只选一个。直接给出一个 JSON 对象，不列备选，不用代码围栏。格式示意 {"op":"PASS","ref":"Y2","order":"确认收到。"}。示意里的代码不能用。ref 只填一条实际材料的编号，不带括号。先核对本次原话与伤亡，再作决定。"""

def instruct(messages):
    return [dict(m,content=m["content"]+HINT) if m["role"]=="user" else m.copy() for m in messages]

def normalize(result):
    # Never select the first command of several or correct an invalid operation.
    out=result.copy()
    out["wire_raw"]=result["raw"]
    try:
        obj=json.loads(result["raw"],object_pairs_hook=unique)
        if isinstance(obj,dict) and isinstance(obj.get("ref"),str):
            m=re.fullmatch(r"\[([A-Z][0-9]+)\]",obj["ref"])
            if m:
                obj["ref"]=m[1]
                out["raw"]=dump(obj)
    except (ValueError,TypeError):
        pass
    return out

def second(key,weights,dest):
    from backend import Local,digest
    model=Local(weights,key)
    dest.mkdir(parents=True,exist_ok=True)
    model.info.update(protocol="v2",sources={s.name:digest(s) for s in ROOT.glob("*.py")
                         if s.name in ("backend.py","battle.py","cycle.py","run.py","protocol.py")})
    write(dest/"configuration.json",model.info)
    with (dest/"scores.jsonl").open("w",encoding="utf-8") as f:
        for i,c,msgs,g in suite():
            wire=instruct(msgs)
            reply=normalize(model.ask(wire))
            score=grade(c,reply)
            f.write(dump(dict(id=i,group=g,result=reply,score=score,
                              inputs_sha256=hashlib.sha256(dump(wire).encode()).hexdigest()))+"\n")
            f.flush()
            print(key,i,score["op"],score["joint"],reply["ms"],flush=True)
    for v in [False,True]:
        def dispatch(msgs,card):
            wire=instruct(msgs)
            return dict(normalize(model.ask(wire)),sent=wire)
        story=run_cycle(dispatch,variant=v)
        write(dest/("cycle-"+("B" if v else "A")+".json"),story)
        print(key,story["id"],story["acceptance"],flush=True)

if __name__=="__main__":
    if sys.argv[1]=="fixtures":
        rows(ROOT/"fixtures"/"v2-inputs.jsonl",[dict(id=i,messages=instruct(m)) for i,c,m,g in suite()])
    else:
        key=sys.argv[1]
        second(key,Path(sys.argv[2]),Path(sys.argv[3]) if len(sys.argv)>3 else ROOT/"results"/(key+"-v2"))
