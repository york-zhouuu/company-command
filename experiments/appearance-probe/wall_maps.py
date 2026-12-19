"""A stylized wall damage experiment. Scenarios are authored shapes, not ballistics."""
import argparse
import hashlib
import json
import time
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFilter
from run import check

ROOT = Path(__file__).resolve().parent
DATA = ROOT/'wall'/'data'
W,H = 1536,768
y,x = np.indices((H,W),dtype='f')/H
SCENES = ['clean','rifle','tank','bomb']
PROMPTS = {
    'rifle': 'extreme macro photograph of chipped terracotta powder, burnt orange grains and white plaster dust speckles, rough grunge texture, material scan, evenly lit',
    'tank': 'extreme macro of granular soot and dark charcoal flaking powder, orange rust speckles, ash and cinders, porous rough rock texture, dense grunge pattern, texture scan, top down',
    'bomb': 'fine debris texture, macro of grey gravel fragments and reddish dust, fine gravel and ash, gray ash particles, rough texture scan, top down, even light'
}
def noise(seed,n,h=None):
    z=np.random.default_rng(seed).normal(size=(h or n,2*n)).astype('f')
    return np.asarray(Image.fromarray(z).resize((W,H),Image.Resampling.BICUBIC))
def unit(v):
    return np.clip(v,0,1)
def mix(a,b,w):
    return a+(b-a)*w[...,None]
def rgb(v):
    return np.asarray(v,dtype='f')
def pic(a):
    return Image.fromarray(np.rint(np.clip(a,0,255)).astype('uint8'))
def nz(a):
    return a[...,None]

grain=noise(31,H)
coarse=noise(39,13)
pore=noise(19,267)
fleck=noise(58,70)
jag=.039*noise(49,11)+.019*noise(41,30)+.009*noise(47,86)+.003*grain
def masonry():
    # Staggered running bond, modest bevels, recessed mortar and flaking paint.
    v=(y+.0008*fleck+.00038*grain)*19
    row=np.floor(v)
    u=(x+.0011*noise(12,109)+.0003*grain)*6.1+.5*(row%2)
    card=np.random.default_rng(404).normal(size=(26,18,2)).astype('f')[(row+1).astype(int), (np.floor(u)+1).astype(int)]
    dx=(.5-abs(u%1-.5))*3.1
    dy=.5-abs(v%1-.5)
    d=np.minimum(dx,dy)-.052+.010*grain+.012*pore
    d-=.038*unit((.12-dx)*12)*unit((.11-dy)*12)
    intact=unit(d*18+.48)
    paint=unit((.257-(1-y)+.002*fleck+.0008*grain)*290)
    distress=unit(.42*coarse+.2*fleck+.24*pore+.16*grain-0.35)
    var=card[:,:,0]*13+5*coarse+6*fleck+7*pore+8*grain
    red=rgb([163,84,57])+nz(var)+nz(card[:,:,1])*rgb([6,8,2])
    red=mix(red,rgb([193,158,126]),distress*.4)
    base=mix(red,rgb([126,116,100])+nz(var*.55),1-intact)
    band=rgb([47,83,83])+nz(.55*var)
    base=mix(base,band,paint*(1-distress*.84))
    line=unit((.006-abs(y-.767))*1000)
    base=mix(base,rgb([215,179,110]),line*(1-distress))
    # Original geometric stencil on the intact left pier, not an AI-generated marking.
    mark=Image.new('L',(W,H))
    g=ImageDraw.Draw(mark)
    g.rounded_rectangle((85,120,159,237),radius=20,width=16,outline=255)
    g.line((178,128,241,128,203,233),fill=255,width=17,joint='curve')
    g.rectangle((77,172,249,178),fill=0)
    g.rectangle((74,256,246,262),fill=255)
    stencil=np.asarray(mark)/np.float32(255)
    base=mix(base,rgb([237,217,167])+nz(var*.4),stencil*unit(1-.6*distress-.25*(1-intact)))
    base+=nz(12*np.exp(-(d-.025)**2/.002)*np.sign(v%1-.5)*-1)
    base-=nz(34*unit((y-.79)*5+.08*fleck)+8*unit(coarse*.6+.3*fleck-.1))
    height=.72*intact+.046*grain+.042*pore+.044*fleck+.045*card[:,:,0]
    return base,height

