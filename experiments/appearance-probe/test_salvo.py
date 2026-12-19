"""Verify model provenance, all four writes, restoration and the weapon sight control."""
from pathlib import Path
from tempfile import TemporaryDirectory
import json, hashlib
from salvo_surface import Masonry, W,H,NX,NY,SIDE,cv2,np
from salvo_worker import Service,publish,finish,png
from fetch import SPEC
from measure_salvo import DIR, summarize

def load(name):return json.loads((DIR/name).read_text())
def sha(buf):return hashlib.sha256(buf).hexdigest()

def check_trace(folder,events):
    d=DIR/folder
    full=np.zeros((H,W,4),dtype='uint8')
    world=Masonry()
    old=np.ones((NY,NX),dtype='uint8')
    hashes=set()
    snapshots=[]
    for v in range(1,5):
        h=next(e for e in events if e['kind']=='hit' and e['v']==v)
        p=next(e for e in events if e['kind']=='patch' and e['v']==v)
        info=p['info']
        assert info['model']==SPEC['id'] and info['revision']==SPEC['sha']
        a=world.forecast(dict(cell=h['cell'],seed=int(info['seed']),resolution=int(info['resolution'])))
        assert p['box']==h['box']==a['box']
        assert (d/f'{v}_solid.bin').read_bytes()==world.solid.tobytes()
        assert np.all(world.solid<=old) and old.sum()-world.solid.sum()==h['removed']
        old=world.solid.copy()
        assert sha((d/f'{v}_ref.png').read_bytes())==info['input_sha256']==sha(png(a['ref']))
        path=d/f'{v}_raw.png'
        assert sha(path.read_bytes())==info['output_sha256']
        hashes.add(info['output_sha256'])
        raw=cv2.imread(str(path),cv2.IMREAD_COLOR_RGB)
        assert raw.shape[:2]==(info['resolution'],)*2
        rgb=cv2.resize(raw,(SIDE,SIDE),interpolation=cv2.INTER_CUBIC)
        patch=finish(a,rgb)
        assert sha(patch.tobytes())==p['sha']==sha((d/f'{v}_patch.rgba').read_bytes())
        assert np.array_equal(patch[:,:,3],cv2.imread(str(d/f'{v}_mask.png'),0))
        x,y,w,l=a['box']
        region=full[y:y+l,x:x+w]
        write=patch[:,:,3]>0
        assert not (write & (region[:,:,3]>0)).any()
        assert write.sum()==p['pixels'] and write.any()
        region[write]=patch[write]
        if folder=='gallery':
            preview=cv2.imread(str(d/f'{v}_patch.png'),cv2.IMREAD_UNCHANGED)
            assert preview is not None and preview.shape==patch.shape
            assert np.array_equal(cv2.cvtColor(preview,cv2.COLOR_BGRA2RGBA),patch)
            readback=(DIR/f'step{v}.rgba').read_bytes()
            assert readback==full.tobytes(),f'shot {v} overwrote a previous mark'
            snapshots.append(sha(readback))
            baseline=cv2.imread(str(DIR/f'step{v}_1.jpg'))
            image=cv2.imread(str(DIR/f'step{v}_2.jpg'))
            diff=cv2.absdiff(baseline,image)
            assert (diff.max(axis=2)>15).sum()>1000
            assert not diff[:,:48].any()
    assert len(hashes)==4 and a['overlap']>0
    assert (d/'atlas.rgba').read_bytes()==full.tobytes()
    print(folder,'OK, only new pixels written, total',np.count_nonzero(full[:,:,3]))
    return snapshots

def test_restore(events):
    with TemporaryDirectory() as tmp:
        work=Path(tmp)
        cache=work/'save'
        service=Service(work,cache)
        for v in range(1,5):
            h=next(e for e in events if e.get('v')==v and e['kind']=='hit')
            p=next(e for e in events if e.get('v')==v and e['kind']=='patch')
            shot=dict(epoch=0,op='fire',seq=v,cell=h['cell'],seed=int(p['info']['seed']),
                      resolution=384,render=True,early=True)
            service.handle(shot)
            service.handle(dict(op='commit',epoch=0,v=v))
            item=service.jobs.popleft()
            service.pipe=work
            (work/'impact.png').write_bytes((DIR/f'gallery/{v}_raw.png').read_bytes())
            item['dispatch']=item['at']
            service.complete(item,p['info'])
        # A shot still in flight at shutdown must not enter the committed history.
        service.handle(dict(shot,seq=5,cell=[8,8]))
        service.close()
        s=Service(work,cache)
        assert len(s.saved)==4 and not s.jobs
        assert (work/'init0.rgba').read_bytes()==(DIR/'gallery/atlas.rgba').read_bytes()
        assert s.wall.solid.tobytes()==(DIR/'gallery/4_solid.bin').read_bytes()
        s.cached(2).write_bytes(b'incomplete')
        s.close()
        s=Service(work,cache)
        assert [job['shot']['v'] for job in s.jobs]==[2] and len(s.saved)==4
        assert 'sha' not in s.saved[1]
        assert all('sha' in s.saved[k] for k in [0,2,3])
        s.close()
    print("PASS resume with identical occupancy and atlas, ignore uncommitted fire, request only missing data")

def main():
    rounds=load('runs.json')
    report=load('summary.json')
    for r in rounds:
        assert report[r['name']]==summarize(r)
        if r['name'] in ['early','reactive','small','fast']:check_trace(r['name'],r['events'])
        losses=[0,0]
        for e in r['fight']['events']:
            if 'hp' in e:
                assert e['by'] and e['to'] and e['cause'] and e['effect']
                if e['hp']==0:losses[0 if e['blue'] else 1]+=1
        assert min(losses)>0 and losses==r['fight']['deaths']
    g=load('gallery.json')
    assert g[-1]['kind']=='miss'
    hashes=check_trace('gallery',g)
    test_restore(g)
    print('PASS eight battles, cumulative write hashes',*[s[:12] for s in hashes])

if __name__=='__main__':main()
