"""Inspect the existing contact reduction, in a throwaway tree. No new actions."""
from pathlib import Path
import json, hashlib, os, shutil, subprocess, tempfile, sys
D=Path(__file__).resolve().parent
def digest(p):
    return hashlib.sha256(p.read_bytes()).hexdigest()
def instrument(tmp):
    contact=tmp/"bridges/contact.gd"
    text=contact.read_text()
    # Split the range and running minimum already used in scan. Preserve
    # original evaluation and tie order. Record only already-seen fragments.
    def insert(before,after):
        nonlocal text
        assert text.count(before)==1,before
        text=text.replace(before,after)
    insert('var watch: int','var recorder: Callable\nvar watch: int')
    insert('\t\tfor field in senses.observed_fields', '''\t\tvar radius = best
\t\tvar active = []
\t\tfor field in senses.observed_fields''')
    insert('\t\t\tif not fallen and d<=best:', '''\t\t\tif not fallen and d<=radius:
\t\t\t\tactive.append(e)
\t\t\tif not fallen and d<=best:''')
    insert('\treturn {"aim":contacts', '''\t\tif recorder.is_valid():
\t\t\trecorder.call(who,at,active,u,memory,contacts.get(who,""))
\treturn {"aim":contacts''')
    contact.write_text(text)
def execute(src,trials,hook=True,layout='stock'):
    with tempfile.TemporaryDirectory() as work:
        tmp=Path(work)/"game"
        shutil.copytree(src,tmp,ignore=shutil.ignore_patterns(".godot","战斗验收"))
        shutil.copyfile(D/"record.gd",tmp/"record.gd")
        if layout!='stock':
            # Scenario control only. Exchange starting posts among the same
            # northern actors. All actors, formulas and decision rules stay intact.
            f=tmp/"bridges/field.gd"
            s=f.read_text()
            fragment='start[id] = unit(lane,slots[i][0],y+slots[i][1])'
            assert s.count(fragment)==1
            if layout.startswith('close'):
                # Extra spacing control, five posts at the north end of the
                # same bridge. No changes after the initial deployment.
                s=s.replace('for i in (slots.size() if main==lane else 2):',
                    'if lane==0:\n\t\t\tslots = [[325,-28],[326,11],[328,-10],[330,28],[333,0]]\n\t\tfor i in (slots.size() if main==lane else 2):')
            index={'pair':'(i ^ 1) if i<4 else i','reverse':'(slots.size() if main==lane else 2)-1-i',
                   'close':'i','close-mix':'(i * 2 + 3) % slots.size()'}[layout]
            f.write_text(s.replace(fragment,'var seat := ('+index+') if lane==0 else i\n\t\t\t'+fragment.replace('[i]','[seat]')))
        if hook:instrument(tmp)
        (tmp/"runs.json").write_text(json.dumps([dict(t,tap=hook) for t in trials]))
        cmd=[os.getenv('GODOT','/Applications/Godot.app/Contents/MacOS/Godot'),'--headless','--path',str(tmp),
             '--script','res://record.gd','--log-file',work+'/log','--quit-after','20']
        log=subprocess.check_output(cmd,env=dict(os.environ,HOME=work),text=True,stderr=subprocess.STDOUT,timeout=100)
        if "SCRIPT ERROR" in log or "RECORDED " not in log: raise RuntimeError(log[:900])
        return [json.loads(l) for l in (tmp/'out.jsonl').read_text().splitlines()]
def trials():
    for main in (0,1):
        for watch in (0,1):
            for lane,time in [(-1,-1),(0,5),(1,5),(0,11),(1,11),(0,8),(1,8)]:
                yield dict(main=main,watch=watch,actor='林川',lane=lane,send=time*1000000,
                           key=f'{main}{watch}-'+('hold' if lane<0 else ('north','south')[lane]+str(time)))
def capture(src,dest):
    dest.mkdir(exist_ok=True,parents=True)
    group=list(trials())
    plain,rows=[],[]
    for layout in ('stock','pair','reverse','close','close-mix'):
        anchors=['00-north5','00-hold','01-hold','01-north5']
        if layout=='pair': anchors.extend(['10-hold','11-hold'])
        batch=[dict(t,layout=layout) for t in group if layout=='stock' or t["key"] in anchors]
        plain.extend(execute(src,batch,False,layout))
        rows.extend(execute(src,batch,True,layout))
    assert len(rows)==len(plain)==len(group)+18
    for a,b in zip(plain,rows):
        for k in ['events','result','entries']: assert a[k]==b[k],b['config']
        hp={}
        for step in b["events"]:
            for loss in step["losses"]:
                uid=loss["id"]
                hp[uid]=max(0,hp.get(uid,2)-len(loss["by"]))
                assert hp[uid]==loss["hp"]
                assert all(any(shot["to"]==uid and shot["by"]==by for shot in step["shots"]) for by in loss["by"])
        assert min(b['result']['down'])>0
    (dest/'trace.jsonl').write_text(''.join(json.dumps(r,ensure_ascii=False,separators=(',',':'))+'\n' for r in rows))
    (dest/'engine.json').write_text(json.dumps({str(f.relative_to(src)):digest(f)
        for f in sorted(src.rglob('*.gd')) if str(f.relative_to(src)).split('/')[0] in
        ('core','cognition','bridges','assembly.gd') and f.name not in ('command.gd','board.gd','chart.gd')},indent=2)+'\n')
    print('identical events, result and personal ledger in',len(rows),'control pairs')
if __name__=='__main__':
    capture(Path(sys.argv[1]),Path(sys.argv[2]))