def crack_map(key,seeds):
    rng=np.random.default_rng(81+SCENES.index(key))
    buf=Image.new('L',(W,H)); draw=ImageDraw.Draw(buf)
    def branch(a,b,theta,length,width,depth):
        line=[(a,b)]
        steps=max(4,int(length/7))
        for j in range(steps):
            t=theta+rng.normal(0,.65)
            a+=np.cos(t)*length/steps
            b+=np.sin(t)*length/steps
            line.append((a,b))
            if depth and j>steps*.18 and rng.random()<.09:
                branch(a,b,t+rng.choice([-1,1])*.85,length*rng.uniform(.12,.38),max(1,width-1),depth-1)
        for i in range(len(line)-1):
            draw.line(line[i:i+2], fill=255, width=max(1,round(width*(1-i/steps))))
    for cx,cy,n,span,width in seeds:
        for angle in rng.random(n)*np.pi*2:
            branch(cx*H,cy*H,angle,rng.uniform(.52,1.3)*span*H,width,2)
    return np.asarray(buf.filter(ImageFilter.GaussianBlur(.57)),dtype='f')/255

def damage(key):
    # The irregular signed field fixes all holes, chip depth and allowable paint changes.
    if key=='rifle':
        centers=[(.47,.57),(.62,.49),(.675,.58),(.78,.446),(.84,.51),(.90,.38),(.99,.45),(1.04,.32),(1.09,.56),(1.22,.374),(1.28,.45),(1.39,.302),(1.49,.42),(1.57,.26),(1.65,.344)]
        r=np.full_like(x,99)
        seeds=[]
        for j,(cx,cy) in enumerate(centers):
            size=.014+.005*(j%4)
            radius=np.hypot(x-cx,(y-cy)*(.8+.12*(j%4)))/size
            r=np.minimum(r,radius)
            seeds.append((cx,cy,5,.071+.02*(j%3),2))
        r+=.17*noise(198,121)+.092*pore+.06*grain
        depth=unit(1-r*.97)**1.24*.76
        hole=np.zeros_like(x)
        chip=unit((1.32-r)*3)
        heat=unit((2.25-r)*.98)*.39
        pit=unit((.68-r)*2.2)
    elif key=='tank':
        cx,cy=1.13,.49
        r=np.hypot(x-cx,(y-cy)*1.13)
        d=r-.219+jag*.72+.011*np.sin(13*np.arctan2(y-cy,x-cx))
        hole=d<0
        depth=unit(1-d*12)*(.49+.065*fleck)
        chip=unit(1.27-d*11+.16*fleck)
        heat=unit(1.24-d*4+.14*coarse+.08*fleck)
        pit=unit(1-d*28)
        seeds=[(cx,cy,34,.58,6)]
    elif key=='bomb':
        # The middle is missing from the crown down; stagger the damaged shoulders.
        profile=np.interp(x,[0,.25,.40,.60,.67,.88,.99,1.21,1.34,1.52,1.70,1.77,2],
                            [-.25,-.1,.04,.21,.54,.72,.98,1.12,.70,.49,.29,.12,-.32]).astype('f')
        d=y-profile-jag*1.44-.022*noise(84,6)
        hole=d<0
        depth=unit(1-d*10)*(.47+.13*fleck)
        chip=unit(1.3-d*9+.2*fleck)
        heat=unit(1.28-d*3+.13*coarse+.06*fleck)
        pit=unit(1-d*20)
        seeds=[(.68,.41,14,.50,5),(1.54,.36,13,.48,5),(1.1,.88,16,.46,5)]
    else:
        return (np.zeros_like(x),)*6
    return hole,depth,chip,heat,pit,crack_map(key,seeds)

def normal_map(height):
    gy,gx=np.gradient(height)
    v=np.stack([-gx,gy,np.full_like(x,.57)],axis=-1)
    return pic(127.5*(1+v/np.maximum(.01,np.linalg.norm(v,axis=-1,keepdims=True))))

def detail(raw):
    z=raw.convert('L')
    a=np.asarray(z,dtype='f')
    hi=a-np.asarray(z.filter(ImageFilter.GaussianBlur(7)),dtype='f')
    # Repeat with a reflected edge so that no discontinuity cuts through the patch.
    def remap(v):
        arr=np.concatenate([v[:,::-1],v,v[:,::-1]],axis=1)[:,256:1280]
        return np.asarray(Image.fromarray(arr).resize((W,H),Image.Resampling.BICUBIC))
    return remap(np.clip(hi/max(hi.std(),6),-2,2)), remap(np.clip((a-a.mean())/max(a.std(),10),-1.7,1.7))

