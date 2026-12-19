"""Offline surface experiment. Launch with .venv/bin/python run.py."""
import argparse
from pathlib import Path
import hashlib
import json
import statistics
import time
import platform
import numpy as np
from PIL import Image
from fetch import MODEL, SPEC, verify
from surfaces import swatch
from patch import EVENTS, MATERIALS, prompt, transfer

ROOT=Path(__file__).resolve().parent
GUIDE=.12
def elapsed(start):
    return round((time.perf_counter()-start)*1e3,2)

def summary(items):
    return dict(n=len(items),median_ms=round(statistics.median(items),2),
                p95_ms=sorted(items)[int(np.ceil(len(items)*.95))-1],max_ms=max(items))

def cache_key(base, text, seed):
    desc=json.dumps([SPEC['sha'],GUIDE,text,seed,'latent-mix-v1'])
    return hashlib.sha256(base.tobytes()+desc.encode()).hexdigest()

class Cache:
    """At most six decoded-material files, keyed by exact visual inputs. No per-event history."""
    def __init__(self, folder):
        self.folder=folder
        folder.mkdir(parents=True,exist_ok=True)
        self.engine=None

    def get(self, base, text, seed):
        key=cache_key(base,text,seed)
        path=self.folder/(key+'.png')
        if path.exists():
            with Image.open(path) as img:
                result=img.convert('RGB')
            path.touch()
            return result,True
        if self.engine is None:
            from renderer import Renderer
            self.engine=Renderer()
        result=self.engine.draw(base,text,seed,GUIDE)
        staged=path.with_suffix('.tmp')
        result.save(staged,format='PNG',compress_level=2)
        staged.replace(path)
        for old in sorted(self.folder.glob('*.png'),key=lambda x:x.stat().st_mtime_ns)[:-6]:
            old.unlink()
        return result,False

def check():
    for name,row in SPEC['files'].items():
        if not verify(MODEL/name,row):
            raise ValueError(f'Please verify local weights: {name}')

def main():
    ap=argparse.ArgumentParser()
    ap.add_argument('--seed',type=int,default=2026)
    ap.add_argument('--output',type=Path,default=ROOT/'.work'/'latest')
    ap.add_argument('--benchmark',action='store_true')
    args=ap.parse_args()
    out=args.output.resolve()
    out.mkdir(exist_ok=True,parents=True)
    check()
    cache=Cache(ROOT/'.cache'/'patch')
    report=dict(revision=SPEC['sha'],seed=args.seed,guide=GUIDE,os=platform.platform(),items=[])
    if args.benchmark:
        start=time.perf_counter()
        from renderer import Renderer,torch
        report['import_ms']=elapsed(start)
        start=time.perf_counter()
        cache.engine=Renderer()
        report.update(load_ms=elapsed(start),torch=torch.__version__,params=cache.engine.count)
        base=swatch('brick')
        text=prompt('brick','burn')
        times,alloc=[],[]
        for i in range(21):
            start=time.perf_counter()
            cache.engine.draw(base,text,args.seed+i,GUIDE)
            times.append(elapsed(start))
            alloc.append(torch.mps.driver_allocated_memory())
        report.update(first_ms=times[0],hot=summary(times[1:]),draw_ms=times,
                      max_driver_bytes_after_draw=max(alloc))
        print('Draw',report['hot'],flush=True)
        # Same noise and text with different images, then same image with changed text.
        def draw(k,e):
            return np.array(cache.engine.draw(swatch(k),prompt(k,e),args.seed,GUIDE),dtype='f')
        ref=draw('brick','burn')
        report['mean_abs_delta_255']={key:round(float(np.abs(candidate-ref).mean()),3)
            for key,candidate in [('repeat',draw('brick','burn')),('material',draw('metal','burn')),('text',draw('brick','rain'))]}
    for k in MATERIALS:
        base=swatch(k)
        base.save(out/f'{k}.png')
        for i,e in enumerate(EVENTS):
            text=prompt(k,e)
            seed=args.seed+i
            t=time.perf_counter()
            raw,hit=cache.get(base,text,seed)
            gen_ms=elapsed(t)
            t=time.perf_counter()
            view,stats=transfer(base,raw,k,e)
            blend_ms=elapsed(t)
            t=time.perf_counter()
            reloaded,found=cache.get(base,text,seed)
            reload_ms=elapsed(t)
            if not found or reloaded.tobytes()!=raw.tobytes(): raise ValueError('Cache mismatch')
            raw.save(out/f'{k}_{e}_raw.png')
            view.save(out/f'{k}_{e}.png')
            row=dict(kind=k,event=e,prompt=text,seed=seed,hit=hit,lookup_or_draw_ms=gen_ms,
                     blend_ms=blend_ms,cache_read_ms=reload_ms,**stats)
            report['items'].append(row)
            print(k,e,'hit' if hit else 'miss',gen_ms,blend_ms,reload_ms,stats,flush=True)
    report['cache_bytes']=sum(p.stat().st_size for p in cache.folder.glob('*.png'))
    (out/'report.json').write_text(json.dumps(report,indent=2)+'\n')

if __name__=='__main__':
    main()
