"""Street material experiment. Produces surface data only. No access to battle or camera."""
from pathlib import Path
import os,time,sys,json,hashlib,traceback
import cv2
import numpy as np
from sdxs_worker import publish,elapsed
from fetch import SPEC
cv2.setNumThreads(1)
ROOT=Path(__file__).resolve().parent
MAP=ROOT/'views/street/maps'
W=10.8
H=6.4
S=384
# Each request spans 7.68 metres in the facade / roof chart.
BOX=[0.,0.,1.60,0.]
SEEDS=[0,95213,47284,38275]
PROMPTS=['',
'seamless photogrammetry texture of vintage ochre stucco wall, peeling layers of cracked ivory plaster and orange paint on small red bricks, mottled damaged limewash, fine aggregate, flat elevation, architectural material scan',
'seamless grunge texture, scorched black carbon, charcoal soot streaks on burned rough plaster, ash stains, rust ochre ochre flaked paint texture, vertical streaks of smoke, detailed surface texture scan, evenly lit',
'seamless grunge texture, long vertical black and gray streaks rainwater dripping down wet gray white plaster, weeping mineral deposits, bleached vertical water stains, mossy damp patches, high detail realistic texture scan']
def sat(a):return np.clip(a,0.,1.)
def byte(a):return np.clip(a,0,255).astype('uint8')
def mix(a,b,t):return a+(b-a)*t[...,None]
def digest(data):return hashlib.sha256(data).hexdigest()
def field(x,y):
    # A continuous fracture field, measured in metres and sampled by the mesh and colour maps.
    t=np.arctan2(y-2.72,x-.05)
    rad=np.hypot(x-.05,(y-2.72)*1.025)
    return rad-2.32+.12*np.sin(5*t)+.14*np.sin(8*t+.5)+.09*np.sin(23*t)+.062*np.sin(54*t)+.048*np.cos(87*t)+.052*np.sin(28*x+8*y)
