"""Build a local, self-contained review. Do not embed unescaped model HTML."""
from html import escape as esc
from statistics import median
import math
from check import readlines
from run import ROOT,json

result=ROOT/"results"
def grab(p):
    return json.loads(p.read_text(encoding="utf-8"))

def measure(key):
    folder=result/key
    base=readlines(folder/"scores.jsonl")
    data=readlines((result/(key+"-v2"))/"scores.jsonl")
    choice=readlines((result/(key+"-choice"))/"scores.jsonl")
    signals=readlines(folder/"tools.jsonl")
    a=data[:32]
    pairs=sum(all(it["score"]["right"] for it in a[i:i+2]) for i in range(0,32,2))
    def stat(z):
        def mid(k):
            return round(median(t["result"][k] for t in z),1)
        return dict(n=len(z),format_ok=sum(bool(t["score"]["op"]) for t in z),
                    action=sum(t["score"]["right"] for t in z),
                    joint=sum(t["score"]["joint"] for t in z),
                    input_median=mid("input_tokens"),first_ms=mid("first_ms"),
                    median_ms=mid("ms"),p95_ms=sorted(t["result"]["ms"] for t in z)[math.ceil(.95*len(z))-1],
                    median_decode_tps=mid("output_tps"))
    return dict(strict=stat(base[:32]),v2=stat(a),stable_correct=pairs,
        history_medium=stat(data[32:36]),history_long=stat(data[36:]),
        choices_correct=sum(t["right"] for t in choice),first_choices=sum(t["result"]["choice"]=="A" for t in choice),
        native_tool=sum(t["success"] for t in signals))

stats={k:measure(k) for k in ("q","lfm")}
(ROOT/"summary.json").write_text(json.dumps(stats,ensure_ascii=False,indent=2)+"\n")
html=['''<!doctype html><html lang="zh-CN"><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>零时 · 残钟 | 雾港战斗复盘</title>
<style>
*{box-sizing:border-box}body{margin:auto;background:#f4f4ef;color:#1a2c35;font:16px/1.72 -apple-system,BlinkMacSystemFont,"PingFang SC",sans-serif}main, .mast{max-width:1000px;margin:auto;padding:30px 5%}header{background:#132f37;color:#edf6ef}header small{letter-spacing:.15em;color:#b5daca}h1{font-size:clamp(28px,5vw,44px);line-height:1.25;margin:12px 0}h2{font-size:24px;margin:32px 0 10px}p{margin:8px 0 16px}.label,small{font-size:13px;color:#49616e}details{margin:8px 0;background:white;border:1px solid #dadfdc;border-radius:8px;overflow:hidden}summary{padding:14px 16px;cursor:pointer;font-weight:600}summary:hover{background:#e9f0ed}article{padding:0 16px 16px}details details{background:#f5f6f3}pre{white-space:pre-wrap;overflow-wrap:anywhere;margin:0 15px 12px;font:14px/1.7 ui-monospace,monospace}code,time{font-family:ui-monospace,monospace;font-size:.9em}time{color:#2b6761}b{color:#21645b}.miss{color:#9f3c27}table{width:100%;border-collapse:collapse;font-variant-numeric:tabular-nums}td,th{padding:7px 6px;text-align:right;border-bottom:1px solid #d8ddda}td:first-child,th:first-child{text-align:left}th{font-size:13px}blockquote{border-left:3px solid #a9643e;padding:10px 18px;margin:18px 0;background:#faf7ed}nav{display:flex;flex-wrap:wrap;gap:12px}a{color:#195756}nav a{color:#cfe9da}summary span{margin-right:8px}h3{margin-bottom:6px}hr{border:0;border-top:1px solid #d8dfd9;margin:26px 0} @media(max-width:530px){th,td{font-size:12px;padding:7px 2px}article{padding:0 10px 10px}summary{padding:12px}main{padding-top:12px}}
</style><header><div class="mast"><small>临时实验　／　零时　／　M5 PRO · 48 GB</small>
<h1>残钟　雾港最后一船</h1>
<p>“船已经走了！咱们还上去送死吗？”　人群正在后退。渡长说，走的是头船。码头还有七个人。</p>
<nav><a href="#a">战局 A</a><a href="#b">战局 B</a><a href="#tests">逐题对照</a></nav></div></header><main>
<h2>命令能发出，判断可靠吗？</h2>
<p>每款模型面对 16 个战斗局面，每题交换一次菜单顺序。下表采用第二轮明确输出格式后的记录。正确只检查操作码，原话与操作码相互矛盾时仍须人工复核。</p>
<table><tr><th>模型</th><th>可解析</th><th>动作正确</th><th>两序均对</th><th>中位耗时</th></tr>''']
names={"q":"Qwen3.5-4B","lfm":"LFM3-1.7B"}
for k,d in stats.items():
    s=d["v2"]
    html.append(f'<tr><td>{names[k]}</td><td>{s["format_ok"]}/32</td><td>{s["action"]}/32</td><td>{d["stable_correct"]}/16</td><td>{s["median_ms"]:.0f} ms</td></tr>')
