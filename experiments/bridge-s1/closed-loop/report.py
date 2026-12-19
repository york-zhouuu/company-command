"""Build standalone replay plus a scan-friendly text alternative from audited data."""
from play import *
from collections import Counter

HINTS={
'A':'三款都先盯住前面三人，再朝中央开火。中间的人倒下后，第三、四轮都选择观察。第五轮只有 E2B v2 重新选了目标。',
'B':'许晴并没有按旧样稿先打右边。T 第一轮转左，和江澈击倒左侧来敌。两款 Strands 先等，下一轮左边仍有人。对照各自第二轮的候选。',
'C':'首轮换到桥中央后，方原在开枪前中弹。第二轮 v1 转回桥边，另两款继续瞄中央。切到倒序看 v2 第一次改选的后果。',
'D':'三人第一轮都停下还击，还没开枪就受伤并收到改令。第二轮都能往北走，却没有人选。对照局展示同样的伤势下能否赶到。',
'E':'桥头的人倒下后，三人都留在原地。可切到计数对照，看补上连续观察次数能否恢复前进。开局同伴倒地的前序交火在第一轮下方。',
'F':'射击由固定规则代管。信道恢复后，v2 重发了旧报，送到时情况已变。看第三轮哪些新信息被发出、何时送到。',
'GL':'同伴向左开火。第二轮只有 v2 选择补右门。三局都守住了，两名守兵中都有一人阵亡。',
'GR':'同伴向右开火。第二轮三款都跟去右门。对比同伴守左的开局，T 和 v1 跟着同伴换了边，v2 两次都守右。',
'HP':'三款都先退至巷口并亲眼看见电台员通过。T 随队撤离，两款 Strands 都回身还击。和绕墙开局对照第二轮。',
'HW':'第三轮结束时，三人都看见电台员进巷。第四轮仍无人跟上。此轮 T 的留守和撤离在独立 CPU 复核中并列。'}
def ending(r):
    return r['end']+'，'+('本人存活' if r['survived'] else '本人阵亡')

def deathline(r,event):
    return '，'.join('、'.join(r['names'][i] for i in v['by'])+'击中'+r['names'][v['id']]+'（'+('受伤' if v['hp'] else '阵亡')+'）' for v in event['losses'])

def build():
    audit=old.read(HERE/'audit.json')
    assert all(bench.digest(RAW/f)==sha for f,sha in audit['files'].items())
    cpu=old.read(RAW/'t-cpu.json')
    assert cpu['source']==bench.digest(RAW/'t.jsonl')
    data={}
    md=['# 逐轮实选与战斗后果','',
        '[交互查看完整输入和全部选项](连续决策复盘.html) · [结论和限制](README.md) · [事先约定](约定.md)','',
        '以下均为主跑原序。格内第一行是模型原选，第二行是这个人实际获知的内容。阵亡后不再调用模型。下方单独列全局射击记录，未传给模型。','']
    for case in CASES:
        title=TITLE[case]
        group=data[case]=dict(title=title,goals=GOALS[case[0]],hint=HINTS[case],
                              main=[],reverse=[],memory=[],memrev=[],controls=[])
        for key in KEYS:
            for suffix,modes in (('',('main','reverse')),('-memory',('memory','memrev'))):
                for row in old.lines(RAW/(key+suffix+'.jsonl'))[1:]:
                    if row['case']!=case:
                        continue
                    row['model']=NAMES[key]
                    if key=='t' and not suffix:
                        for d in row['decisions']:
                            result=next((z for z in cpu['observed'] if z['case']==case and z['turn']==d['turn']
                                         and z['reverse']==row['reverse']),None)
                            if result:
                                assert result['mlx']==d['pick']
                                if len(result['cpu'])>1:
                                    d['tie']=True
                    row['diff']=audit['models'][key][case]['first_diff']
                    group[modes[row['reverse']]].append(row)
        for row in old.lines(RAW/'controls.jsonl')[1:]:
            if row['case']==case:
                row['model']='规则对照 '+'甲乙'[len(group['controls'])]
                group['controls'].append(row)
        a,b=group['controls']
        turn=next(x['turn'] for x,y in zip(a['decisions'],b['decisions']) if x['pick']!=y['pick'])
        group['controlDiff']=turn
        md+=['## '+case+'　'+title,'',group['hint'],'','| 轮次 | '+' | '.join(NAMES.values())+' |','|---|---|---|---|']
        runs=group['main']
        for i in range(1,max(r['log'][-1]['turn'] for r in runs)+1):
            cells=[]
            for r in runs:
                d=next((d for d in r['decisions'] if d['turn']==i),None)
                if d:
                    step=next(t for t in r['log'] if t['turn']==i)
                    note=d['feedback'] or ('没有新的个人反馈。' if step['after']['me']['hp'] else '本人阵亡，停止决策。')
                    cells.append('**'+d['action']+'**<br>'+note+('<br>CPU 复核有并列，保留 MLX 实选。' if d.get('tie') else ''))
                else:
                    cells.append('交火继续，本轮无模型选择。' if i<=r['log'][-1]['turn'] else '已结束')
            md+=['| '+str(i)+' | '+' | '.join(cells)+' |']
        md+=['| 结果 | '+' | '.join(ending(r) for r in runs)+' |','',
             '<details><summary>查看实际命中与阵亡记录</summary>','']
        for r in runs:
            md+=['**'+r['model']+'**','']
            for step in r['log']:
                for event in step['events']:
                    md+=['- '+('第 '+str(step['turn'])+' 轮' if step['turn'] else '开局前')+'　'+deathline(r,event)]
            for p in r['packets']:
                md+=['- 第 '+str(p['sent'])+' 轮发送，第 '+str(p['due'])+' 轮'+('送达，内容仍有效。' if p.get('current') else '送达，内容已过时。' if p['delivered'] else '预计送达，终局时仍在途中。')]
            md+=['']
        md+=['</details>','']
    (HERE/'逐轮实选.md').write_text('\n'.join(md))
    packed=bench.encode(data).replace('</','<\\/')
    (HERE/'连续决策复盘.html').write_text((HERE/'viewer.html.in').read_text().replace('__RUNS__',packed))
if __name__=='__main__':
    build()
