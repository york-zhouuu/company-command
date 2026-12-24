"""Offline reader for the matched repetitions, by scenario and by model."""
from review import (RAW,HERE,CASES,MODELS,TITLES,RUNS,description,place,old,bench)

def render(r):
    rounds=[]
    for d in r['steps']:
        q=d['req']['questions']['contact']
        rounds.append(dict(begin=d['before']['t']/10, end=d['after']['t']/10,
            at=place(r,d['before']), after=place(r,d['after']), state=d['req']['state'],
            menu=list(q['criteria']), action=d['action'], chosen=d['codes'].index(d['pick']),
            status=d['status'],feedback=d['feedback'],events=d['events'],ms=round(d['ms'],1)))
    return rounds


def main():
    result=old.read(HERE/'summary.json')
    assert result['review']==bench.digest(HERE/'review.py')
    games={}
    md=['# 战斗员各局记录','','[可逐次查看选项和战斗经过](战斗员稳定性复盘.html)　·　[主要发现](README.md)　·　[口径和限制](约定.md)','',
        '每行是一局。点模型名称查看包括个人输入、动作分数、实时耗时与命中记录的原始文件。下表是模型的尝试顺序，受伤、改令或结局都可能打断尝试。','']
    for c in CASES:
        md+=['## '+TITLES[c[0]]+'　·　'+description(c),'',
             '| 模型 | 次序 | 结局 | 耗时 | 判断次数 | 选择经过 | 阵亡 |',
             '|---|---|---|---|---|---|---|']
        games[c]={}
        for k,label in MODELS.items():
            games[c][k]={}
            for j in RUNS:
                path=RAW/f'{k}-{c}-{j}.json'
                assert bench.digest(path)==result['files'][path.name]
                r=old.read(path)
                s=result['cases'][k][c][j]
                rounds=render(r)
                assert len(rounds)==s['n']
                games[c][k][j]=dict(**{n:v for n,v in s.items() if n!='actions'},rounds=rounds)
                number='倒序' if j=='R' else '原序 '+j
                dead='、'.join(s['dead']) or '无'
                md.append(f"| [{label}](raw/{path.name}) | {number} | {s['end']} | {s['seconds']:g} 秒 | {s['n']} | {s['path']} | {dead} |")
        md+=['']
    db=dict(names=MODELS,titles=TITLES,cases={c:description(c) for c in CASES},stats=result['stats'],
            games=games,choices=result['decisions'],total=result['games'])
    page=(HERE/'viewer.in').read_text()
    assert page.count('@@DATA@@')==1
    (HERE/'战斗员稳定性复盘.html').write_text(page.replace('@@DATA@@',bench.encode(db).replace('<',r'\u003c')))
    (HERE/'逐局选择.md').write_text('\n'.join(md))

if __name__=='__main__':
    main()
