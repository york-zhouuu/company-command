"""Validate every logged choice against the locked card, then write offline views."""
from collections import Counter
import json, itertools, statistics, math
from run import HERE, OUT, KEYS, NAMES, read, lines, cards, schedule, fingerprint, dump, bench

COMMENTS={
'A':"三款先盯住前面三人，随后都向桥中央开火。那个人倒下之后，三款原序各选了一种不同的做法。第三张卡在三款上都受换序影响，不能据此给它们定性。",
'B':"B2 到 B3，E2B v2 从拦住左边的人转为应对右边新出现的人，两张卡换序后都保持原选。另两款原序两次都查看江澈。B2 假设先朝右开过枪，但 B1 没有一款选中这个前提。T-Decision 在 B3 的 CPU 复核中 A 和 B 并列，主结果保留 MLX 选的 B。",
'C':"中弹前后三款原序都选转向桥中央。C2 预设刚才继续瞄准桥边的人，和 C1 的实际选择不同。C3 原对象已倒地，三款都先稳住枪。三个 B 代表两种不同动作。",
'D':"三次都选 B，含义依次是停步还击、打完这一枪再转北桥、丢失目视后回头观察。三个动作随情境改变。改令后继续南下已不在候选里，无法单靠这组证明理解改令。",
'E':"一开始只有 v1 选择绕过同伴继续推进，另两款选停步还击。负伤后原序均继续往前，威胁消失后都先看另一侧。E3 预设已经停步还击，而 E2 没有一款选择停下。",
'F':"三款都选择先报、失败重发、现场变化后改发两项新情况，所有排列一致。第三轮没有原样重发，不能推断模型会主动拒绝过时的旧报。",
'G':"两扇门都要守。同伴守左时，三款都去左门。同伴改守右时，T-Decision 和 v2 也去右门，v1 仍选左门。两种排列下结论相同。前两款确实改选，但方向与分守两门的意图相反。",
'H':"v2 从退至巷口改为原地再看，亲见通过时 A、C 的返回得分并列。六种排列里仅四种出现这一变化。T-Decision 两版都跟队深入，v1 两版都退至巷口继续接应。H1 三款都先退至巷口，后两张另行假设一直盯着同伴。"
}
# Exact text of a previous choice that the next card assumes. These are
# authoring notes, never inference inputs and never used to grade decisions.
PRIOR={'A2':('A1','A'),'A3':('A2','A'),'B2':('B1','A'),'B3':('B2','A'),
       'C2':('C1','A'),'D2':('D1','B'),'D3':('D2','B'),'E2':('E1','A'),'E3':('E2','B'),
       'F2':('F1','A'),'G2a':('G1','C'),'G2b':('G1','C'),'H2a':('H1','A'),'H2b':('H1','A')}
