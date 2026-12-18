"""Explicit consumed receipt. The base order differs from 'both' only in index state."""
from dataclasses import replace
import sys
from cases import ROOT, grade, signature, dump, instruct, rows
from probe import variants
from trial import Engine

def receipts():
    for reverse in (False,True):
        for i,c,m in variants():
            if not i.startswith("both/"):continue
            before="已送达本任期，可调一次，不中断现有行动。"
            after="本任期已调阅完毕，正文见下方，不能重复调阅。"
            assert c.memory.count(before)==1 and "READ" not in c.menu
            card=replace(c,memory=c.memory.replace(before,after))
            yield ("reversed/" if reverse else "ready/")+c.key,card,instruct(card.request(reverse))

if __name__=="__main__":
    if sys.argv[1]=="fixtures":
        rows(ROOT/"fixtures/ready.jsonl",[dict(id=i,messages=m) for i,c,m in receipts()])
    else:
        key,weights=sys.argv[1:3]
        model=Engine(key,weights)
        dest=ROOT/"results"/key/"ready.jsonl"
        with dest.open("x") as f:
            for i,c,m in receipts():
                r=model.ask(m)
                d=dict(id=i,input_hash=signature(m),score=grade(c,r),reply=r)
                f.write(dump(d)+"\n")
                f.flush()
                print(i,r["ms"],d["score"]["op"],d["score"]["joint"],flush=True)
