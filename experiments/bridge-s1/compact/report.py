"""Reconstruct every archived trajectory with the recorded model actions and measured delays."""
import math, json, statistics
from collections import Counter
from rollouts import HERE,RAW,old,bench,CASES,TITLES,RUNS,NAMES,trial
from results import describe,replay,success
from publish_compare import rounds

def latency(ds):
    times=sorted(d['ms'] for d in ds)
    return dict(n=len(ds),p50=round(statistics.median(times),3),p95=times[math.ceil(.95*len(times))-1],
                max_ms=times[-1],mean_ms=round(statistics.mean(times),3),over100=sum(t>100 for t in times),
                tokens_median=statistics.median(d['tokens'] for d in ds),
                per_sec=round(len(times)*1000/sum(times),2))

def metrics(games):
    ds=[d for r in games for d in r['steps']]
    return dict(n=len(games),wins=sum(map(success,games)),ends=dict(Counter(r['end'] for r in games)),
                dead=sum(r['final']['hp']['me']==0 for r in games),
                starts_wait=sum(r['steps'][0]['pick'] in ('wait','look') for r in games),
                wait=sum(d['pick'] in ('wait','look') for d in ds),time=latency(ds),
                opening=latency([r['steps'][0] for r in games]))

def stats(g):
    raw=[g[c,j] for c in CASES for j in RUNS[:3]]
    info={s:metrics([r for r in raw if r['case'][0]==s]) for s in TITLES}
    info.update(main=metrics(raw),four=metrics([r for r in raw if r['case']!='Y0']),
                reverse=metrics([g[c,'R'] for c in CASES]))
    motions=lambda r:tuple(d['pick'] for d in r['steps'])
    changed=lambda f:[c for c in CASES if len({f(g[c,j]) for j in RUNS[:3]})>1]
    flip=lambda f:[c for c in CASES if f(g[c,'1'])!=f(g[c,'R'])]
    info.update(changed_win=changed(success),changed_end=changed(lambda r:r['end']),changed_path=changed(motions),
                flipped=flip(success),flipped_first=flip(lambda r:r['steps'][0]['pick']),
                wins=[c for c in CASES if all(success(g[c,j]) for j in RUNS[:3])],
                reversed_wins=[c for c in CASES if success(g[c,'R'])])
    return info

def compile_data():
    db=dict(models=NAMES,titles=TITLES,cases={c:old.description(c) for c in CASES},
            stats={},games={},files={},count=0,details={})
    assert len(list(RAW.glob('*.json')))==len(CASES)*len(NAMES)*len(RUNS)
    source=old.lock()
    initial={}
    with trial.referee() as fire:
        for k in NAMES:
            g={}
            for c in CASES:
                for j in RUNS:
                    p=RAW/f'{k}-{c}-{j}.json'
                    r=g[c,j]=old.old.read(p)
                    assert (r['meta']['key'],r['case'],r['run'])==(k,c,j)
                    assert r['meta']['source']==source and r['meta']==db['details'].setdefault(k,r['meta'])
                    assert all(bench.digest(HERE/f)==sig for f,sig in r['meta']['script'].items())
                    if k!='t':
                        assert r['meta']['checks']['adapter']==bench.digest(HERE/'adapters.py')
                    q=r['steps'][0]['req']
                    first=q['questions']['contact']
                    menu=list(first['criteria'])
                    signature=(q['state'],first['instructions'],menu[::-1] if j=='R' else menu)
                    assert signature==initial.setdefault(c,signature)
                    replay(r,fire)
                    db['files'][p.name]=bench.digest(p)
                    db['count']+=len(r['steps'])
                    fields=describe(r)
                    fields.update(file='raw/'+p.name,time=latency(r['steps']))
                    db['games'].setdefault(k,{}).setdefault(c,{})[j]=fields
            db['stats'][k]=stats(g)
            print(k,db['stats'][k]['main'],flush=True)
    assert source==old.lock()
    return db

def publish(db):
    doc=['# 逐局选择与结局','',
         '[并排查看每轮原文和反馈](复盘.html) · [结果解读](README.md) · [汇总](summary.json)','',
         '动作是模型尝试做的事。是否做完、为何中断、当时看见什么，可以点击结局查看逐轮原始记录。每局的耗时列为单次判断中位数。','']
    for c,opening in db['cases'].items():
        doc.extend(['## '+TITLES[c[0]]+' · '+opening,'','|顺序|模型|结局|局内秒|判断次数|毫秒|动作|阵亡|',
                    '|---|---|---|---:|---:|---:|---|---|'])
        for j in RUNS:
            for k,name in NAMES.items():
                f=db['games'][k][c][j]
                p=HERE/f['file']
                assert db['files'][p.name]==bench.digest(p)
                r=old.old.read(p)
                f['steps']=rounds(r)
                for x,d in zip(f['steps'],r['steps'],strict=True):
                    x.update(ms=d['ms'],tokens=d['tokens'],delay=d['ticks']/10,stop=d['stop'])
                doc.append('| '+' | '.join(['倒序' if j=='R' else '原序 '+j,name,
                    f"[{f['end']}]({f['file']})",str(f['seconds']),str(f['decisions']),
                    f"{f['time']['p50']:.1f}",f['path'],'、'.join(f['dead']) or '无'])+' |')
        doc.append('')
    (HERE/'逐局对照.md').write_text('\n'.join(doc))
    public={k:db[k] for k in ('models','titles','cases','stats','games','count')}
    payload=json.dumps(public,ensure_ascii=False,separators=(',',':'),allow_nan=False).replace('</','<\\/')
    (HERE/'复盘.html').write_text((HERE/'reader.in').read_text().replace('##DATA##',payload))

if __name__=='__main__':
    import sys
    summary=HERE/'summary.json'
    if '--render' not in sys.argv:
        aggregate=compile_data()
        summary.write_text(json.dumps(aggregate,ensure_ascii=False,indent=2,allow_nan=False)+'\n')
    if (HERE/'reader.in').is_file():
        publish(old.old.read(summary))
