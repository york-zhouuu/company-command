"""Seal a narrow observation-choice diagnostic before examining model outputs."""
import collections, gzip, hashlib, json, sys
from pathlib import Path
from capture import digest

ROOT=Path(__file__).resolve().parent
PROMPT=("你是北桥守桥员林川。只在本轮可选对象中选择一个。若原对象仍可选，且换人会延误本次动作，就继续原对象。"
        "否则选离警戒线最近的活动对象（横坐标越小越近，与最前者相差不超过1.8也可）。只根据本人所知。")
def encode(x):
    return json.dumps(x,ensure_ascii=False,separators=(',',':'))
def write(path,rows):
    path.write_text(''.join(encode(x)+'\n' for x in rows))
def assessment(f):
    """Evaluate against only the visible text and current progress; no rule or world."""
    options=f['order']
    current=f['current']
    # The 1.2 s acquisition time from Engagement.exchange only costs the
    # difference when the current cooldown would already consume some of it.
    loss=max(0,1200000-max(0,f['ready']-f['at']))
    x={o:round(float(f['choices'][o]['value'].rsplit(' · ',1)[1].split(',')[0])*10) for o in options}
    lead=min(x.values())
    closest=[o for o in options if x[o]-lead<=18]
    costly=current in options and loss>0
    valid=[current] if costly else closest
    why=('原对象仍可选，切换延误 %.1f 秒'%(loss/1e6)) if costly else (
         '无有效原对象' if current not in options else '切换不额外延误')+'，领先横坐标为 %.1f，容差 1.8'%(lead/10)
    return valid,why,'stay' if costly else ('free' if current in options else 'replace')
def state(f,line):
    rows=[f"我在北桥，守住横坐标{line:g}的警戒线。现在{f['at']/1e6:.1f}秒。位置记录按横坐标、纵坐标排列。",
          "我正在跟踪 "+(f['current'] or '无')+"。原动作剩余 %.1f 秒。换人至少需要1.2秒，与剩余时间取较大值。"%(
              max(f['ready']-f['at'],0)/1e6),"我此刻记得"]
    for ref,seen,processed,kind,field,text in sorted(f['brief'],key=lambda e:(e[1],e[4])):
        assert seen<=processed<=f['at']
        rows.append(f"{seen/1e6:.1f}秒 {kind}　{text}")
    for who in f["order"]:
        c=f["choices"][who]
        assert any(e[0]==c["id"] and e[4]==who and e[5]==c["value"] for e in f["brief"])
    return '\n'.join(rows)
def menu_events(r):
    last=set()
    for f in r["frames"]:
        present=set(f['order'])
        assert len(present)==len(f['order']) and present==set(f["choices"])
        if last!=present or (present and f['at']>=f['ready']):
            yield f,("change" if last!=present else "ready"),sorted(present-last),sorted(last-present)
        last=present
def freeze(src,dest):
    dest.mkdir(exist_ok=True,parents=True)
    rows=list(map(json.loads,(src/'trace.jsonl').read_text().splitlines()))
    assert len(rows)==46
    (dest/'engine.json').write_bytes((src/'engine.json').read_bytes())
    (dest/'trace.jsonl.gz').write_bytes(gzip.compress((src/'trace.jsonl').read_bytes(),mtime=0))
    requests,answers,plays,refs=[],[],[],{}
    for r in rows:
        c=r['config']
        key=c['layout']+'/'+c['key']
        audit=dict(run=key,line=r['line'],config=c,result=r['result'],losses=[
            dict(us=s['at'],**loss) for s in r['events'] for loss in s['losses']])
        audit['actor_entries']=len(r['entries'])
        audit['points']=[]
        for f,reason,inbound,outbound in menu_events(r):
            p=dict(us=f['at'],rule=f['rule'],added=inbound,removed=outbound,menu=f['order'],trigger=reason)
            audit['points'].append(p)
            if len(f['order'])<2:
                continue
            s=state(f,r['line'])
            test=dict(state=s,questions=dict(contact=dict(type='choice',instructions=PROMPT,
                criteria=dict.fromkeys(f['order']))))
            h=hashlib.sha256(encode(test).encode()).hexdigest()
            label,why,group=assessment(f)
            if h not in refs:
                ident=f'B{len(requests)+1:03d}'
                refs[h]=len(requests)
                requests.append(dict(id=ident,request=test))
                answers.append(dict(id=ident,accepted=label,why=why,branch=group,
                    trigger=reason,current=f['current'],rule=f['rule'],at=f['at'],
                    refs=[e[0] for e in f['brief']],history_us=f['at']-min(e[1] for e in f['brief']),
                    anchor=key,appearances=[]))
            gold=answers[refs[h]]
            assert gold['accepted']==label and gold['rule']==f['rule']
            gold['appearances'].append(key)
            p['id']=gold['id']
        plays.append(audit)
    write(dest/'requests.jsonl',requests)
    write(dest/'key.jsonl',answers)
    write(dest/'games.jsonl',plays)
    files=['requests.jsonl','key.jsonl','games.jsonl','engine.json','trace.jsonl.gz']
    manifest=dict(hashes={f:digest(dest/f) for f in files},sources={f:digest(ROOT/f)for f in
        ['capture.py','record.gd','freeze.py','criteria.md']},n=len(requests))
    (dest/'lock.json').write_text(json.dumps(manifest,indent=2)+'\n')
    print(len(answers),'unique /',sum(len(a['appearances'])for a in answers),'events')
    for label in ['branch','trigger']:
        print(label,collections.Counter(g[label] for g in answers))
    print('rule',sum(a['rule']in a['accepted']for a in answers),'multi',sum(len(a['accepted'])>1 for a in answers))
    print('sizes',collections.Counter(len(r['request']['questions']['contact']['criteria']) for r in requests))
    print('roles',collections.Counter(a['anchor'].split('/')[0] for a in answers))
if __name__=='__main__':
    freeze(Path(sys.argv[1]),Path(sys.argv[2]))