html.append('''</table><p class="label">MLX 4 位 · 单人串行 · 已预热 · 无前缀复用 · 无游戏渲染。耗时包含格式不合规的回复。</p>
<blockquote>重点复核战局 A 的第 19 秒。Qwen 在口令中优先提到东廊，却提交了 WEST。模拟器按操作码行动。只读自然语言会错过这次分歧。</blockquote>
<p>战局验收条件为七人脱险、至少一名伤员撤出、最后脱离战斗。只验收结果会漏掉中途的错误。下列阵亡人数分守台与待救两组，不含状态未明者。</p>''')

def fold(title,text):
    return "<details><summary>"+esc(title)+"</summary><pre>"+esc(text)+"</pre></details>"
def body(t):
    return "\n\n".join(m["role"]+"\n"+m["content"] for m in t)
def raw(r):
    return r.get("wire_raw",r["raw"])
for letter in "AB":
    scenario=grab(ROOT/"fixtures"/f"golden-{letter}.json")
    if letter=="A":
        heading="末船还没走，东廊三人随后阵亡"
    else:
        heading="末船提前离岸，死讯属于同名旧队"
    html.append(f'<hr><h2 id="{letter.lower()}">战局 {letter}　{heading}</h2>')
    if letter=="B":
        html.append('<p>此分支把渡口七人提前脱险设为外部剧情事件，即使首令出错也可能通过。不能据此归功于模型。</p>')
    branches=[("参考轨迹",scenario)]+[(names[k],grab(result/(k+"-v2")/f"cycle-{letter}.json")) for k in names]
    html.append('<table><tr><th>轨迹</th><th>守台阵亡</th><th>待救死亡</th><th>渡口脱险</th><th>伤员撤出</th><th>验收</th></tr>')
    for name,path in branches:
        w=path["world"]
        html.append(f'<tr><td>{name}</td>'+"".join(f'<td>{w[k]}</td>' for k in ("本轮守台阵亡","待救者死亡","渡口脱险","撤离伤员"))+f'<td>{"通过" if path["acceptance"] else "未过"}</td></tr>')
    html.append('</table>')
    for i,t in enumerate(scenario["steps"]):
        html.append('<details'+(' open' if i==0 and letter=="A" else '')+f'><summary><time>+{t["t"]:02d}s</time>　{esc(t["stage"])}</summary><article>')
        for name,path in branches:
            z=path["steps"][i]
            link=z["result"].get("sent",z["messages"])
            tx=z["executed"] or "未执行"
            correct=z["executed"] in z["expected"]
            style="" if correct else "miss"
            ms=str(z["result"]["ms"])+" ms" if name!="参考轨迹" else "脚本"
            html.append(f'<h3>{name}　<b class="{style}">{tx}</b></h3><small>本分支可接受 {", ".join(z["expected"])}　·　{ms}　·　{z["ruling"]}</small>')
            html.append('<p>'+esc(z["next_observation"])+'</p>')
            if name=="参考轨迹":
                html.append('<pre>'+esc(raw(z["result"]))+'</pre>')
            html.append(fold("查看本次模型输入",body(link)))
            if name!="参考轨迹":html.append(fold("原始回复",raw(z["result"])))
        html.append('</article></details>')
html.append('<hr><h2 id="tests">逐题对照</h2><p>前 32 条是短题。末尾 8 条加入两档合成历史。点击查看发给模型的原文、判定依据和真实输出。长题的关键新消息集中在末尾。</p>')
ans=readlines(ROOT/"fixtures"/"key.jsonl")
samples=readlines(ROOT/"fixtures"/"v2-inputs.jsonl")
sets={k:readlines(result/(k+"-v2")/"scores.jsonl") for k in names}
for i,(a,x) in enumerate(zip(ans,samples)):
    html.append(f'<details><summary><code>{x["id"]}</code>　可接受 {", ".join(a["expected"])}　')
    for k in names:
        r=sets[k][i]
        op=r["score"]["op"] or "无效"
        style="" if r["score"]["right"] else "miss"
        html.append(f'<b class="{style}">{k.upper()} {op}</b>　')
    html.append('</summary><article>'+esc(a["why"])+fold("输入",body(x["messages"])))
    for k in names:
        v=sets[k][i]["result"]
        html.append(f'<h3>{names[k]}</h3><small>输入 {v["input_tokens"]} token　·　{v["ms"]} ms</small><pre>{esc(raw(v))}</pre>')
    html.append('</article></details>')
html.append('<hr><p class="label">零时 · 离线模拟 · 决定按脚本裁决，未接入正式游戏。Q 表示 Qwen，LFM 表示 Liquid。完整口径见 README.md。</p></main></html>')
(ROOT/"report.html").write_text("".join(html),encoding="utf-8")
