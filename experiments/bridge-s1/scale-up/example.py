"""Show one recorded decision sequence. Does not load or run any model."""
from html import escape
from evaluate import HERE, RAW, CONTROLS, old, bench


def bridge(key):
    meta, *rows, probes = old.lines(RAW / (key+'.jsonl'))
    return next(z['dynamic'] for z in rows if z['case']=='E' and not z['reverse'])


game = bridge('v2')
other = bridge('t2')
control = next(r for r in old.read(CONTROLS) if r['case']=='E')
steps = game['decisions']
assert len(steps)==7 and [d['pick'] for d in steps]==['fire.r']+['hold']*6
assert not game['success'] and game['survived'] and game['deaths']==[1,1]
assert all(bench.encode(d['req'])==bench.encode(steps[2]['req']) for d in steps[3:])
assert control['success'] and [d['pick'] for d in control['decisions']]==['fire.r']+['advance']*3
assert all(bench.encode(d['req'])==bench.encode(g['req']) and d['pick']==g['pick']
           for d,g in zip(steps,other['decisions'],strict=True))
assert all(bench.encode(steps[i]['req'])==bench.encode(control['decisions'][i]['req']) for i in (0,1))

def panel(index,d):
    q=d['req']['questions']['contact']
    options=''.join('<li'+(' class="picked"><b>模型选择</b>' if x==d['action'] else '>')+
                    escape(x)+'</li>' for x in q['criteria'])
    return f"""<article id="step{index}" {'hidden' if index!=2 else ''}>
      <section><h2>第 {index} 轮 · 模型读到的原文</h2><div class="state">{escape(d['req']['state'])}</div></section>
      <section><h2>{escape(q['instructions'])}</h2><ul>{options}</ul>
      <div class="after"><b>行动后，战斗员获知</b><p>{escape(d['feedback'])}</p></div></section>
    </article>"""

page="""<!doctype html><html lang="zh-CN"><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>为什么没过桥 · 一名战斗员的七次选择</title>
<style>
*{box-sizing:border-box}body{background:#f6f5ee;color:#1d332e;font:16px/1.65 system-ui,sans-serif;margin:0}
main{max-width:1000px;margin:30px auto;padding:0 20px}h1{font-size:clamp(25px,4vw,36px);margin:5px 0}
h2{font-size:17px;margin:0 0 12px}p{margin:4px 0}small{color:#596962}nav{display:flex;gap:6px;margin:12px 0}
button{font:inherit;border:1px solid #cfdbd4;border-radius:6px;color:inherit;background:white;padding:6px;cursor:pointer;flex:1}
button[aria-pressed=true]{background:#206152;color:white}article:not([hidden]){display:grid;grid-template-columns:1.15fr 1fr;gap:12px}
section{padding:18px 20px;background:white;border:1px solid #d9e0d8;border-radius:10px}
.state{white-space:pre-wrap}ul{padding:0;list-style:none}li{padding:10px 12px;margin:6px 0;background:#f4f5f3;border-radius:6px}
.picked{background:#d7eee5;font-weight:600}.picked b{font-size:13px;display:block;color:#13604c}
.after{border-top:1px solid #d9e0d8;padding-top:12px}.ending{margin:14px 0;background:#fcf0df;border-left:4px solid #bb6529;padding:14px 18px}
@media(max-width:730px){main{margin:16px auto;padding:0 12px}article:not([hidden]){display:block}section{padding:14px}section+section{margin-top:10px}button{font-size:14px}}
</style><main><small>旧实验回放　/　模拟片段　/　Strands v2 E2B</small>
<h1>还击后，为什么一直没过桥？</h1>
<p>战斗员的任务是穿过南桥。第 1 轮他停下还击，朝他开火的人倒下了。下面从他下一次要做决定的地方看起。</p>
<nav aria-label="查看各轮记录">@@BUTTONS@@</nav>
<div aria-live="polite">@@PANELS@@</div>
<div class="ending"><b>最后，他活着，但没能按时过桥。</b>
<p>第 2 至 7 轮，他连续六次停下看路。第 3 轮起，每次看到的字和选项都完全相同。他看不到上方的轮数，也不知道自己已连续停了几次。</p></div>
<p><b>同一局面还有别的结果。</b>另一局用预先写好的规则做选择，第 1 轮同样还击，第 2 轮起连续前进，第 4 轮过线。两局都是同伴和对面射手各一人阵亡。战斗员当时只知道他们倒下了。</p>
<p><small>另一款 T-Decision-1 2B 在这七轮做出了相同选择。这里按原选项顺序展示。每轮推理时模拟暂停，这段回放无法说明真实游戏里是否来得及行动。</small></p></main>
<script>
const buttons=[...document.querySelectorAll('button')];
buttons.forEach((b,i)=>b.onclick=()=>{buttons.forEach((x,j)=>{
x.setAttribute('aria-pressed',String(i===j));document.getElementById('step'+(j+1)).hidden=i!==j;
})})
</script></html>"""
buttons=''.join(f'<button aria-pressed="{str(i==2).lower()}">第{i}轮</button>' for i in range(1,8))
(HERE/'过桥回放.html').write_text(page.replace('@@BUTTONS@@',buttons).replace('@@PANELS@@',
    ''.join(panel(i,d) for i,d in enumerate(steps,1))))
