"""Fixed game-side conditions. Apply a generated finish, not a replacement for the wall."""
import numpy as np
from PIL import ImageFilter
from surfaces import footprint, image, X, Y, noise

EVENTS=('burn','rain','repair')
MATERIALS=('brick','metal')
PROMPTS = {
    'burn': 'macro photograph, flat seamless black carbon soot, charring, deep charcoal gray ash texture, irregular flaky black powdered dust, scattered burnt flakes, highly detailed',
    'rain': 'seamless texture of parallel long dark rain stains flowing vertically downward, washed soot, thin black drips, gray streaks, a grunge texture, monochrome',
    'repair': 'seamless texture, freshly trowelled pale grey cement plaster, coarse skim coat, visible short strokes and cement grains, flat concrete stucco',
}
PRIMER='seamless texture, fresh matt blue gray primer, blue steel paint brushed across a flat panel, broad wavy brush strokes, subtle uneven coating'

def prompt(kind,event):
    detail = PRIMER if kind=='metal' and event=='repair' else PROMPTS[event]
    return detail+', texture scan, flat even lighting, full frame, PBR albedo map'

def limit(kind,event):
    w=footprint(event)
    if kind=='metal':
        # Leave an intact strip for the metal joins and fasteners.
        d=abs(X-256)
        w *= np.clip((d-6)*.7,0,1)
        for x in (241,273):
            for y in range(32,512,112):
                w *= np.clip((np.hypot(X-x,Y-y)-7)/2,0,1)
    return w

def transfer(base, generated, kind, event):
    src=np.asarray(base,dtype='f')
    w=limit(kind,event)
    luma=generated.convert('L')
    lum=np.asarray(luma,dtype='f')
    detail=lum-np.asarray(luma.filter(ImageFilter.GaussianBlur(9)),dtype='f')
    # Retain local model detail while rejecting absolute forms, lighting, and arbitrary colors.
    detail=np.clip(detail/max(float(detail.std()),7),-2,2)
    value=(lum-lum.mean())/max(float(lum.std()),25)
    shade=np.clip(value,-1.5,1.5)
    radius=np.hypot((X-251)/175,(Y-238)/149)
    body=np.clip(1.68-radius*1.55+noise(10,17)*.11,0,1)
    if event=='burn':
        alpha=w*body*np.clip(.85-.11*shade-.07*detail,0,1)
        coat=[31,28,25]+(11*detail+7*shade)[...,None] + .21*(src-src.mean((0,1)))
    elif event=='rain':
        # A lighter residual deposit following the same footprint. No feedback of generated pixels.
        alpha=w*body*np.clip(.34-.15*shade-.10*detail,0,.77)
        coat=[42,38,34]+(7*detail)[...,None]
    else:
        alpha=w*.98
        color=[154,151,137] if kind=='brick' else [95,127,137]
        coat=color+(14*shade+10*detail)[...,None]
    result=image(np.rint(src+(np.clip(coat,0,255)-src)*alpha[...,None]))
    changed=(np.asarray(result)!=src).any(axis=-1)
    counts=dict(changed=int(changed.sum()),outside=int((changed & (w==0)).sum()))
    if not counts['changed'] or counts['outside']:
        raise ValueError(counts)
    return result,counts
