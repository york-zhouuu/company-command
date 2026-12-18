"""Controlled follow-up after noticing wrappers. Never change or replace the original runs."""
from study import *
from extra import Extra
import re

def sort2(v):
    m=sorting(v)
    m[-1]['content']+='\n只交一行编号数组。格式示例 ["K","N"] 或 []。示例不是本题答案。不要输出代码围栏、对象、正文或解释。'
    return m
def strip_fence(s):
    m=re.fullmatch(r'\s*\x60{3}(?:json)?\s*(.*?)\s*\x60{3}\s*',s,re.S|re.I)
    return m[1] if m else s
def short_case(v,e,judge):
    start=CLOCK()
    z=e.run([sort2(v)],'sort')
    a=z['rows'][0]
    s=dict(a,ms=z['ms'],peak=z['peak'],ids=parse(a['text']))
    ids=accept(v,dict(id=v["id"],version=v["version"],ids=s['ids']))
    prompt=command(v,ids)
    before=elapsed(start)
    run=judge.run([prompt],'command')
    r=run['rows'][0]
    return dict(id=v['id'],method=e.key,judge='g4',sort=s,kept=ids,prepare_ms=before,
                reply=r,peak=run["peak"],op=decode(r["text"]),ms=elapsed(start))
def main_probe(g,f):
    views=read(ROOT/'inputs.json')
    dest=OUT/'compact'
    base=Engine('g4',Path(g)/'g4')
    for k in ("g4","g2","ibm","nv","g12"):
        if k=="nv" and not (OUT/'nv'/'burst.jsonl').exists():continue
        e=base if k=='g4' else Extra(Path(f)/"nv") if k=="nv" else Engine(k,paths(g,f,k))
        save(dest/(k+'.json'),dict(e.info,probe=digest(Path(__file__))))
        short_case(views[0],e,base)
        with (dest/(k+'-g4.jsonl')).open('x')as out:
            for v in views:
                r=short_case(v,e,base)
                log(out,r)
                print(k,v['id'],r['sort']['ids'],r['ms'],flush=True)
        del e
        gc.collect()
        base.mx.clear_cache()
    print('complete compact')
if __name__=="__main__":main_probe(*sys.argv[1:])
