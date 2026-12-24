"""Portable reader of the saved comparisons. No network or model needed for reading."""
from compare import (KEYS, LABELS, WIN, where, HERE, PREV, RUNS, CASES, TITLES,
                     description, old, bench, prior)
from publish_compare import rounds

def milestone(g):
    # Find an actual event in the record, even if it happened on a different turn for the other model.
    ds = g['steps']
    for i,d in enumerate(ds):
        s = g['case'][0]
        if ((s=='A' and d['pick']=='pick' and d['status']=='已执行')
             or (s=='B' and d['status']=='负伤中断')
             or (s=='C' and any('收到班长改令' in msg for _,msg in d['events']))
             or (s=='D' and d['pick']=='leave')
             or (s=='Y' and d['pick']=='raise' and d['status']=='负伤中断')):
            return min(i+(s!='D'),len(ds)-1)
    return None


def render(result,keys,output):
    labels={k:LABELS[k] for k in keys}
    db=dict(stats=result['stats'],models=labels,titles=TITLES,
            cases={c:description(c) for c in CASES},games=result['records'])
    n=len(keys)*len(RUNS)*len(CASES)
    md=['# 战斗员逐局选择 · T-Decision-1 的 4B 与 9B','',
        '[按选择逐步并排复盘](尺寸对照.html)　·　[结果与范围](README.md)　·　[统计明细](summary.json)','',
        '每行是一局，按开局和顺序配对。点模型名可以看原始输入。箭头表示尝试，结局与是否执行成功请看记录。秒数从接令算起，毫秒为该局每次判断的中位耗时。','']
    for c in CASES:
        md+=['## '+TITLES[c[0]]+' · '+description(c),'',
             '| 轮次 | 模型 | 结局 | 局内秒 | 判断次数 | 每次毫秒 | 尝试顺序 | 阵亡 |',
             '|---|---|---|---:|---:|---:|---|---|']
        for j in RUNS:
            for k in keys:
                p=where(k,c,j)
                assert bench.digest(p)==result['files'][p.name]
                g=old.read(p)
                s=db['games'][k][c][j]
                s['steps']=rounds(g)
                s['mark']=milestone(g)
                s['title']=LABELS[k]
                assert len(s['steps'])==s['decisions']
                for d,x in zip(s['steps'],g['steps']):
                    d.update(ms=x['ms'],tokens=x['tokens'],charged=x['ticks']*100)
                s['file']=('../intent/' if k=='prev' else '')+'raw/'+p.name
                jn='倒序' if j=='R' else '原序 '+j
                md.append('| '+' | '.join([jn,f"[{LABELS[k]}]({s['file']})",s['end'],str(s['seconds']),
                              str(s['decisions']),str(s['time']['median_ms']),s['path'],'、'.join(s['dead']) or '无'])+' |')
        md.append('')
    assert n==len(result['files'])
    page=(HERE/'reader.in').read_text()
    assert page.count('@@DATA@@')==1
    (output/'尺寸对照.html').write_text(page.replace('@@DATA@@',bench.encode(db).replace('<',r'\u003c')))
    (output/'逐局对照.md').write_text('\n'.join(md))


if __name__=='__main__':
    data=old.read(HERE/'summary.json')
    assert data['compare']==bench.digest(HERE/'compare.py') and data['review']==bench.digest(PREV/'results.py')
    assert data['prior']==bench.digest(PREV/'summary.json')
    render(data,KEYS,HERE)
