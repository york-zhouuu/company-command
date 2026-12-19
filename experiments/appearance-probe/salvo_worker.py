"""Ordered forecasts for a single wall. Only a Godot impact acknowledgement can enter the save."""
from pathlib import Path
from collections import deque
import argparse, os, sys, json, hashlib, time, subprocess, traceback, shutil, secrets, fcntl
from salvo_surface import Masonry, W,H,SIDE,cv2,np
from sdxs_worker import publish, elapsed
ROOT=Path(__file__).resolve().parent

def read(path):return json.loads(path.read_bytes())
def sha(buf):return hashlib.sha256(buf).hexdigest()
def png(rgb):
    pixels=cv2.cvtColor(rgb,cv2.COLOR_RGB2BGR) if rgb.ndim==3 else rgb
    return cv2.imencode('.png',pixels,[cv2.IMWRITE_PNG_COMPRESSION,1])[1].tobytes()

def finish(area,rgb):
    # The raw generation supplies irregular chipped mineral detail, not structural lines.
    # Reject the model's large masonry shapes by removing low frequencies.
    lum=cv2.cvtColor(rgb,cv2.COLOR_RGB2GRAY).astype('f')
    blur=cv2.GaussianBlur(lum,(0,0),1.5)
    low=cv2.GaussianBlur(lum,(0,0),9.)
    grit=(lum-blur)*1.65+(blur-low)*.94
    grain=np.clip(grit/max(6.,float(grit.std())),-2.8,2.8)
    shade=np.clip((low-low.mean())/max(12.,float(low.std())),-1.7,1.7)
    chip,soot,crack,pit=cv2.split(area['scar'].astype('f')/255.)
    clay=np.array([166,105,72],dtype='f')
    mortar=np.array([216,203,176],dtype='f')
    vein=np.clip(.31+.37*shade+.19*grain,0,1)
    mineral=clay+(mortar-clay)*vein[...,None]
    fire=np.clip(soot*(.64-.25*shade),0,.86)
    scuff=area['base']*(1.-fire[...,None]*.45)
    cut=np.clip(chip*.93+.18*shade*soot,0,1)
    tint=scuff+(mineral-scuff)*cut[...,None]
    tint+=((13.+22.*chip)*grain+8.*shade)[...,None]
    tint*=(1.-.86*crack[...,None])*(1.-.44*pit[...,None])
    patch=np.dstack([np.clip(tint,0,255).astype('uint8'),area['alpha']])
    patch[area['alpha']==0]=0
    return patch