def prepare():
    MAP.mkdir(exist_ok=True,parents=True)
    rng=np.random.default_rng(2217)
    j,i=np.indices((128,216),dtype='f')
    x=(i+.5)*.05-3.2
    y=6.4-(j+.5)*.05
    windows=[-1.85,1.65,4.05,6.25]
    intact=np.ones(y.shape,np.uint8)
    for k,cx in enumerate(windows):
        for floor in [0.,3.2]:
            threshold=.0 if k==2 and floor==0 else .85
            inside=(abs(x-cx)<.60)&(y>floor+threshold)&(y<floor+2.45)
            if threshold>0:intact[inside]=0
    broken=intact.copy()
    broken[field(x,y)<0]=0
    for k,grid in enumerate((intact,broken)):
        flood=np.vstack([grid,np.ones((1,216),np.uint8)])
        cv2.floodFill(flood,None,(0,128),2)
        grid[:]=flood[:-1]==2
        (MAP/f'shell{k}.bin').write_bytes(grid.tobytes())
    publish(MAP/'house.json',dict(x=windows,base=BOX,side=S,span=7.68))
    N=1080
    iy,ix=np.indices((N,N),dtype='f')
    x=(ix+.5)*W/N-3.2
    y=W-(iy+.5)*W/N
    def noise(rows,cols=None):
        return cv2.resize(rng.standard_normal((rows,cols or rows),dtype='f'),(N,N),interpolation=cv2.INTER_CUBIC)
    coarse=noise(8); fleck=noise(42); grit=noise(192); grain=noise(N)
    wear=.38*coarse+.46*fleck+.32*grit+.14*grain
    streak=noise(8,240)*.7+noise(16,540)*.3
    base=([192.,162.,118.]+(8*coarse+6*fleck+4*grain+6*grit+3*streak)[...,None]).astype('f')
    base=mix(base,np.array([118,111,91],'f'),sat(.94-y+wear*.19))
    row=np.floor(y/.095)
    joint=(np.mod(y,.095)<.009)|(np.mod(x+.122*(row%2),.244)<.011)
    brick=np.array([149.,84.,57.],'f')+(grain*12+grit*8+noise(114,45)*14)[...,None]
    brick[joint]=np.array([180,163,135])+grain[joint,None]*9
    bare=sat((wear-.77)*4)*sat(1.7-y/2)
    base=mix(base,brick,bare)
    # The sloped roof is the top strip of the same 10.8 m chart.
    roof=y>H
    base[roof]=np.array([147,79,51])+((grit*7+grain*6+fleck*9+coarse*11)[roof,None])
    base[roof & ((np.mod(y-H,.32)<.038)|(np.mod(x,.20)<.02))]*=.65
    dist=field(x,y)
    fracture=dist+.135*grit+.06*grain+.18*fleck
    chip=sat((.85-fracture)*5)*~roof
    powder=sat(1.28-fracture*.76)*~roof
    fiss=np.zeros((N,N),np.uint8)
    for a in rng.uniform(0,6.28,52):
        v=np.array([325+210*np.cos(a),808+210*np.sin(a)])
        for q in range(rng.integers(7,24)):
            b=a+rng.normal(0,.6)
            dest=v+rng.uniform(4,14)*np.array([np.cos(b),np.sin(b)])
            cv2.line(fiss,tuple(v.astype(int)),tuple(dest.astype(int)),201-q*6,2 if q<9 else 1,cv2.LINE_AA)
            v=dest
    crack=fiss.astype('f')/255*(~roof)
    impact=mix(base,brick,chip)
    impact=mix(impact,np.array([211.,191.,155.],'f'),sat(.32*powder+.05*wear))
    impact*=((1.-.50*sat(1.-fracture*2.4))*(1.-crack))[...,None]
    mask=sat(1.-abs(x-.14-.18*(y-4)+.24*wear)/(2.9+.32*coarse+.20*streak))
    hot=sat((y-1.15+.24*wear)/3.1)*sat((9.80-y+.4*wear)/2.)
    smoke=sat(mask*1.78+.07*wear+.046*streak)*hot
    smoke=np.maximum(smoke,sat(1.-abs(fracture)/1.1)*.75*(~roof))
    fire=mix(impact,np.array([36.,30.,25.],'f')+grit[...,None]*6,smoke*.94)
    fire*=1.-.11*sat(noise(11,130))[...,None]
    drips=noise(5,355)*.4+noise(4,93)*.6+noise(22,624)*.18
    wash=sat((.45+drips*.37+.13*wear)*sat(1.-abs(x-.7)*.18))
    rain=mix(fire,impact,sat(wash*.86))
    rain*=((.81+.046*drips+.04*grit)-.28*sat(.64+drips)*sat(1.-.23*abs(x-.5)))[...,None]
    rain=mix(rain,np.array([160.,158.,141.],'f'),sat((drips-1.03)*.29))
    rain*=1.-.30*sat(1.1-y+.2*wear)[...,None]
    exists=cv2.resize(np.vstack([np.ones((88,216),np.uint8),broken]),(N,N),interpolation=cv2.INTER_NEAREST)
    # New events may alter older marks. Their actual domains come from the simulation.
    local=[None,sat(1.13-abs(dist)/.72)*~roof,sat(smoke*1.25)*sat(1.4-abs(dist)/2.4),sat((drips-.08)*.88)*sat(1.5-abs(dist)/2.6)]
    broad=[None,sat((2.06-fracture)*.8)*~roof,sat(smoke*1.4+sat(1.-abs(dist)/1.5)*.7),sat(1.50-abs(x-.33+.15*wear)*.34)]
    for stage,tex in enumerate([base,impact,fire,rain]):
        col=byte(tex)
        cv2.imwrite(str(MAP/f'base{stage}.png'),col[:,:,::-1])
        if not stage:continue
        y0=N-int(round((BOX[stage]+7.68)*100))
        part=np.s_[y0:y0+768,:768]
        # alpha is a permission map, never a replacement for geometric clipping.
        yy,xx=np.indices((S,S),dtype='f')
        edge=sat(np.minimum.reduce([xx,yy,S-1-xx,S-1-yy])/22)
        def crop(a):return cv2.resize(a[part],(S,S),interpolation=cv2.INTER_AREA)
        ref=crop(col)
        # Leave solid substrate under the openings to avoid requesting new windows.
        cv2.imwrite(str(MAP/f'ref{stage}.png'),ref[:,:,::-1])
        for key,control in [('local',local),('wide',broad)]:
            # The chart also covers the interior wallpaper visible through the breach.
            # Align the domains in wall space. The shader restricts both to existing geometry.
            room=(x<2.8)&(y<H)&(exists==0)
            strength=control[stage].copy()
            if key=='wide':
                strength[room]=[0,.66,.95,.85][stage]
            alpha=byte(crop(strength)*edge*255)
            cv2.imwrite(str(MAP/f'{key}{stage}.png'),alpha)
    print('Built facade charts and occupancy',int(intact.sum()),int(broken.sum()))

