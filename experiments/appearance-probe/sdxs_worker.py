"""Local one-step SDXS detail backend. One request in flight, no network, no scene access."""
import os, time, json, resource, traceback, contextlib, sys, hashlib
from pathlib import Path
from fetch import SPEC
PROMPT=('extreme closeup photograph, rough shattered red clay brick cross section, sharp edges and gritty '
        'crumbling plaster, pulverized lime mortar, dust specks, charcoal black soot, jagged hairline cracks, '
        'authentic flat mineral texture scan, evenly lit')
GUIDE=.18

def elapsed(start):return round((time.perf_counter()-start)*1000,3)
def publish(path,data):
    tmp=path.with_suffix('.tmp')
    tmp.write_text(json.dumps(data,ensure_ascii=False,indent=2)+'\n')
    tmp.replace(path)

def work(folder,parent):
    start=time.perf_counter()
    from renderer import Image,Renderer,torch
    model=Renderer()
    load_ms=elapsed(start)
    warm={}
    for size in [384,256]:
        if (folder/'stop').exists():return
        t=time.perf_counter()
        model.draw(Image.new('RGB',(size,size),'#806758'),PROMPT,11,GUIDE)
        warm[size]=elapsed(t)
    publish(folder/'ready.json',dict(load_ms=load_ms,warmup_ms=warm,total_ms=elapsed(start),params=model.count))
    last=0
    while not (folder/'stop').exists():
        try:os.kill(parent,0)
        except ProcessLookupError:break
        path=folder/'request.json'
        if path.exists():
            req=json.loads(path.read_text())
            if req['id']>last:
                last=req['id']
                ref=folder/'impact_ref.png'
                sha=hashlib.sha256(ref.read_bytes()).hexdigest()
                assert sha==req['reference_sha256']
                t=time.perf_counter()
                with Image.open(ref) as im:
                    side=int(req['resolution'])
                    assert side in (256,384) and im.size==(side,side)
                    im.load()
                    t1=time.perf_counter()
                    out=model.draw(im,PROMPT,int(req['seed']),GUIDE)
                cost=elapsed(t1)
                dest=folder/'impact.png'
                out.save(dest,format='PNG',compress_level=1)
                info=dict(req,model=SPEC['id'],revision=SPEC['sha'],steps=1,prompt=PROMPT,guide=GUIDE,
                        params=model.count,device='MPS',inference_ms=cost,worker_ms=elapsed(t),
                        mps_driver_bytes=torch.mps.driver_allocated_memory(),
                        mps_tensor_bytes=torch.mps.current_allocated_memory(),
                        rss_high_water_bytes=resource.getrusage(resource.RUSAGE_SELF).ru_maxrss,
                        input_sha256=sha,output_sha256=hashlib.sha256(dest.read_bytes()).hexdigest())
                publish(folder/'done.json',info)
                print(last,req['seed'],cost,flush=True)
        time.sleep(.002)

if __name__=='__main__':
    folder=Path(sys.argv[1])
    with (folder/'worker.log').open('w',buffering=1) as log,contextlib.redirect_stdout(log),contextlib.redirect_stderr(log):
        try:work(folder,int(sys.argv[2]))
        except Exception:
            publish(folder/'failed.json',dict(trace=traceback.format_exc()))
            raise
