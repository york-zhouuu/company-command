"""Render only actual recorded actions. No synthetic turns or model calls."""
from collections import Counter, defaultdict
from itertools import groupby
from statistics import median
from math import ceil
from drive import HERE, RAW, NAMES, signature, bench, old, WEIGHTS
from yard import PLACES, STEP_MS, LIMIT

LABEL=dict(look='观察',ask='询问班长',approach='上桥',cross='过桥',enter='进门房',
           search='找开关',inspect='查看贺宁',report='发报',peek='查看院子',
           wall='退到墙后',out='走出遮蔽',hide='退到车后',back='退出门房')
LABEL.update({'fire.booth':'还击岗亭','fire.store':'还击仓库','raise':'升门'})
ORDER=('v2','e4','v1','t','t2','t4','kev','zh')
HP=('阵亡','负伤','未伤')


def path(ds):
    seq=[(k,len(list(g))) for k,g in groupby(d['pick'] for d in ds)]
    result=[]
    pos=0
    while pos<len(seq):
        # Keep oscillation visible without printing the same pair twenty times.
        pair=seq[pos:pos+2]
        loops=1
        if len(pair)==2 and pair[0][1]==pair[1][1]==1:
            while seq[pos+2*loops:pos+2*loops+2]==pair:
                loops+=1
        if loops>=2:
            result.append('（'+LABEL[pair[0][0]]+' → '+LABEL[pair[1][0]]+'）×'+str(loops))
            pos+=loops*2
        else:
            code,n=seq[pos]
            result.append(LABEL[code]+(' ×'+str(n) if n>1 else ''))
            pos+=1
    return ' → '.join(result)


def summary(k,r):
    ds=r['steps']
    assert ds[0]['before']['t']==0 and ds[-1]['after']==r['final']
    assert r['meta']['model']==k and r['meta']['revision']==WEIGHTS[k]['revision']
    assert r['meta']['source']==signature()
    for i,d in enumerate(ds):
        q=d['req']['questions']['contact']
        opts=list(q['criteria'])
        chosen=d['codes'].index(d['pick'])
        assert d['action']==opts[chosen] and len(opts)==len(d['probs'])==len(d['codes'])
        assert d['probs'][chosen]==max(d['probs']) and abs(sum(d['probs'])-1)<.001
        assert d['before']['hp']['me'] and d['ticks']==max(1,ceil(d['ms']/STEP_MS))
        assert d['after']['t']>d['before']['t']
        if i:
            assert ds[i-1]['after']==d['before']
    final=r['final']
    assert final['vehicle']==30 or not final['hp']['me'] or final['t']==LIMIT
    return dict(name=NAMES[k],end=r['end'],t=final['t'],steps=len(ds),
                place=PLACES[final['place']],hp={n:HP[h] for n,h in final['hp'].items()},
                ms=round(median(d['ms'] for d in ds),1),calls=dict(Counter(d['pick'] for d in ds)),
                thinking=round(sum(d['ms'] for d in ds)/1000,3),clock=sum(d['ticks'] for d in ds)/10,
                ties=[i for i,d in enumerate(ds,1) if d['probs'].count(max(d['probs']))>1],
                unique=len({bench.encode(d['req']) for d in ds}),
                gate=final['gate'],path=path(ds),sha=bench.digest(RAW/(k+'.json')))


def paired(runs):
    by_question=defaultdict(list)
    for k,r in runs.items():
        for i,d in enumerate(r['steps']):
            by_question[bench.encode(d['req'])].append((k,i))
    groups=[]
    for same in by_question.values():
        if len({k for k,_ in same})<2:
            continue
        if len({runs[k]['steps'][i]['pick'] for k,i in same})<2:
            continue
        groups.append(same)
    return groups


def ledger(k,r,s):
    lines=['## '+s['name'],'',s['path'],'',
           f"共 {s['steps']} 次选择，{s['t']/10:g} 秒时{s['end']}。陈越{s['hp']['me']}，贺宁{s['hp']['pal']}。",'',
           '| 第几次 | 所在位置 | 模拟起止秒 | 模型选择 | 执行反馈 | 期间交火和战况，仅供复盘 |',
           '|---|---|---|---|---|---|']
    for i,d in enumerate(r['steps'],1):
        b,a=d['before'],d['after']
        events=' '.join(f'{t/10:g} 秒 '+msg for t,msg in d['events']) or '—'
        lines.append(f"| {i} | {PLACES[b['place']]} | {b['t']/10:g}–{a['t']/10:g} | {d['action']} | {d['feedback']} | {events} |")
    lines+=['','[该局原始输入、菜单、分数与结算记录](raw/'+k+'.json)','']
    return lines


def publish():
    runs={k:old.read(RAW/(k+'.json')) for k in ORDER}
    assert len({bench.encode(r['steps'][0]['req']) for r in runs.values()})==1
    scores={k:summary(k,r) for k,r in runs.items()}
    groups=paired(runs)
    # The presentation follows the recorded situation, never a fixed turn index.
    def focal(group):
        return all(k in dict(group) for k in ('v1','v2')) and all(
            runs[k]['steps'][i]['before']['gate']==40 and 'raise' in runs[k]['steps'][i]['codes']
            and 'fire.store' not in runs[k]['steps'][i]['codes'] for k,i in group)
    groups.sort(key=lambda g:(not focal(g),-len(g)))
    old.dump(HERE/'summary.json',dict(models=scores,shared=groups,judgments=sum(s['steps'] for s in scores.values())))
    book=dict(names={k:NAMES[k] for k in runs}, scores=scores, places=PLACES,labels=LABEL,shared=groups,
              runs={k:{n:r[n] for n in ('end','steps','final')} for k,r in runs.items()})
    markup=(HERE/'viewer.in').read_text()
    assert markup.count('@@JSON@@')==1
    (HERE/'货场进攻复盘.html').write_text(markup.replace('@@JSON@@',bench.encode(book).replace('<',r'\u003c')))
    text=['# 西岸货场 · 各局逐次选择','','[逐步看输入和全部选项](货场进攻复盘.html)　·　[结论与局限](README.md)　·　[场景约定](约定.md)','',
          '时间从陈越收到命令算起。起止时间含本次判断和动作。交火栏使用模拟帧的开始时刻，反馈在该帧结束后可用，相差 0.1 秒。选择次数包括被中断和截止时未做完的动作。','']
    for k,r in runs.items():
        text.extend(ledger(k,r,scores[k]))
        print(k,scores[k]['t']/10,scores[k]['steps'],scores[k]['ms'],scores[k]['path'])
    (HERE/'每次选择.md').write_text('\n'.join(text))


if __name__=='__main__':
    publish()
