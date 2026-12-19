"""Secondary check, independent of main 57. Change starting posts only.
An observation is eligible when the very same objects stay selectable across
a real shot and the stated switch cost produces disjoint acceptable sets."""
from freeze import *
from capture import execute
import tempfile, shutil

def record(src,folder):
    anchors=[]
    setups=[]
    for x,y in ((325,3),(330,3),(338,3),(346,3)):
        for flip in (False,True):
            posts=[[x,-10],[x-y,28],[360,-28],[376,12],[418,0]]
            if flip: posts[0],posts[1]=posts[1],posts[0]
            setups.append(posts)
    for n,posts in enumerate(setups):
        with tempfile.TemporaryDirectory() as tmp:
            stage=Path(tmp)/'game'
            shutil.copytree(src,stage,ignore=shutil.ignore_patterns('.godot','战斗验收'))
            f=stage/'bridges/field.gd'
            original=f.read_text()
            token='for i in (slots.size() if main==lane else 2):'
            assert original.count(token)==1
            f.write_text(original.replace(token,'if lane==0:\n\t\t\tslots = '+encode(posts)+'\n\t\t'+token))
            trials=[dict(actor='林川',main=0,watch=0,send=send,lane=lane,key=f'cross{n}/{tag}',layout='cross',north=posts)
                    for send,lane,tag in [(-1000000,-1,'hold'),(5000000,0,'north5')]]
            plain,observed=execute(stage,trials,False),execute(stage,trials)
            for a,b in zip(plain,observed):
                assert a['entries']==b['entries'] and a['events']==b['events'] and a['result']==b['result']
                assert min(b['result']['down'])>0
                anchors.append(b)
    folder.mkdir(exist_ok=True,parents=True)
    (folder/'trace.jsonl.gz').write_bytes(gzip.compress(''.join(encode(a)+'\n' for a in anchors).encode(),mtime=0))
    label(folder)
def label(folder):
    requests,keys=[],[]
    for row in map(json.loads,gzip.open(folder/'trace.jsonl.gz','rt')):
        if row['config']['lane']!=-1:continue
        frames=row['frames']
        fired={s['at'] for s in row['events'] if any(j['by']=='林川' for j in s['shots'])}
        for a,b in zip(frames,frames[1:]):
            if not (a['at']in fired and b['at']==a['at']+row['step'] and
                    len(a['order'])>=2 and a['order']==b['order'] and a['current']==b['current']):continue
            if set(assessment(a)[0])&set(assessment(b)[0]):continue
            for f in [a,b]:
                label,why,group=assessment(f)
                ident=f'P{len(keys)+1:02d}'
                test=dict(state=state(f,row['line']),questions=dict(contact=dict(type='choice',
                    instructions=PROMPT,criteria=dict.fromkeys(f['order']))))
                requests.append(dict(id=ident,request=test))
                keys.append(dict(id=ident,accepted=label,why=why,branch=group,at=f['at'],rule=f['rule'],
                                 current=f['current'],anchor=row['config']['key']))
            break
    write(folder/'requests.jsonl',requests)
    write(folder/'key.jsonl',keys)
    manifest=dict(hashes={f:digest(folder/f)for f in ['trace.jsonl.gz','requests.jsonl','key.jsonl']},
                  sources={f:digest(ROOT/f) for f in ['paired.py','freeze.py','capture.py','record.gd','criteria.md']},n=len(keys))
    (folder/'lock.json').write_text(json.dumps(manifest,indent=2)+'\n')
    print(len(keys)//2,'pairs',[(k['anchor'],k['at'],k['accepted'])for k in keys])
if __name__=='__main__':record(Path(sys.argv[1]),Path(sys.argv[2]))