def finish(job,rgb,ref,mask):
    lab=cv2.cvtColor(rgb,cv2.COLOR_RGB2GRAY).astype('f')
    fine=cv2.GaussianBlur(lab,(0,0),1.5)
    low=cv2.GaussianBlur(lab,(0,0),9.)
    grit=(lab-fine)*1.65+(fine-low)*.94
    grain=np.clip(grit/max(6.,float(grit.std())),-2.8,2.8)
    shade=np.clip((low-low.mean())/max(12.,float(low.std())),-1.7,1.7)
    if job['mode']==2:
        color=ref.astype('f')+(24.*grain+10.*shade)[...,None]
    else:
        # Permit generated pigment and large-scale patterns, including low frequencies.
        # Keep a little of the original surface to reduce abrupt illumination changes.
        color=.76*rgb+.24*ref+grain[...,None]*9.
        if job['stage']==1:
            # Match the size of the model's bricks to the physical courses.
            courses=cv2.resize(rgb,(128,128),interpolation=cv2.INTER_AREA)
            color=.60*np.tile(courses,(3,3,1))+.40*color
    patch=np.dstack([byte(color),mask])
    patch[mask==0]=0
    return patch

def work(folder,parent):
    from renderer import Renderer,Image,torch
    model=Renderer()
    model.draw(Image.new('RGB',(S,S),'#927352'),PROMPTS[1],1,.18)
    publish(folder/'ready.json',dict(params=model.count,model=SPEC['id'],revision=SPEC['sha'],device='MPS'))
    last=0
    while not (folder/'stop').exists():
        try:os.kill(parent,0)
        except ProcessLookupError:return
        if not (folder/'request.json').exists():
            time.sleep(.002);continue
        item=json.loads((folder/'request.json').read_text())
        if item['id']<=last:
            time.sleep(.002);continue
        t=time.perf_counter()
        last=item['id']; k=item['stage']; mode=item['mode']
        ref=cv2.imread(str(MAP/f'ref{k}.png'),cv2.IMREAD_COLOR_RGB)
        mask=cv2.imread(str(MAP/(('local' if mode==2 else 'wide')+str(k)+'.png')),0)
        src=Image.fromarray(ref)
        start=time.perf_counter()
        rgb=np.asarray(model.draw(src,PROMPTS[k],SEEDS[k],.18))
        inference=elapsed(start)
        patch=finish(item,rgb,ref,mask)
        buf=patch.tobytes()
        (folder/f'{last}.rgba').write_bytes(buf)
        info=dict(id=last,mode=mode,stage=k,seed=SEEDS[k],guide=.18,prompt=PROMPTS[k],
                  inference=inference,worker=elapsed(t),driver_MB=torch.mps.driver_allocated_memory()/1e6,
                  input=digest(ref.tobytes()),raw=digest(rgb.tobytes()),patch=digest(buf),pixels=int(np.count_nonzero(mask)))
        publish(folder/'done.json',info)
        if item.get('evidence'):
            cv2.imwrite(str(folder/f'raw{k}_{mode}.png'),rgb[:,:,::-1])
    print('Closed')
if __name__=='__main__':
    if sys.argv[1]=='prepare':prepare()
    else:
        d=Path(sys.argv[1])
        try:work(d,int(sys.argv[2]))
        except Exception:
            (d/'error.txt').write_text(traceback.format_exc());raise
