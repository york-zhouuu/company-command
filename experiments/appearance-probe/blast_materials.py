"""Build the effect's source material bank on the local Mac, once, disconnected."""
from pathlib import Path
import time,json,hashlib
from klein_worker import ROOT,MODEL,SPEC,elapsed
OUT=ROOT/'wall/data/blast'
PROMPTS=[
    "A single small isolated burst of fine dry concrete powder frozen in midair. Dense cauliflower shaped turbulent billows of pale gray dust dispersing into intricate fractal wisps. Lateral expansion. Front lit, detailed high contrast white volumetric density on a pure black empty void. High-speed studio photograph of practical special effects. Centered, roughly spherical with generous black around it on all sides. No ground, no words.",
    "A photorealistic compact cluster of many overlapping rolling silver gray smoke billows, very thick in the center, peeling off in small curls at the edges, isolated on a pure black background. Pale grey powder with dramatic bright top left illumination and deep shaded crevices, volumetric, intricate flow, single centered floating cloud, photographic VFX element in free space. Black margins. No floor or text.",
    "High speed VFX photograph of one turbulent round puff of fluffy light grey chalk dust ejected radially in all directions in mid-air, cloud-like vortices trailing into fine wispy dust. Well lit from upper left, dense bright center. Isolated with black margins against pitch black, no horizon, no objects, no text.",
    "A studio photograph of a dense free floating light grey mortar dust explosion on black. A compact, multi-lobed cloud of powder breaking into small vortices. Crisp intricate turbulent texture, fully contained inside the frame, lit from above. No ground, no objects, no writing.",
    "Photographic VFX element, an isolated spherical burst of luminous amber flame and orange fire whorls rolling through dark soot in mid-air. Incandescent yellow-white hot core, ragged edges, compact, roughly circular, high speed photograph on completely black background with wide black margins, no ground or objects, no text.",
    "High speed practical effects photography, one compact burst of burning gases in midair, bright yellow white incandescent center enshrouded by intensely glowing gold orange turbulent flames and black smoke. Short fiery fingers radiate out. Isolated and centered with pure black margins on every side, no ground, no typography."
]
def build():
    begin=time.perf_counter()
    import mlx.core as mx
    from mflux.models.flux2.variants import Flux2Klein
    for k,v in SPEC['files'].items():assert (MODEL/k).stat().st_size==v['size']
    mx.set_cache_limit(1<<30)
    model=Flux2Klein(model_path=str(MODEL))
    mx.eval(model.parameters())
    mx.synchronize()
    meta=dict(id=SPEC['id'],revision=SPEC['sha'],device=mx.device_info()['device_name'],bits=model.bits,load_ms=elapsed(begin),assets=[])
    OUT.mkdir(exist_ok=True,parents=True)
    for n,prompt in enumerate(PROMPTS):
        seed=78014+n*127
        t=time.perf_counter()
        mx.reset_peak_memory()
        src=model.generate_image(seed=seed,prompt=prompt,width=512,height=512,guidance=1.0,num_inference_steps=4)
        mx.synchronize()
        ms=elapsed(t)
        fn=OUT/f'vol{n}.png'
        src.image.save(fn,format='PNG')
        meta['assets'].append(dict(name=fn.name,seed=seed,steps=4,prompt=prompt,ms=ms,peak=mx.get_peak_memory(),sha256=hashlib.sha256(fn.read_bytes()).hexdigest()))
        print(fn.name,ms,flush=True)
    meta['elapsed_ms']=elapsed(begin)
    (OUT/'bank.json').write_text(json.dumps(meta,ensure_ascii=False,indent=2)+'\n')
if __name__=='__main__':build()
