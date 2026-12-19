"""Local-only, latest-request-wins FLUX.2 Klein image editing for the wall study."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import resource
import sys
import time
import traceback

from fetch_klein import ROOT, MODEL, SPEC

os.environ.update(HF_HUB_OFFLINE="1", TRANSFORMERS_OFFLINE="1", HF_HUB_DISABLE_TELEMETRY="1",
                  TOKENIZERS_PARALLELISM="false", TQDM_DISABLE="1", MPLCONFIGDIR=str(ROOT/'.cache/mpl'))
DATA = ROOT / 'wall/data/klein'
REGIONS = json.loads((DATA/'regions.json').read_text())
PROMPTS = {
    'tank': 'Keep exactly the current jagged hole, its size, outline and black interior. Weather the freshly blasted masonry at its rim. Add clearly visible broken terracotta brick cross sections, splintered red clay, pale crushed gritty lime mortar, deep short fissures and streaks of black powder soot fading outward. Preserve individual brick courses.',
    'rifle': 'Keep the wall intact. At the existing small impact pits in the central band only, enhance separate bullet pocks with dark recessed cores, chipped terracotta flakes, fine pale powdery impact halos and short hairline cracks. Preserve the number and positions of marks and all brick courses.',
    'bomb': 'Keep the two surviving sections and the large irregular black gap exactly as they are. Make the exposed broken edges of the brickwork look freshly blasted. Add crumbled brick ends, sharp shattered clay facets, flaking mortar, muted grey and tan pulverized brick dust and irregular burnt charcoal soot along the entire jagged edges of both sides of the gap.',
}
SUFFIX = ' Photorealistic flat diffuse game texture scan, evenly lit. Lock framing, viewpoint, colors, bottom stripe and brick scale to the input photo. Empty black areas stay black. No scenery or objects.'


def publish(path, obj):
    tmp = path.with_suffix('.tmp')
    tmp.write_text(json.dumps(obj,ensure_ascii=False,indent=2)+'\n')
    tmp.replace(path)


def elapsed(t):
    return round((time.perf_counter()-t)*1000,2)


def peak_rss():
    return resource.getrusage(resource.RUSAGE_SELF).ru_maxrss * (1 if sys.platform=='darwin' else 1024)


def load():
    import mlx.core as mx
    from mflux.models.flux2.variants import Flux2KleinEdit
    for name,r in SPEC['files'].items():
        if not (MODEL/name).exists() or (MODEL/name).stat().st_size!=r['size']:
            raise RuntimeError('Missing local weights. Run fetch_klein.py --download')
    mx.set_cache_limit(1024**3)  # Limit retained free buffers across repeated state changes.
    model = Flux2KleinEdit(model_path=str(MODEL))
    if model.bits!=4: raise RuntimeError(f'Unexpected quantization: {model.bits}')
    mx.eval(model.parameters())
    mx.synchronize()
    return model


def generate(model, request, directory):
    import mlx.core as mx
    key = request['key']
    seed = int(request['seed'])
    ref = DATA/(key+'_ref.png')
    width,height = REGIONS[key]['size']
    if request.get('small'):
        width,height = width//2,height//2
        ref = DATA/(key+'_small.png')
    prompt = PROMPTS[key]+SUFFIX
    start = time.perf_counter()
    mx.reset_peak_memory()
    out = model.generate_image(seed=seed,prompt=prompt,image_paths=[ref],height=height,width=width,
                               guidance=1.0,num_inference_steps=4)
    mx.synchronize()
    inference = elapsed(start)
    dest = directory/(key+'.png')
    tmp = dest.with_suffix('.new')
    out.image.save(tmp,format='PNG',compress_level=1)
    tmp.replace(dest)
    result = dict(request, width=width,height=height,model=SPEC['id'],revision=SPEC['sha'],
                  bits=model.bits,steps=4,prompt=prompt,device=mx.device_info()['device_name'],
                  input_sha256=hashlib.sha256(ref.read_bytes()).hexdigest(),
                  output_sha256=hashlib.sha256(dest.read_bytes()).hexdigest(),
                  inference_ms=inference,mlx_peak_bytes=mx.get_peak_memory(),
                  mlx_active_bytes=mx.get_active_memory(),mlx_cache_bytes=mx.get_cache_memory(),
                  rss_high_water_bytes=peak_rss(),worker_ms=elapsed(start))
    publish(dest.with_suffix('.json'),result)
    print(key,seed,inference,'ms',result['output_sha256'][:12],flush=True)
    return result


def serve(folder, parent):
    import contextlib
    import shutil
    start=time.perf_counter()
    def alive():
        if (folder/'stop').exists():return False
        if parent:
            try:os.kill(parent,0)
            except ProcessLookupError:return False
        return True
    with (folder/'worker.log').open('w',buffering=1) as log, contextlib.redirect_stdout(log), contextlib.redirect_stderr(log):
        try:
            model=load()
            publish(folder/'ready.json',dict(load_ms=elapsed(start),rss_high_water_bytes=peak_rss()))
            last=0
            while alive():
                path=folder/'request.json'
                if path.exists():
                    req=json.loads(path.read_text())
                    if req['id']>last:
                        last=req['id']
                        if req['key'] not in REGIONS:continue
                        publish(folder/'running.json',req)
                        data=generate(model,req,folder)
                        publish(folder/'done.json',data)
                        continue
                time.sleep(.012)
        except Exception as e:
            traceback.print_exc()
            publish(folder/'failed.json',dict(error=str(e)))
            raise
    # The GUI persists only accepted outputs. Disposable IPC never accumulates by sortie.
    if folder.resolve().parent==(ROOT/'.work/klein-live').resolve():
        shutil.rmtree(folder,ignore_errors=True)


if __name__=='__main__':
    p=argparse.ArgumentParser()
    p.add_argument('--serve',type=Path)
    p.add_argument('--parent',type=int)
    p.add_argument('--case',choices=REGIONS,default='tank')
    p.add_argument('--seed',type=int,default=912)
    p.add_argument('--small',action='store_true')
    args=p.parse_args()
    if args.serve:
        serve(args.serve,args.parent)
    else:
        folder=ROOT/'.work/preview'
        folder.mkdir(exist_ok=True,parents=True)
        start=time.perf_counter()
        model=load()
        print('loaded',elapsed(start),'ms',flush=True)
        generate(model,dict(key=args.case,seed=args.seed,small=args.small),folder)
