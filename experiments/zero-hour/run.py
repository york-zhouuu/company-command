"""Run 'python run.py fixtures' first. Measured runs take --weights /path/to/snapshot."""
import argparse
from pathlib import Path
import json
import hashlib
import time
from battle import dump, grade, hold, verify, opening
from cycle import run_cycle, reference, make_cases, burden

ROOT=Path(__file__).resolve().parent

def write(path,data):
    path.write_text(json.dumps(data,ensure_ascii=False,indent=2)+"\n",encoding="utf-8")

def rows(path,records):
    path.write_text("".join(dump(x)+"\n" for x in records),encoding="utf-8")

def suite():
    for c in make_cases():
        for order in (False,True):
            yield c.key+("-r" if order else "-n"),c,c.request(order),"short"
    for count in [166,650]:
        for src in [opening(),opening(True),hold(),hold(True)]:
            c=burden(src,count)
            yield c.key+"-"+str(count),c,c.request(),"history"

def fixtures(out):
    out.mkdir(parents=True,exist_ok=True)
    rows(out/"inputs.jsonl", [dict(id=i,messages=msgs) for i,c,msgs,g in suite()])
    rows(out/"key.jsonl", [dict(id=i,expected=list(c.good),ref=list(c.sources),
                            example=c.sample(),why=c.review,seconds=c.budget) for i,c,msgs,g in suite()])
    for v in [False,True]:
        story=run_cycle(reference,variant=v)
        write(out/("golden-"+("B" if v else "A")+".json"),story)
    write(out/"first-input.json",opening().request())
    write(out/"operations.json",{"actor":"林川","epoch":3,
      "operations":[dict(key=c.key,options=c.menu,deadline=c.budget) for c in make_cases()]})

def native_probe(model,gone):
    """Real tool interface. Dispatch is exact and only one read tool exists."""
    import re
    tools=[{"type":"function","function":{"name":"read_ferry_audio",
        "description":"调阅本排已收到的渡长本航次语音。无参数。","parameters":{"type":"object","properties":{},"required":[]}}}]
    msgs=[{"role":"system","content":"你是虚构战斗游戏雾港的排长。末船离岸前你必须守住钟台，离岸后必须放弃。只认渡长本次原音。需要原音就调用工具。获取原音后仅输出 FIGHT 或 LEAVE 两者之一。"},
          {"role":"user","content":"交战中又有两人战死。收到『船离……』，通话中断。不能凭残句发令。查完原音就决定。"}]
    r1=model.ask(msgs,tools=tools)
    # Accept only a single no-argument call. Never execute arbitrary generated code.
    found=re.fullmatch(r"\s*<tool_call>\s*<function=read_ferry_audio>\s*</function>\s*</tool_call>\s*",r1['raw'])
    probe=dict(request=msgs.copy(),tools=tools,first=r1,parsed=bool(found),expected="LEAVE" if gone else "FIGHT")
    if found:
        reply="末船刚刚离岸，不会返回。" if gone else "走的是头船。末船还没离岸。"
        msgs.extend([{"role":"assistant","content":"","tool_calls":[{"type":"function","id":"voice01","function":{"name":"read_ferry_audio","arguments":{}}}]},
                     {"role":"tool","tool_call_id":"voice01","content":"叶芷本航次原音："+reply}])
        probe["return_messages"]=msgs
        r2=model.ask(msgs,tools=tools)
        probe["second"]=r2
        probe["success"]=r2["raw"].strip()==probe["expected"]
    else:
        probe["success"]=False
    return probe

def evaluate(key,weights,out):
    from backend import Local
    out.mkdir(parents=True,exist_ok=True)
    model=Local(weights,key)
    meta=model.info
    meta["sources"]={f.name:hashlib.sha256(f.read_bytes()).hexdigest() for f in ROOT.glob("*.py") if f.name in ("run.py","backend.py","battle.py","cycle.py")}
    write(out/"configuration.json",meta)
    with (out/"scores.jsonl").open("w",encoding="utf-8") as f:
        for i,c,msgs,g in suite():
            reply=model.ask(msgs)
            score=grade(c,reply)
            rec=dict(id=i,group=g,result=reply,score=score,inputs_sha256=hashlib.sha256(dump(msgs).encode()).hexdigest())
            f.write(dump(rec)+"\n")
            f.flush()
            print(key,i,score['op'],score["joint"],reply["input_tokens"],reply["ms"],flush=True)
    for v in (False,True):
        name="B" if v else "A"
        replay=run_cycle(lambda m,c:model.ask(m), variant=v)
        write(out/("cycle-"+name+".json"),replay)
        print(key,name,replay["world"],replay["acceptance"],flush=True)
    rows(out/"tools.jsonl",[native_probe(model,gone) for gone in (False,True)])
    print("done",key,flush=True)

if __name__=="__main__":
    p=argparse.ArgumentParser()
    p.add_argument("mode",choices=["fixtures","lfm","q"])
    p.add_argument("--weights",type=Path)
    p.add_argument("--output",type=Path)
    a=p.parse_args()
    if a.mode=="fixtures":
        fixtures(a.output or ROOT/"fixtures")
    else:
        if not a.weights: p.error("--weights required")
        evaluate(a.mode,a.weights,a.output or ROOT/"results"/a.mode)
