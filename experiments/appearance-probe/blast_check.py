"""Measure matched Godot captures, frame traces and effects. Never paints the scene."""
from pathlib import Path
import json,hashlib,sys
import numpy as np
import cv2
from salvo_surface import Masonry
ROOT=Path(__file__).resolve().parent
OUT=ROOT/'views/blast'
WORK=ROOT/'.work/blast'
BANK=ROOT/'wall/data/blast'
def read(src):return json.loads(src.read_text())
def sha(data):return hashlib.sha256(data).hexdigest()
def check_fight(fight):
    hp={}
    last=0
    for e in fight['events']:
        assert e['t']>=last
        last=e['t']
        if 'order' in e:continue
        assert hp.get(e['to'],4)==e['before']>0 and e['by'] and e['cause'] and e['effect']
        hp[e['to']]=max(0,e['before']-len(e['by']))
        assert hp[e['to']]==e['hp']
    assert fight['result'] and min(fight['deaths'])>0
    assert fight['deaths']==[sum(e.get('blue')==side and e.get('hp')==0 for e in fight['events']) for side in (True,False)]
def trace_stats(arr):
    return dict(fps=round(1000/np.mean(arr),2),p95=round(np.percentile(arr,95),2),p99=round(np.percentile(arr,99),2),worst=round(max(arr),2),count=len(arr),slow=int((arr>1000/30).sum()))
def aperture(bound,solid):
    # Invert the orthographic projection at each wall surface. Exclude
    # silhouettes, including interior cells crossed along the ray.
    b=np.array(bound)
    x0,y0=b.min(0).astype(int)
    x1,y1=np.ceil(b.max(0)).astype(int)
    y,x=np.mgrid[y0:y1,x0:x1]
    xy=np.stack([x+.5,y+.5],axis=-1)
    inv=np.linalg.inv(np.stack([b[4]-b[0],b[2]-b[0]]))
    valid=np.ones(x.shape,dtype=bool)
    for depth in np.linspace(0,1,35):
        uv=(xy-(b[0]+depth*(b[1]-b[0])))@inv
        a=np.floor(uv[:,:,0]*384).astype(int)
        j=np.floor((1-uv[:,:,1])*192).astype(int)
        valid&=(a>=0)&(a<384)&(j>=0)&(j<192)&(solid[j.clip(0,191),a.clip(0,383)]==0)
    valid=cv2.erode(valid.astype('uint8'),np.ones((3,3),dtype='uint8'))>0
    return y[valid],x[valid]
def optics(cam,bound,solid):
    frames=[0,36,47,52,68,83,104,134,174,232]
    def img(i,n):
        a=cv2.imread(str(WORK/f'cam{cam}_{i}_{n}.png'))
        assert a.shape==(820,1280,3)
        return a
    samples=[]
    for n in frames:
        a,b=img(1,n),img(2,n)
        if n in [0,232]:assert np.array_equal(a,b)
        diff=cv2.absdiff(a,b).max(2)
        samples.append(dict(t=n/50,pct=round(100*(diff>=16).mean(),3)))
    mask=aperture(bound,solid)
    curves=[]
    for mode in [1,2,3]:
        def points(n):
            a=cv2.imread(str(WORK/f'cam{cam}_{mode}/{n:03d}.jpg'))
            return a[mask]
        ref=points(232)
        arr=np.stack([cv2.absdiff(points(n),ref).max(1) for n in range(80,260)])
        def reach(th):
            ratio=(arr<=th).mean(1)
            i=next(i for i in range(len(arr)) if np.min(ratio[i:])>=.90)
            return round(i/50.,2)
        curves.append(dict(seconds=reach(16),sensitivity=[reach(12),reach(24)],at=[round(100*(arr[i]<=16).mean(),1) for i in [0,24,54,74,94,110,130,140]]))
    assert len(mask[0])>400
    print('view',cam,len(mask[0]),'visible',[(c['seconds'],c['sensitivity']) for c in curves],flush=True)
    return dict(differences=samples,pixels=len(mask[0]),curves=curves)
