"""Serve one live Godot session locally. No frame lookup or pre-generation."""
import hashlib
import json
import os
from pathlib import Path
import sys
import time
import traceback

from klein_worker import load, publish, elapsed, SPEC

def category_only(job):
    store=["a local grain merchant's shop","a small carpenter's workshop"][job["shop"]]
    scene=("The upper floor is intact. The shopfront on the ground floor was smashed by the truck."
           if job['stage']==1 else
           "The upper floor fell on the vehicle. Keep the heavy fallen floor slab and collapsed wooden beams exactly where they are covering the cab, the broken wall, dark opening and buried front. Only the rear half of the truck and its cargo stick out.")
    return ("Edit this image in place: the red flatbed truck with crates has crashed into "+store+
            " in rural France in 1940. "+scene+
            " Depict the accident realistically: a great deal of the shop's characteristic merchandise has spilled from inside onto the sidewalk, on both sides of the truck and into the road, mixed up with the wreckage. Show what kind of shop this is through the contents alone. Preserve original muted colors and shadows, precise perspective and framing, the exact truck pose, undamaged clay tile roof and adjacent homes. Keep all unaffected areas unchanged. No people, signage or text.")

def instruction(job):
    if job["recipe"]=="category":
        return category_only(job)
    stock=["burlap sacks of wheat and golden loose grain","long pale wooden planks and unfinished wooden chairs"][job["shop"]]
    place=["grain merchant","carpenter"][job["shop"]]
    after=job['stage']==2
    history=(" Use image 2 as a reference ONLY for the existing scattered goods and vehicle identity before the collapse. Image 1 is the current damage." if job["previous"] else "")
    event=("A gaping hole in the upper wall and the massive broken beams and slab now cover the cab exactly as in image 1. The cab is completely hidden. Rear tailgate with boxes still facing us at lower left." if after else
           "The front of this delivery truck smashed into the shop, rear tailgate at lower left, back wheels on the road. Only the shopfront is broken.")
    if job.get('moving'):
        event=("The loaded red truck is just now smashing through the shopfront. Preserve the current positions of all vehicles and structures." if not after else
               "The collapsing upper floor is still falling onto the truck below. Match the current airborne chunks, slab position and visible truck exactly.")
    return ("In image 1 add lots of "+stock+
            " spilled across the pavement from this "+place+
            "'s shop. Scatter it naturally around the vehicle, mixed with broken shop fittings, shards, splinters and fallen goods. "+
            event+history+" Preserve the truck orientation, every window, roof and all existing structures. Edit only the wreck site, matching light, muted colors and viewpoint exactly. Realistic color photograph, nobody present, no text.")

def serve(folder, parent):
    def alive():
        if (folder/'stop').exists():return False
        try:os.kill(parent,0)
        except ProcessLookupError:return False
        return True
    start=time.perf_counter()
    model=load()
    import mlx.core as mx
    publish(folder/'ready.json',dict(model=SPEC['id'],revision=SPEC['sha'],bits=model.bits,
            load_ms=elapsed(start),device=mx.device_info()['device_name'],memory=mx.device_info()['memory_size']))
    last=0
    while alive():
        q=folder/'job.json'
        if not q.exists():
            time.sleep(.01)
            continue
        job=json.loads(q.read_text())
        if job['id']<=last:
            time.sleep(.009)
            continue
        last=job['id']
        seq=str(last)
        path=folder/(seq+'-in.png')
        paths=[path]
        if job["previous"]:
            paths.append(folder/(str(job["previous"])+"-out.png"))
        prompt=instruction(job)
        mx.reset_peak_memory()
        start=time.perf_counter()
        result=model.generate_image(seed=job['seed'],prompt=prompt,image_paths=paths,
            height=job['h'],width=job['w'],guidance=1.0,num_inference_steps=job['steps'])
        mx.synchronize()
        ms=elapsed(start)
        out=folder/(seq+'-out.png')
        result.image.save(out,format='PNG',compress_level=1)
        digest=lambda p:hashlib.sha256(p.read_bytes()).hexdigest()
        report=dict(**job,prompt=prompt,refs=[digest(p) for p in paths],input_sha256=digest(path),output_sha256=digest(out),
            model_ms=ms,peak_bytes=mx.get_peak_memory(),worker_ms=elapsed(start))
        publish(folder/(seq+'-done.json'),report)
        print('job',seq,round(ms),'ms',report['output_sha256'][:12],flush=True)

if __name__=='__main__':
    folder=Path(sys.argv[1])
    try:serve(folder,int(sys.argv[2]))
    except Exception as exc:
        (folder/'error.txt').write_text(traceback.format_exc())
        publish(folder/'error.json',dict(message=str(exc)))
        raise