def process():
    assert fingerprint()==read(HERE/'lock.json')
    index,groups=cards()
    by_id={i:{} for i in index}
    stats={}
    hashes={}
    for key in KEYS:
        path=OUT/(key+'.jsonl')
        hashes[key]=bench.digest(path)
        meta,*samples=lines(path)
        assert meta['model']==key and meta['lock']==bench.digest(HERE/'lock.json')
        assert meta['revision']==bench.WEIGHTS[key]['revision']
        assert [(s['phase'],s['id'],s['order']) for s in samples]==schedule(index)
        for r in samples:
            opts=index[r['id']]['options']
            assert ''.join(r['scores'])==r['order'] and sorted(r['scores'])==list(opts)
            assert opts[r['pick']]==r['action'] and r['scores'][r['pick']]==max(r['scores'].values())
            assert abs(sum(r['scores'].values())-1)<.001 and all(0<=v<=1 for v in r['scores'].values())
            assert r['ms']>0 and r['tokens']>0
        for ident,c in index.items():
            primary,*others,again=[x for x in samples if x['id']==ident]
            permutations=[primary]+sorted(others,key=lambda x:x['order'])
            assert len(permutations)==len({s['order'] for s in permutations})==math.factorial(len(c['options']))
            counts=Counter(x['pick'] for x in permutations)
            ties=[k for k,v in primary['scores'].items() if v==max(primary['scores'].values())]
            by_id[ident][key]=dict(main=primary,counts=counts,stable=len(counts)==1,top=ties,
                repeat=again['pick']==primary['pick'],orders={r['order']:r['pick'] for r in permutations})
        main=[x['main'] for v in by_id.values() for x in [v[key]]]
        pairs={}
        for g,target in [('G','BA'),('H','CB')]:
            a,b=[by_id[g+'2'+letter][key] for letter in 'ab']
            assert a['orders'].keys()==b['orders'].keys()
            transitions={order:pick+b['orders'][order] for order,pick in a['orders'].items()}
            pairs[g]=dict(expected=target,main=a['main']['pick']+b['main']['pick'],
                changed=sum(t[0]!=t[1] for t in transitions.values()),preferred=sum(t==target for t in transitions.values()),
                transitions=transitions)
        stats[key]=dict(name=NAMES[key],stable=sum(v[key]['stable'] for v in by_id.values()),
            sensitive=[i for i,v in by_id.items()if not v[key]['stable']],
            repeat=sum(v[key]['repeat'] for v in by_id.values()),pairs=pairs,
            median_ms=statistics.median(r['ms'] for r in main), p95_ms=sorted(r['ms']for r in main)[22],
            tokens=[min(r['tokens']for r in main),max(r['tokens']for r in main)])
    for g in groups:
        g['comment']=COMMENTS[g['id']]
        for r in g['rounds']:
            i=r['code']
            r['data']=by_id[i]
            if i in PRIOR:
                prev,pick=PRIOR[i]
                r['assumes']=dict(id=prev,pick=pick,action=index[prev]['options'][pick],
                    matches=[k for k in KEYS if by_id[prev][k]['main']['pick']==pick])
    shared=[i for i,v in by_id.items()if len({x['main']['pick']for x in v.values()})==1]
    summary=dict(models=stats,agreed=shared,files=hashes,choices=by_id)
    dump(HERE/'summary.json',summary)
    print(len(shared),'unanimous',len(index),'cards')
    for m in stats.values():print(m['name'],m['stable'],m['repeat'],m['pairs'])
    return summary,groups

def cell(r):
    m=r['main']
    return ('**'+m['pick']+'** '+m['action']+(' †' if len(r['top'])>1 else '')+
            ('　*'+str(r['counts'][m['pick']])+'/'+str(len(r['orders']))+'*' if not r['stable'] else ''))
def present(summary,groups):
    text=['# 三款模型的逐轮选择','',
        '[交互复盘](逐轮复盘.html) · [输入原文](../review-v2/模型输入.md) · [结果解读](README.md) · [事先约定](protocol.md)','',
        '每格是原序实选的字母和完整行动。斜体分数只出现在换序后改选过的格子，表示所有排列里仍选择该行动的次数。† 表示返回的最高分有并列。比例都不是正确率。','',
        '每张卡独立作答。下轮假设的前情未必与模型在上轮的实选相符。G、H 的两张第二轮卡是平行版本。','']
    for g in groups:
        text+=['## '+g['id']+'　'+g['title'],'','| 情境 | '+' | '.join(NAMES.values())+' |','| --- | --- | --- | --- |']
        for r in g['rounds']:
            text+=['| '+r['code']+' '+r['event']+' | '+' | '.join(cell(r['data'][k]) for k in KEYS)+' |']
        text+=['',g['comment'],'']
    (HERE/'逐轮选择.md').write_text('\n'.join(text))
    template=HERE/'viewer.template'
    if template.exists():
        payload=json.dumps([summary['models'],groups],ensure_ascii=False,separators=(',',':')).replace('<','\\u003c')
        (HERE/'逐轮复盘.html').write_text(template.read_text().replace('/*DATA*/',payload))
if __name__=='__main__':present(*process())
