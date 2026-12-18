"""Diagnostic: restrict ONLY the answer to the labels of currently legal operations."""
from pathlib import Path
import sys
import time
from run import ROOT, write, rows, suite
from battle import SYSTEM, dump

def brief(c, rev):
    choices=list(c.menu)
    if rev:
        choices.reverse()
    labels=dict(zip("ABC", choices))
    msg=[dict(role="system",content=SYSTEM.split("\n")[0]+"\n只选一个操作，回复选项字母。"),
         dict(role="user",content=c.memory+"\n\n"+c.brief+"\n眼下要决定："+c.phase+
              "\n"+"\n".join(l+"）"+c.menu[o] for l,o in labels.items())+"\n你的选择是？")]
    return msg,labels

def entries():
    for i,c,_,group in suite():
        if group=="short":
            msg,labels=brief(c,i.endswith("-r"))
            yield i,c,msg,labels

def measure(m,messages,labels):
    mx=m.mx
    mx.synchronize()
    start=time.perf_counter()
    prompt=m.tok.apply_chat_template(messages,tokenize=False,add_generation_prompt=True,enable_thinking=False)
    ids=m.tok.encode(prompt,add_special_tokens=False)
    tokens=[m.tok.encode(l,add_special_tokens=False) for l in labels]
    if not all(len(t)==1 for t in tokens):
        raise ValueError("Label must have one token")
    logits=m.model.language_model(mx.array([ids])).logits[0,-1,:]
    subset=logits[mx.array([t[0] for t in tokens])].astype(mx.float32)
    rel=mx.softmax(subset,axis=-1).tolist()
    elapsed=round((time.perf_counter()-start)*1000,2)
    label=list(labels)[rel.index(max(rel))]
    return dict(choice=label,op=labels[label],ms=elapsed,input_tokens=len(ids),
                relative={l:round(p,6) for l,p in zip(labels,rel)})

if __name__=="__main__":
    if sys.argv[1]=="fixtures":
        rows(ROOT/"fixtures"/"choices.jsonl",[dict(id=i,messages=m,labels=labels) for i,c,m,labels in entries()])
    else:
        from backend import Local,digest
        key=sys.argv[1]
        model=Local(Path(sys.argv[2]),key)
        folder=Path(sys.argv[3]) if len(sys.argv)>3 else ROOT/"results"/(key+"-choice")
        folder.mkdir(parents=True,exist_ok=True)
        measure(model,[dict(role="user",content="任选字母 A 或 B")],dict(A="A",B="B"))
        write(folder/"configuration.json",dict(model.info,mode="next token restricted to labels",
              max_tokens=1,script=digest(Path(__file__))))
        with (folder/"scores.jsonl").open("w",encoding="utf-8") as f:
            for i,c,m,labels in entries():
                result=measure(model,m,labels)
                f.write(dump(dict(id=i,result=result,right=result["op"] in c.good))+"\n")
        print(key,"done")
