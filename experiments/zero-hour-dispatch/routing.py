"""Operational checks on the toy schedule. No state or results are shared by agents."""
from mixed import *
class Route:
    def __init__(self,small,primary):
        self.small=small
        self.primary=primary
    def wave(self,kind,ids):
        return (self.small if kind=="fast" else self.primary).wave(kind,ids)

def main_routes(g,f):
    views=read(ROOT/'inputs.json')
    models={k:Engine(k,paths(g,f,k))for k in ['g4','g2','rr']}
    for k in ['g2','g4']:
        for kind in ['fast','command']:models[k].wave(kind,IDS[:4])
    rerank(models['rr'],views[0])
    dest=OUT/'routing'
    save(dest/'config.json',dict(script=digest(Path(__file__)),models={k:e.info for k,e in models.items()}))
    with (dest/'split.jsonl').open('x') as out:
        for j in range(2):
            seq=['g4','g2'] if not j else ['g2','g4']
            for k in seq:
                backend=Route(models[k],models["g4"])
                z=replay(dict(g4=backend,rr=models["rr"]),views,'rr',2,'priority')
                log(out,dict(z,trial=j,quick=k))
                print('route',k,j,max(r['ready_ms']for r in z['rows']if r['kind']!='sort'),flush=True)
    with (dest/'chunks.jsonl').open('x')as out:
        for j in range(2):
            for kind,size in [('fast',8),('command',4)]:
                ids=[IDS[(j*7+t*5)%36]for t in range(30)]
                for cap in ([30,size] if not j else [size,30]):
                    t=CLOCK()
                    waves=[]
                    for pos in range(0,len(ids),cap):
                        start=elapsed(t)
                        z=models['g4'].wave(kind,ids[pos:pos+cap])
                        waves.append(dict(z,start=start,finish=elapsed(t)))
                    log(out,dict(trial=j,cap=cap,kind=kind,waves=waves))
                    print('chunks',j,kind,cap,[round(b['finish']) for b in waves],flush=True)
    print("complete routing")
if __name__=="__main__":main_routes(*sys.argv[1:])
