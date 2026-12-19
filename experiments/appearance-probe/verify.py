"""Offline regression checks on actual renders and input, masks and raw output."""
from pathlib import Path
import json
import hashlib
import numpy as np
from PIL import Image

ROOT=Path(__file__).resolve().parent
DATA=ROOT/'wall/data'

def check():
    base=np.asarray(Image.open(DATA/'brick.png'))
    for k in ('clean','rifle','tank','bomb'):
        files=[ROOT/f'views/{k}_{i}.jpg' for i in range(3)]
        shots=[np.asarray(Image.open(p)) for p in files]
        assert all(shot.shape==shots[0].shape and shot.std()>12 for shot in shots)
        assert np.any(shots[0]!=shots[1])
        geom=np.asarray(Image.open(DATA/f'{k}_shape.png'))
        hole=geom[...,0]>128
        if k=='clean':
            assert not geom.any() and np.array_equal(shots[1],shots[2])
            continue
        if k=='rifle':assert not hole.any() and geom[...,1].max()>100
        if k=='tank':assert hole[96,217] and not hole[0].any() and not hole[-1].any()
        if k=='bomb':assert hole[0].any() and hole[-1].any()
        for folder in [DATA,DATA/'direct']:
            evidence=json.loads((folder/'wall.json').read_text())[k]
            raw=Image.open(folder/f'{k}_raw.png')
            assert raw.size==(512,512) and hashlib.sha256(raw.tobytes()).hexdigest()==evidence['raw_sha256']
        mask=np.asarray(Image.open(DATA/f'{k}_mask.png'))>0
        plain=np.asarray(Image.open(DATA/f'{k}_plain.png'))
        enhanced=np.asarray(Image.open(DATA/f'{k}_model.png'))
        assert np.array_equal(base[~mask],enhanced[~mask])
        assert np.array_equal(plain[~mask],enhanced[~mask])
        assert np.any(shots[1]!=shots[2])
        changed=np.count_nonzero(np.any(enhanced!=plain,axis=-1))
        assert changed==json.loads((DATA/'wall.json').read_text())[k]['altered']
        print(k,'mask-exterior identical, changed pixels inside region',changed)
    print('PASS 12 Godot views, 6 model outputs, geometry rasters and texture bounds')

def daylight():
    path=DATA/'daylight'
    for f, spec in json.loads((path/'maps.json').read_text()).items():
        blob=(path/f).read_bytes()
        assert len(blob)==spec['size'] and hashlib.md5(blob).hexdigest()==spec['md5']
    views=ROOT/'views'
    runs=json.loads((views/'defense.json').read_text())
    for key in ['clean','rifle','tank','bomb']:
        real=np.asarray(Image.open(views/f'{key}_3.jpg'))
        old=np.asarray(Image.open(views/f'{key}_2.jpg'))
        assert real.shape==old.shape and real.std()>12 and not np.array_equal(real,old)
        control=np.asarray(Image.open(path/f'{key}.png'))
        if key=='clean':
            assert not control.any()
        else:
            allowed=np.asarray(Image.open(DATA/f'{key}_mask.png'))>0
            assert control[allowed].any() and not control[~allowed].any()
        case=runs[key]
        assert case['watch']['deaths']!=case['reinforce']['deaths']
        for run in case.values():
            assert run['central_sight']==(key in ('tank','bomb'))
            hp={}
            totals=[0,0]
            prev=0
            for event in run['events']:
                assert prev<=event['t']<=run['ticks']
                prev=event['t']
                if 'order' in event: continue
                name=event['to']
                assert event['effect'] and event['cause'] and event['by']
                assert hp.get(name,4)==event['before']>0
                hp[name]=max(0,event['before']-len(event['by']))
                assert hp[name]==event['hp']
                if not hp[name]:totals[0 if event['blue'] else 1]+=1
            assert min(totals)>0 and totals==run['deaths']
    assert runs['tank']['watch']['result']!=runs['tank']['reinforce']['result']
    for k in ['perspective','daylight','breach_close','daylight_controls','result_watch','result_reinforce','exchange']:
        Image.open(views/(k+'.jpg')).verify()
    print('PASS 9 source maps, 4 daylight views and masks, 8 combat traces and additional shots')


if __name__=='__main__':
    check()
    daylight()
