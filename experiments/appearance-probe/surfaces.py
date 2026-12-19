"""Material swatches in wall UV coordinates. No camera or other game state."""
import numpy as np
from PIL import Image

N = 512
Y, X = np.indices((N, N), dtype=np.float32)
def noise(seed, cells):
    a = np.random.default_rng(seed).normal(size=(cells, cells)).astype('f')
    return np.asarray(Image.fromarray(a).resize((N,N), Image.Resampling.BICUBIC))

def image(a):
    return Image.fromarray(np.clip(a,0,255).astype(np.uint8))

def swatch(kind):
    grain = 3*noise(100,32) + 6*noise(11,135) + 8*noise(12,N)
    if kind == 'brick':
        y = Y + 0.45*noise(15,40) + .45*noise(38,132)
        x = X + 0.55*noise(16,45) + .3*noise(39,135)
        row = np.floor(y/32)
        x += (row%2)*48
        cell = np.random.default_rng(71).normal(size=(18,10))[(row+1).astype(int), (np.floor(x/96)+1).astype(int)]
        by = (y%32) - 16
        bx = (x%96) - 48
        d = np.minimum(46-abs(bx),14.4-abs(by)) + .35*noise(19,N)
        relief = 18*np.clip(-by/12,-1,1)*np.exp(-((d-1)**2)/3)
        pattern = np.clip((d+.6),0,1)[...,None]
        brick = np.array([153,80,49]) + cell[...,None]*[18,13,9] + (grain + 7*noise(14,73) + relief)[...,None]
        mortar = np.array([147,137,117]) + (.72*grain-15*np.exp(-((d+.7)**2)))[...,None]
        return image(brick*pattern + mortar*(1-pattern))
    if kind != 'metal':
        raise ValueError(kind)
    # A painted steel service panel with two seams and machined rivets.
    edge = X%256
    relief = -45*(edge<4)+20*(edge==5)-17*(edge==255)
    a = np.array([64,101,109])+(.48*grain + 3*noise(13,11)+relief)[...,None]
    for x in (17,241,273,497):
        for y in range(32,N,112):
            r = np.hypot(X-x,Y-y)
            a += np.where(r<5, (y-Y)*8+4, np.where(r<7,-40,0))[...,None]
    return image(a)

def footprint(event):
    # Only the simulation owns this region. Outside the footprint the pixels are immutable.
    x,y = X-251,Y-238
    r = np.hypot(x/175,y/149)
    contour = r + noise(7,9)*.074 + noise(8,38)*.036 + noise(9,173)*.022
    if event=='repair':
        contour = np.maximum(abs(x)/166,abs(y)/144)+noise(9,173)*.015
    return np.clip((1-contour)*6,0,1).astype('f')

def material_layer(base, recipe, event):
    # The visual model may only choose these surface parameters.
    px = np.asarray(base,dtype='f')
    tint = np.array(recipe['rgb'],dtype='f')
    rough,flow = recipe['grain']/100,recipe['streak']/100
    speckle = 5*noise(1,29)+6*noise(2,100)+10*noise(3,N)
    band = np.asarray(Image.fromarray(noise(29,258)[:10]).resize((N,N),Image.Resampling.BICUBIC))
    stain = (speckle*(.65+rough)+band*flow*11)[...,None]
    contrast = (px - px.mean((0,1))) * (.54 if event!='repair' else .1)
    return image(tint + stain + contrast)

def compose(base, layer, event, opacity):
    # Always reconstruct from the clean source; no recurrence over generated pixels.
    mask = footprint(event)
    if event != 'repair':
        radius = np.hypot((X-251)/175,(Y-238)/149)
        mask *= np.clip(1.3-radius*.8+noise(10,17)*.15,0,1)
    mask = (mask*np.clip(opacity/100,0,1))[...,None]
    src = np.asarray(base,dtype='f')
    dest = (src*(1-mask)+np.asarray(layer,dtype='f')*mask).round()
    delta = (dest!=src).any(axis=-1)
    outside = int(np.sum(delta & (mask[:,:,0]==0)))
    if outside:
        raise ValueError(f'{outside} unexpected changes')
    return image(dest),dict(changed_px=int(delta.sum()),outside_px=outside)

if __name__=='__main__':
    from pathlib import Path
    out = Path(__file__).parent/'samples'
    out.mkdir(exist_ok=True)
    for key in ('brick','metal'):
        swatch(key).save(out/f'{key}.png')
