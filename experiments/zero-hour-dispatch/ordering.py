"""Follow-up, no cropping. Keep every authorized record in each condition."""
from study import *
TREATMENTS=("clock","rank","schema")
def bundle(v,treatment,probs):
    if treatment=='rank':key=lambda c:(probs[c['id']],c["id"])
    elif treatment=='clock':key=lambda c:(c["at"],c["received"],c["id"])
    else:key=lambda c:c['id']
    ordered=dict(v,cards=sorted(v["cards"],key=key))
    msg=command(ordered,allids(ordered))
    if treatment=="schema":
        msg[-1]['content']+='\n只输出一行 JSON，不要代码围栏。格式示意 {"op":"X","order":"示意"}，示意字母不是候选。'
    return allids(ordered),msg
def main_order(g,f):
    e=Engine('g4',Path(g)/'g4')
    rr=Engine('rr',Path(f)/'rr')
    views=read(ROOT/'inputs.json')
    dest=OUT/'order'
    save(dest/'config.json',dict(script=digest(Path(__file__)),engine=e.info,rr=rr.info))
    rerank(rr,views[0])
    e.run([bundle(views[0],'clock',{})[1]],'command')
    with (dest/'trials.jsonl').open('x') as out:
        for j,v in enumerate(views):
            for t in TREATMENTS[j%3:]+TREATMENTS[:j%3]:
                start=CLOCK()
                s=rerank(rr,v) if t=='rank' else dict(probs={},ms=0)
                seq,m=bundle(v,t,s['probs'])
                r=e.run([m],'command')
                row=dict(id=v['id'],kind=t,ms=elapsed(start),sort=s,order=seq,reply=r["rows"][0])
                log(out,row)
                print(t,v["id"],row['ms'],flush=True)
    print('complete ordering')
if __name__=="__main__":main_order(*sys.argv[1:])