def build(out,engine=None,seed=912,direct=False):
    prompts=PROMPTS
    if direct:
        if engine is None: raise ValueError('--direct requires --generate')
        first=json.loads((DATA/'direct/wall.json').read_text())
        prompts={k:val["prompt"] for k,val in first.items()}
    out.mkdir(exist_ok=True,parents=True)
    base,h=masonry()
    baseline=pic(base)
    baseline.save(out/'brick.png')
    normal_map(h).save(out/'normal.png')
    stats={}
    for case in SCENES:
        hole,depth,chip,heat,pit,cracks=damage(case)
        # 384 cells across. R is missing geometry, G is the front-face depression.
        missing=(np.asarray(hole)*255).astype('uint8')
        geom=pic(np.stack([missing,255*unit(depth),255*chip],axis=-1))
        geom.resize((385,193),Image.Resampling.NEAREST).save(out/f'{case}_shape.png')
        if case=='clean': continue
        at=time.perf_counter()
        # Shape proxy supplied to the local diffusion model along with the event prompt.
        proxy=mix(base,rgb([166,153,131]),chip)
        proxy=mix(proxy,rgb([18,18,18]),np.asarray(hole,dtype='f'))
        guide=pic(proxy).crop((W//4,0,3*W//4,H)).resize((512,512))
        guide.save(out/f'{case}_input.png')
        if engine:
            raw=engine.draw(guide,prompts[case],seed,.12)
            ms=(time.perf_counter()-at)*1000
            raw.save(out/f'{case}_raw.png')
        else:
            raw=Image.open(out/f'{case}_raw.png').convert('RGB')
            ms=None
        hi,field=detail(raw)
        stain=heat*unit(.86+.23*fleck+.14*pore)
        allowed=(chip+heat+cracks)>0
        rgba={}
        for ai in (False,True):
            v=hi if ai else 0
            f=field if ai else 0
            ash=unit(stain*(.81-.24*f-.15*v))
            breach=mix(base,base*.22+rgb([9,7,6]),ash)
            exposed=rgb([188,135,98])+nz(19*fleck+12*grain+16*pore+32*v+17*f)
            exposed=mix(exposed,rgb([219,198,159])+nz(20*grain+15*v),unit(.29*fleck+.32*pore+.39*v+.19))
            breach=mix(breach,exposed,chip)
            breach=mix(breach,rgb([35,24,20])+nz(13*pore+10*v),pit*.91)
            breach=mix(breach,rgb([37,25,19]),cracks*.90)
            rgba[ai]=pic(breach)
            rgba[ai].save(out/f"{case}_{'model' if ai else 'plain'}.png")
        # Store an exact compositing mask so pixels outside the damage are never replaced.
        pic(allowed*255).save(out/f'{case}_mask.png')
        delta=np.abs(np.asarray(rgba[True],dtype='f')-np.asarray(rgba[False],dtype='f'))
        stats[case]=dict(seed=seed,prompt=prompts[case],ms=ms,
            altered=int((delta.max(axis=-1)>0).sum()),outside=int((delta.max(axis=-1)[~allowed]>0).sum()),
            raw_sha256=hashlib.sha256(raw.tobytes()).hexdigest())
        if stats[case]['outside']: raise RuntimeError('leak')
        print(case,stats[case],flush=True)
    if engine:
        (out/'wall.json').write_text(json.dumps(stats,indent=2)+'\n')

if __name__=='__main__':
    p=argparse.ArgumentParser()
    p.add_argument('--generate',action='store_true')
    p.add_argument('--seed',type=int,default=912)
    p.add_argument('--out',type=Path,default=DATA)
    p.add_argument('--direct',action='store_true',help='Replay original failed wall prompts into a separate folder')
    args=p.parse_args()
    if args.direct and args.out==DATA: args.out=ROOT/'.work'/'direct' 
    engine=None
    if args.generate:
        check()
        from renderer import Renderer
        engine=Renderer()
    build(args.out,engine,args.seed,args.direct)
