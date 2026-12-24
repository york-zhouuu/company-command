"""Publish paired observations for offline reading. No access to inference or combat during viewing."""
from results import (old, bench, HERE, PREV, RAW, MODELS, CASES, RUNS, TITLES, description, base, label)


def rounds(r):
    steps = []
    for d in r['steps']:
        q = d['req']['questions']['contact']
        assert q['instructions']=='我现在做什么？'
        steps.append(dict(t=d['before']['t']/10, end=d['after']['t']/10,
                          at=base.place(r,d['before']), state=d['req']['state'], extra=d.get('extra',''),
                          options=list(q['criteria']), chosen=d['codes'].index(d['pick']),
                          score=d['probs'], label=label(r,d), pick=d['pick'],
                          status=d['status'], feedback=d['feedback'], events=d['events'],
                          legs=d['legs'] if len(d.get('plan',[]))>1 else [], ms=round(d['ms'],1)))
    return steps


def main():
    stats = old.read(HERE/'summary.json')
    assert stats['review']==bench.digest(HERE/'results.py')
    assert stats['baseline']==bench.digest(PREV/'summary.json')
    prev = old.read(PREV/'summary.json')
    lines = ['# 同一个开局，陈越前后怎么选', '',
             '[并排查看每步输入和后果](前后对照.html)　·　[主要发现](README.md)　·　[研究范围](约定.md)', '',
             '每行对应同模型、同开局、同轮次的两局。点结局打开原始记录。箭头表示尝试，伤亡和改令可能中断动作。时间从接令开始。倒序只反转候选排列。','']
    for c in CASES:
        lines.extend(['## '+TITLES[c[0]]+' · '+description(c),'',
                      '| 模型 | 轮次 | 上轮结局 | 这次结局 | 上轮选择 | 这次选择 |',
                      '|---|---|---|---|---|---|'])
        for k in MODELS:
            for j in RUNS:
                pair = stats['pairs'][k][c][j]
                name = f'{k}-{c}-{j}.json'
                links = []
                for w, root, result in [('before',PREV,prev),('now',HERE,stats)]:
                    p = root/'raw'/name
                    assert bench.digest(p)==result['files'][name]
                    s = pair[w]
                    s['steps'] = rounds(old.read(p))
                    assert len(s['steps'])==s['decisions']
                    s['file'] = ('../stability/' if w=='before' else '')+'raw/'+name
                    links.append(f"[{s['end']} · {s['seconds']:g} 秒]({s['file']})")
                rep = '倒序' if j=='R' else '原序 '+j
                lines.append('| '+' | '.join([MODELS[k],rep,*links,pair['before']['path'],pair['now']['path']])+' |')
        lines.append('')
    data = dict(models=MODELS, titles=TITLES, cases={c:description(c) for c in CASES},
                stats=stats['stats'], pairs=stats['pairs'], decisions=stats['decisions'])
    page = (HERE/'compare.in').read_text()
    assert page.count('@@DATA@@')==1
    (HERE/'前后对照.html').write_text(page.replace('@@DATA@@',bench.encode(data).replace('<',r'\u003c')))
    (HERE/'逐局对照.md').write_text('\n'.join(lines))


if __name__=='__main__':
    main()