class Service:
    def __init__(self,folder,cachedir,evidence=None):
        self.root=folder
        self.cache=cachedir
        self.cache.mkdir(exist_ok=True,parents=True)
        self.lock=(self.cache/'lock').open('a')
        fcntl.flock(self.lock,fcntl.LOCK_EX|fcntl.LOCK_NB)
        self.file=self.cache/'last.json'
        self.out=evidence
        self.model=None
        self.active=None
        self.ready=False
        self.jobs=deque()
        self.serial=self.event=self.epoch=0
        self.enabled=False
        self.open_wall(False)

    def send(self,kind,**kw):
        self.event+=1
        publish(self.root/f'e{self.event}.json',dict(kind=kind,epoch=self.epoch,**kw))

    def open_wall(self,clear):
        self.jobs.clear()
        self.accepted={}
        self.saved=[]
        self.wall=Masonry()
        if clear or not self.file.exists():
            self.uid=secrets.token_hex(8)
            self.save()
            if clear:
                for p in self.cache.glob('*.rgba'):p.unlink()
        else:
            old=read(self.file)
            assert old['schema']==1
            self.uid=old['uid']
            self.saved=old['shots']
        canvas=np.zeros((H,W,4),dtype='uint8')
        completed=0
        for shot in self.saved:
            area=self.wall.forecast(shot)
            assert area and area['version']==shot['v']
            path=self.cached(shot['v'])
            if shot.get('sha') and path.exists() and sha(path.read_bytes())==shot['sha']:
                patch=np.fromfile(path,'uint8').reshape(SIDE,SIDE,4)
                assert np.array_equal(patch[:,:,3],area['alpha'])
                x,y,w,h=area['box']
                keep=area['alpha']>0
                canvas[y:y+h,x:x+w][keep]=patch[keep]
                completed+=1
            elif shot['render'] and area['alpha'].any():
                shot.pop('sha',None)
                self.enqueue(shot,area,True)
        path=f'init{self.epoch}'
        self.wall.export(self.root/(path+'.bin'))
        canvas.tofile(self.root/(path+'.rgba'))
        self.send('online',file=path,shots=self.saved,count=completed)

    def save(self):
        publish(self.file,dict(schema=1,uid=self.uid,shots=self.saved))

    def cached(self,v):
        return self.cache/f'{self.uid}-{v}.rgba'

    def enqueue(self,shot,area,can_run):
        self.jobs.append(dict(shot=shot,area=area,can_run=can_run,at=time.perf_counter(),epoch=self.epoch))

    def handle(self,cmd):
        op=cmd['op']
        if op=='activate':
            self.enabled=True
            if self.model is None:self.start()
            return
        if op=='reset':
            self.epoch=cmd['epoch']
            self.open_wall(True)
            return
        if cmd['epoch']!=self.epoch:return
        v=cmd.get('v')
        if op=='commit':
            assert len(self.saved)+1==v
            shot=self.accepted.pop(v)
            self.saved.append(shot)
            self.save()
            for item in self.jobs:
                if item['shot']['v']==v:item['can_run']=True
            return
        assert op=='fire'
        t=time.perf_counter()
        shot={key:cmd[key] for key in ('cell','seed','resolution','render')}
        previous=self.wall.version
        area=self.wall.forecast(shot)
        if not area:
            self.send('miss',seq=cmd['seq'],previous=previous)
            return
        v=shot['v']=area['version']
        self.accepted[v]=shot
        render=shot['render'] and bool(area['alpha'].any())
        shot['render']=render
        if render:
            self.enqueue(shot,area,cmd['early'])
            self.dispatch()
        path=f's{cmd["seq"]}.bin'
        self.wall.export(self.root/path)
        self.send('forecast',seq=cmd['seq'],v=v,previous=previous,file=path,render=render,
                  box=area['box'],removed=area['removed'],overlap=area['overlap'],cpu_ms=elapsed(t))
        if self.out:
            (self.out/f'{v}_solid.bin').write_bytes(self.wall.solid.tobytes())
            (self.out/f'{v}_mask.png').write_bytes(png(area['alpha']))

    def start(self):
        self.pipe=self.root/'model'
        self.pipe.mkdir(exist_ok=True)
        self.model=subprocess.Popen([sys.executable,'-B',str(ROOT/'sdxs_worker.py'),str(self.pipe),str(os.getpid())],cwd=ROOT)

    def dispatch(self):
        if not self.enabled or self.active or not self.jobs or not self.jobs[0]['can_run']:return
        item=self.active=self.jobs.popleft()
        shot=item['shot']
        self.serial+=1
        ref=png(item['area']['ref'])
        if self.out:(self.out/f"{shot['v']}_ref.png").write_bytes(ref)
        (self.pipe/'impact_ref.png').write_bytes(ref)
        task=dict(id=self.serial,seed=shot['seed'],resolution=shot['resolution'],key='impact',
                  reference_sha256=sha(ref))
        item['dispatch']=time.perf_counter()
        publish(self.pipe/'request.json',task)
        self.send('start',v=shot['v'],queue_ms=elapsed(item['at']))

    def update_model(self):
        if not self.enabled:return
        if self.model.poll() is not None or (self.pipe/'failed.json').exists():
            self.enabled=False
            self.send('degraded')
            return
        if not self.ready and (self.pipe/'ready.json').exists():
            self.ready=True
            self.send('loaded',metrics=read(self.pipe/'ready.json'))
        if self.active and (self.pipe/'done.json').exists():
            info=read(self.pipe/'done.json')
            if int(info['id'])==self.serial:
                item=self.active
                self.active=None
                if item['epoch']==self.epoch:self.complete(item,info)
        self.dispatch()

    def complete(self,item,info):
        area=item['area']
        shot=item['shot']
        v=shot['v']
        raw=(self.pipe/'impact.png').read_bytes()
        assert info['output_sha256']==sha(raw) and info['seed']==shot['seed']
        assert info['input_sha256']==info['reference_sha256']
        rgb=cv2.imdecode(np.frombuffer(raw,'uint8'),cv2.IMREAD_COLOR_RGB)
        assert tuple(rgb.shape[:2])==(shot['resolution'],)*2
        rgb=cv2.resize(rgb,(SIDE,SIDE),interpolation=cv2.INTER_CUBIC)
        patch=finish(area,rgb)
        buf=patch.tobytes()
        path=self.cached(v)
        path.with_suffix('.tmp').write_bytes(buf)
        path.with_suffix('.tmp').replace(path)
        shot['sha']=sha(buf)
        if v<=len(self.saved):self.save()
        name=f'patch{self.serial}.rgba'
        (self.root/name).write_bytes(buf)
        self.send('texture',v=v,file=name,box=area['box'],info=info,sha=shot['sha'],
                  pixels=int(np.count_nonzero(area['alpha'])),work_ms=elapsed(item['dispatch']))
        if self.out:
            (self.out/f'{v}_raw.png').write_bytes(raw)
            (self.out/f'{v}_patch.rgba').write_bytes(buf)

    def close(self):
        if self.model:
            (self.pipe/'stop').touch()
            try:self.model.wait(timeout=45)
            except subprocess.TimeoutExpired:self.model.terminate()
        for v in self.accepted:
            self.cached(v).unlink(missing_ok=True)
        self.lock.close()

def serve(folder,parent,trial):
    index=1
    lab=folder.parent.name=='salvo'
    cache=folder/'cache' if trial else ROOT/'.cache/wall-salvo-sdxs-v1'
    if trial:assert lab
    run=None
    try:
        run=Service(folder,cache,folder/'samples' if trial else None)
        if trial:run.out.mkdir(exist_ok=True)
        while True:
            src=folder/f'q{index}.json'
            if src.exists():
                msg=read(src)
                src.unlink()
                index+=1
                if msg['op']=='stop':break
                run.handle(msg)
            else:
                try:os.kill(parent,0)
                except ProcessLookupError:break
                time.sleep(.004)
            run.update_model()
    except Exception:
        (folder/'error.txt').write_text(traceback.format_exc())
        raise
    finally:
        if run:run.close()
    if not trial and folder.resolve().parent==(ROOT/'.work/salvo').resolve():
        shutil.rmtree(folder,ignore_errors=True)

if __name__=='__main__':
    parser=argparse.ArgumentParser()
    parser.add_argument('folder',type=Path)
    parser.add_argument('parent',type=int)
    parser.add_argument('--trial',action='store_true')
    args=parser.parse_args()
    serve(args.folder,args.parent,args.trial)
