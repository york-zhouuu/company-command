"""Build game material control maps. The original geometry and SDXS files are read-only."""
from wall_maps import DATA, H, W, SCENES, x, y, noise, grain, pore, coarse, fleck, unit, pic, damage, detail
from PIL import Image, ImageDraw
import numpy as np

DAY = DATA / 'daylight'


def packed(name, *channels):
    pic(255 * np.stack(channels, axis=-1)).save(DAY / (name + '.png'))


def paint():
    # Match the original wall's stencil in UV space. Let pores of the scan vary adhesion.
    mask = Image.new('L', (W, H))
    g = ImageDraw.Draw(mask)
    g.rounded_rectangle((85,120,159,237),radius=20,width=16,outline=255)
    g.line((178,128,241,128,203,233),fill=255,width=17,joint='curve')
    g.rectangle((77,172,249,178),fill=0)
    g.rectangle((74,256,246,262),fill=255)
    runoff = noise(77, 88, 5) * .53 + noise(20, 207, 8) * .33 + noise(83, 29, 3) * .65
    rough = .16*coarse + .17*fleck + .13*pore + .17*grain
    foot = unit((y - .865 + .017*coarse + .019*rough)*6)
    rain = unit(.83 - 2.7*y + .27*runoff + .16*coarse)
    patina = unit(.60 + .15*noise(91, 4) + .23*rough - .58*foot - .42*rain + .055*runoff)
    paint = unit(370*(y-.743+.001*fleck+.0006*grain)) * unit(.83+rough-.46*foot)
    decal = unit(np.asarray(mask, dtype='f')/255 + unit((.0056-abs(y-.767))*700))
    decal *= unit(.87 + .27*runoff + .83*rough)
    packed('weather', patina, paint, decal)


def decay(key):
    _, depth, chip, heat, pit, crack = damage(key)
    if key == 'clean':
        Image.new("RGBA",(4,4)).save(DAY/'clean.png')
        return
    # SDXS modulates the soot and exposed mortar, never the geometry or the exterior.
    hi, field = detail(Image.open(DATA/(key + '_raw.png')))
    ash = unit(heat * (.63 + .18*fleck + .14*pore - .19*field - .105*hi + .065*grain))
    scar = unit(chip*(.78 + .18*fleck + .26*pore + .25*grain + .16*hi) + depth*.31)
    cavity = unit(pit*(.82 if key=='rifle' else .38) + depth*.25)
    crack = unit(crack*(.79+.18*grain+.14*pore) * (1-.7*scar))
    packed(key,scar,ash,crack,cavity)
    outside = np.asarray(Image.open(DATA/(key+'_mask.png')))==0
    assert not np.asarray(Image.open(DAY/(key+'.png')))[outside].any(), key


if __name__ == '__main__':
    DAY.mkdir(exist_ok=True)
    paint()
    for case in SCENES:
        decay(case)
    print('Four daylight control maps. Original mesh and model outputs unchanged.')
