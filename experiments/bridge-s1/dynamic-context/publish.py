"""Build the offline comparison viewer and full text from checked results only."""
import sys
from experiment import HERE,BASE,RAW,MODELS,CASES,VERSIONS,bench,old,play
from verify import divergence,opportunity
sys.path.insert(0,str(BASE))
from report import render_game,item,event_text

TITLES={'two':'两项','four':'四项','dynamic':'动态'}
def finish(r):
    return r['end']+'，本人'+('存活' if r['survived'] else '阵亡')
def prepare(z):
    record={}
    for m in VERSIONS:
        r=z[m]
        g=render_game(r)
        g['opportunity']=opportunity(r)
        for d,p in zip(r['decisions'],g['steps'],strict=True):
            p['gate']=d.get('gate')
        if m!='dynamic':
            g['first']=divergence(r,z['dynamic'])
            g['fixed']=[item(d) for d in z['fixed'][m]]
        record[m]=g
    return record

def table(z):
    title=z['case']+'　'+play.TITLE[z['case']]+('（倒序）' if z['reverse'] else '')
    out=['### '+title,'','| 轮次 | 两项 | 四项 | 动态 | 动态版临时加入 |','|---|---|---|---|---|']
    dct=[{d['turn']:d for d in z[m]['decisions']} for m in VERSIONS]
    for t in sorted(set().union(*dct)):
        actions=[ds[t]['action'] if t in ds else '—' for ds in dct]
        q=dct[-1].get(t)
        extra='、'.join(q['gate']['included'][2:]) or '无' if q else '—'
        out.append('| '+str(t)+' | '+' | '.join(actions)+' | '+extra+' |')
    out+=['| 结果 | '+' | '.join(finish(z[m]) for m in VERSIONS)+' | |','']
    return out

def controls():
    out=['# 同局交火与伤亡对照','','双方均经同一个 Godot 射击结算。下表只改一处决策，其余由相同的规则策略依本人所知继续选择。箭头后的命中结果仅用于复盘，不进个人输入。','']
    rules=old.read(HERE/'controls.json')
    for i,c in enumerate(CASES):
        x,y=rules[2*i:2*i+2]
        t=divergence(x,y)
        goals=play.GOALS[c[0]]
        out+=['## '+c+'　'+play.TITLE[c],'','己方目标为'+goals[0]+'。敌方目标为'+goals[1]+'。两路在第 '+str(t)+' 轮改选。','']
        for label,r in [('甲',x),('乙',y)]:
            a={d['turn']:d['action']for d in r['decisions']}
            out+=['**'+label+'　'+finish(r)+'。己方阵亡 %s，敌方阵亡 %s。**'%tuple(r['deaths']),'',
                  '| 轮次 | 尝试 | 实际交火 |','|---|---|---|']
            for step in r['log']:
                n=step['turn']
                action=a.get(n,'交火继续' if n else '前序交火')
                if n==t:
                    action='**'+action+'**'
                out+=['| '+(str(n) if n else '开局前')+' | '+action+' | '+event_text(r,step)+' |']
            out+=['']
    (HERE/'交火对照.md').write_text('\n'.join(out))
def build():
    data=old.read(HERE/'summary.json')
    assert data['controls']==bench.digest(HERE/'controls.json')
    assert data['verifier']==bench.digest(HERE/'verify.py')
    book=dict(names=MODELS,titles=play.TITLE,goals=play.GOALS,summary=data['models'],cases={})
    md=['# 战斗员的三版逐轮选择','','[交互对照](动态复盘.html)　[结论](README.md)　[交火对照](交火对照.md)','',
        '每列从开局独立推进。表中列出实际所选的候选原文，未必在这一段开了枪。横线代表本轮没有询问。原序和倒序各十局，先列原序。','']
    for key,name in MODELS.items():
        path=RAW/(key+'.jsonl')
        assert bench.digest(path)==data['models'][key]['sha']
        _,*rows=old.lines(path)
        md+=['## '+name,'']
        book['cases'][key]=[{},{}]
        for z in rows:
            book['cases'][key][int(z['reverse'])][z['case']]=prepare(z)
            md+=table(z)
    (HERE/'三版逐轮选择.md').write_text('\n'.join(md))
    (HERE/'动态复盘.html').write_text((HERE/'viewer.in').read_text().replace('__PACK__',bench.encode(book).replace('</','<\\/')))
    controls()
if __name__=='__main__':
    build()