def main():
    bank=read(BANK/'bank.json')
    for a in bank['assets']:assert sha((BANK/a['name']).read_bytes())==a['sha256']
    scen=read(OUT/'scenes.json')
    perf=read(OUT/'timing.json')
    batches=read(OUT/'batches.json')
    old=read(ROOT/'views/salvo/runs.json')
    base=next(item for item in old if item['name']=='base')
    events=scen['takes'][0]['events']
    assert len(events)==4 and scen['shots']==[e['cell'] for e in base['events'] if e['kind']=='hit']
    assert [e['removed'] for e in events]==[e['removed'] for e in base['events'] if e['kind']=='hit']
    w=Masonry()
    for row in events:
        r=w.forecast(dict(cell=row['cell'],resolution=384,seed=int(row['seed'])))
        assert row['removed']==r['removed'] and sha(w.solid.tobytes())==row['solid']
    assert [e['kind'] for e in scen['through']]==['hit','miss']
    runs=scen['takes']+[x['run'] for x in perf['tests']]+scen['commands']
    for i,row in enumerate(runs):
        check_fight(row['battle'])
        if i!=len(runs)-1:assert row['battle']==base['fight']
        else:assert row['battle']==next(x for x in old if x['name']=='reserve')['fight']
        assert [x['solid'] for x in row['events']]==[x['solid'] for x in events]
    for take in scen['takes']:
        assert [round(e['at'],3) for e in take['events']]==[.64,.96,1.28,1.60]
    assert len(perf['tests'])==20 and len(scen['takes'])==8 and len(batches)==64
    times={}
    for r in perf['tests']:
        mat=np.loadtxt(OUT/(r['key']+'.csv'),delimiter=',',skiprows=1)
        delta=np.diff(mat[:,0],prepend=0)/1000.
        assert len(delta)==r['frames'] and min(delta)>0
        assert list(np.unique(mat[:,2]))==[0,1,2,3,4]
        label='%d_%d_%d'%(r['span'],r['cap'],r['choice'])
        times.setdefault(label,[]).extend(delta)
    timings={k:trace_stats(np.array(v)) for k,v in times.items()}
    burst={}
    for span in [34,12]:
        row=[]
        for mode in range(4):
            a=np.array([b['us']/1000/b['count'] for b in batches if b['span']==span and b['mode']==mode])
            assert len(a)==8
            row.append(dict(median=round(np.median(a),3),min=round(min(a),3),max=round(max(a),3)))
        burst[span]=row
    print('measure',timings,'burst',burst,flush=True)
    dims=[(2560,1640),(2560,1640),(1920,1080)]
    for i,label in enumerate(['cam0','cam1','compare']):
        video=cv2.VideoCapture(str(OUT/(label+'.mp4')))
        assert tuple(int(video.get(k)) for k in [3,4])==dims[i]
        assert int(video.get(5))==50 and int(video.get(7))==(260 if i<2 else 795)
        for frame in [0,36,83,104,232]:
            video.set(1,frame)
            ok,img=video.read()
            assert ok
            if i<2:
                for m in range(4):
                    xx,yy=m%2*1280,m//2*820
                    source=cv2.imread(str(WORK/f'cam{i}_{m}/{frame:03d}.jpg'))
                    assert cv2.absdiff(img[yy:yy+820,xx:xx+1280],source).mean()<4
        video.release()
    views=[optics(i,scen['takes'][i*4]['bound'],w.solid) for i in range(2)]
    data=dict(time=timings,batch=burst,views=views,materials=bank['elapsed_ms'],mlx=max(a['peak'] for a in bank['assets']),memory=perf['image_bytes'],load_ms=perf['map_us']/1000,device=perf['adapter'],battles=[r['battle'] for r in scen['commands']])
    (OUT/'report.js').write_text('window.blast='+json.dumps(data,ensure_ascii=False,indent=1)+';\n')
    print('PASS 8 synchronized takes, 20 timed salvos, 64 bursts, confirmed hit masks, miss and two real combat choices.')
if __name__=='__main__':main()
