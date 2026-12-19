"""Generate an offline paired viewer and a printable selection log."""
from trial import ROOT, CL, MODELS, RAW, old, bench, CASES,play
from check import MODES, prefix
from statistics import median

def event_text(r,s):
    out=[]
    for e in s['events']:
        for loss in e['losses']:
            who='、'.join(r['names'][i] for i in loss['by'])
            out.append(who+'击中'+r['names'][loss['id']]+'，'+('受伤' if loss['hp'] else '阵亡')+'。')
    if not out:
        out.append('本段无人开枪。')
    for p in s.get('radio',[]):
        if p['delivered'] and p['due']==s['turn']:
            out.append('第 '+str(p['sent'])+' 轮的短报送达，'+('内容仍有效。' if p['current'] else '内容已过时。'))
    if r['first_pass']==s['turn']:
        out.append('电台员经过街口。')
    return ''.join(out)

def item(d):
    q=d['req']['questions']['contact']
    return dict(n=d['turn'],state=d['req']['state'],q=q['instructions'],options=list(q['criteria']),
                action=d['action'],code=d['pick'],probs=d['probs'],
                tokens=d['tokens'],feedback=d.get('feedback',''))

def render_game(r):
    return dict(end=r['end'],ok=r['success'],alive=r['survived'],deaths=r['deaths'],
                steps=[item(d)for d in r['decisions']],
                log={s['turn']:event_text(r,s) for s in r['log']})

def stats(rows,m):
    games=[z[m] for z in rows]
    ds=[d for r in games for d in r['decisions']]
    return dict(ok=sum(g['success'] for g in games),alive=sum(g['survived']for g in games),
                tokens=round(median(d['tokens'] for d in ds),1),
                ms=round(median(d['ms'] for d in ds),1),calls=len(ds))

def build():
    audit=old.read(ROOT/'summary.json')
    assert audit['code']==bench.digest(ROOT/'check.py')
    book=dict(names=MODELS,titles=play.TITLE,goals=play.GOALS,models={},counts=audit['totals'])
    md=['# 六款模型逐轮实选','','[切换模型与查看完整输入](上下文对比.html) · [结果与限制](README.md) · [实验约定](protocol.md) · [两项版补测](两项对照.md)','',
        '每个单元格先给出模型实际所选的完整行动。原序两边自由推进，首次改选之后的同轮次可能遇到不同处境。同题复问只在左侧原处境追加四项，结果不执行。全局命中和完整候选见交互复盘。','']
    for k,name in MODELS.items():
        path=RAW/(k+'.jsonl')
        source=audit['results'][k]
        assert bench.digest(path)==source['filesha']
        meta,*rows=old.lines(path)
        short=old.read(ROOT/'short'/(k+'.json'))
        assert short['source']==bench.digest(path) and short['script']==bench.digest(ROOT/'short.py')
        for i,g in enumerate(short['games']):
            row=rows[i%len(CASES)]
            assert row['case']==g['case']
            row['two_rev' if g['reverse'] else 'two']=g
        block=book['models'][k]=dict(stats={m:stats(rows,m) for m in (*MODES,"two","two_rev")},cases={})
        md+=['## '+name,'']
        for row in rows:
            c=row['case']
            details=source['cases'][c]
            r=block['cases'][c]={m:render_game(row[m]) for m in (*MODES,"two","two_rev")}
            r.update(twoFirst=prefix(row['base'],row['two']),twoRev=prefix(row['base_rev'],row['two_rev']))
            r.update(first=details['first'],rev=details['reverse_first'],same=[item(d) for d in row['paired']])
            md+=['### '+c+'　'+play.TITLE[c],'',
                 '原序首次改选在第 '+str(r['first'])+' 轮。' if r['first'] else '原序全程选择相同。','',
                 '| 轮次 | 原输入 | 新输入 | 原处境同题复问 |','|---|---|---|---|']
            maps=[{d['n']:d for d in ds} for ds in [r['base']['steps'],r['task']['steps'],r['same']]]
            for n in sorted(set(maps[0])|set(maps[1])):
                cells=[]
                for index,m in enumerate(maps):
                    if n not in m:
                        cells.append('—')
                        continue
                    d=m[n]
                    cell=d['action']
                    if index<2 and d['feedback']:
                        cell+='<br>'+d['feedback']
                    if index==2 and d['code']!=maps[0][n]['code']:
                        cell='**'+cell+'**'
                    cells.append(cell)
                md.append('| '+str(n)+' | '+' | '.join(cells)+' |')
            for t,m1,m2 in [('结局','base','task'),('倒序结局','base_rev','task_rev')]:
                md.append('| '+t+' | '+' | '.join(r[z]['end']+'，本人'+('存活' if r[z]['alive'] else '阵亡') for z in (m1,m2))+' | — |')
            md+=['']
    notes=['# 两项任务信息补测','','只保留任务和进度。每格依次列出首轮至结束时的实选，不含自动推进。另可在[复盘页](上下文对比.html)切换到两项补测。','']
    for k,model in book['models'].items():
        notes+=['## '+MODELS[k],'','| 开局 | 原序 | 倒序 |','|---|---|---|']
        for c,record in model['cases'].items():
            cells=[]
            for m in ('two','two_rev'):
                g=record[m]
                cells.append('<br>'.join(str(d['n'])+'　'+d['action']for d in g['steps'])+'<br>**'+g['end']+'**')
            notes+=['| '+c+' '+play.TITLE[c]+' | '+' | '.join(cells)+' |']
        notes+=['']
    (ROOT/'两项对照.md').write_text('\n'.join(notes))
    html=(ROOT/'viewer.in').read_text().replace('__DATA__',bench.encode(book).replace('</','<\\/'))
    (ROOT/'上下文对比.html').write_text(html)
    (ROOT/'逐轮选择.md').write_text('\n'.join(md))
    old.dump(ROOT/'counts.json',{k:v['stats'] for k,v in book['models'].items()})
if __name__=='__main__':
    build()
