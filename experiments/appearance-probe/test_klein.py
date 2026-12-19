"""Verify provenance, rendered differences, combat event parity and timing coverage."""
from pathlib import Path
import hashlib, json
import numpy as np
from PIL import Image
from fetch_klein import SPEC

ROOT=Path(__file__).resolve().parent
VIEWS=ROOT/'views'
DIR=VIEWS/'klein'
DATA=ROOT/'wall/data/klein'


def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def verify():
    def load(name):
        return json.loads((DIR/name).read_text())
    live=load('live_runs.json')
    base=json.loads((VIEWS/'defense.json').read_text())
    report=load('report.json')
    assert len(live)==12
    ids=set()
    for row in live:
        key=row['case']
        name=row['name']
        assert row['wall_match'] and row['deaths']==base[key][row['order']]['deaths']
        assert row['result']==base[key][row['order']]['result']
        assert report['runs'][name]['full']['frames']>=100
        gen=row['generation']
        if not gen:
            assert name in ['baseline','resident']
            assert row['resident']==(name=='resident')
            continue
        ids.add(gen['id'])
        assert gen['model']==SPEC['id'] and gen['revision']==SPEC['sha']
        assert gen['bits']==gen['steps']==4 and gen['key']==key
        ref=DATA/(key+('_small.png' if gen['small'] else '_ref.png'))
        assert sha(ref)==gen['input_sha256']
        raw=DIR/(name+'_raw.png')
        assert sha(raw)==gen['output_sha256']
        assert Image.open(raw).size==Image.open(ref).size==(gen['width'],gen['height'])
        assert gen['inference_ms']>0 and gen['worker_ms']>=gen['inference_ms']
        assert row['tick_request']>=1 and row['request_at_us']<row['returned_at_us']
        if name in ['warm1','warm2','small1','rifle','bomb']:
            a=np.asarray(Image.open(VIEWS/(key+'_3.jpg')),dtype=float)
            b=np.asarray(Image.open(DIR/(name+'.jpg')),dtype=float)
            assert a.shape==b.shape
            delta=np.abs(b-a)
            change=(delta.max(axis=2)>12)
            # The outer strip is far away from the projected damage region.
            print(name,'pixels over 12/255',change.sum(),'leftmost 48 columns',change[:,:48].sum())
            assert change.sum()>150 and change[:,:48].mean()<.003
            if name in ['warm1','rifle','bomb']:
                assert sha(DATA/(key+'_4b.png'))==sha(raw)
    assert len(ids)==10 and sha(DIR/'warm1_raw.png')!=sha(DIR/'warm2_raw.png')
    b=load('bridge_runs.json')
    assert not b[0]['requests'] and report['runs']['bridge_base']['active'] is None
    assert load('bridge_warmup.json')['id']==1 and b[1]['requests'][0]['id']==2
    assert b[0]['events']==b[1]['events'] and b[0]['result']==b[1]['result']
    assert b[2]['result']['held'] and not b[0]['result']['held']
    for run in b:
        assert min(run['result']['down'])>0 and run['events']
        if run['name']!='bridge_base':
            assert len(run['requests'])>=1 and all(x['model']==SPEC['id'] for x in run['requests'])
    print("PASS local 4-bit edits, rendered patches, gameplay and frame samples")


if __name__=='__main__': verify()
