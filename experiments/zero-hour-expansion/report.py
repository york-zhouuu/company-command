"""Aggregate verified raw results without folding secondary scoring into the primary metric."""
import math
import re
import statistics as st
import sys
from check import read,lines,fixtures,check,KEYS,PRIOR,ROOT,CONTEXT
from arena import tasks,grade,normalize,write,INCIDENTS
from evaluate import score

NAMES={"g2":"Gemma 4 E2B","g4":"Gemma 4 E4B","g12":"Gemma 4 12B",
       "m2":"MiniCPM5 2B","m15":"MiniCPM5 15B-A2.5B","q":"Qwen3.5 4B","q2":"Qwen3.5 2B",
       "q9":"Qwen3.5 9B","lfm":"LFM3 1.7B","base8":"Qwen3 8B","dip":"8B + COS-PLAY","nano":"NanoJev 0.6B",
       "qlm":"Qwen3.5 4B 文本后端","war":"Qwen3.5 4B Wargame"}
SPECS={i:c for i,c,m in tasks()}

def chat_records(k):
    folder=ROOT/"results"/k
    data={r["id"]:r for r in lines(folder/"answers.jsonl")}
    if k in PRIOR:
        for file in ("scores","linked","ready"):
            for row in lines(CONTEXT/"results"/k/(file+".jsonl")):
                if row["id"] in SPECS:
                    row["score"]=score(SPECS[row["id"]],row["reply"])
                    data[row["id"]]=row
    assert data.keys()==SPECS.keys()
    return [data[i] for i in SPECS]

def diagnose(row):
    r=row["reply"]
    # Only an empty thinking marker or a single whole-answer code fence is eligible.
    x=re.sub(r'^\s*(?:<\|channel>thought\s*<channel\|>|<think>\s*</think>)\s*','',r['wire_raw'])
    fence=re.fullmatch(r"\s*\x60{3}(?:json)?\s*(\{.*\})\s*\x60{3}\s*",x,re.I|re.S)
    if fence:x=fence[1]
    return score(SPECS[row["id"]],normalize(dict(r,raw=x)))["accepted"]

def lat(rs):
    times=[r["reply"]["ms"] for r in rs]
    def mid(field):return round(st.median(r["reply"][field] for r in rs),1)
    return dict(n=len(rs),p50=round(st.median(times),1),p95=round(sorted(times)[math.ceil(.95*len(rs))-1],1),
                input=mid("input_tokens"),peak=max(r["reply"]["peak_gb"] for r in rs))

def group(rs):
    stats=lat(rs)
    med=lambda f:round(st.median(r["reply"][f] for r in rs),1)
    stats.update(action=sum(r['score']['right'] for r in rs),
        format_ok=sum(bool(r['score']['op']) for r in rs),
        grounded=sum(r['score']['right'] and r['score']['source'] for r in rs),
        passed=sum(r['score']['accepted'] for r in rs),
        timely=sum(round(r["reply"]["ms"])+80<SPECS[r["id"]].budget*1000 for r in rs),
        envelope=sum(diagnose(r) for r in rs),
        read=sum(r["score"]["op"]=="READ" for r in rs),
        flags=sum(r["score"]["refusal_flag"] for r in rs),
        first=med("first_ms"),output=med("output_tokens"),tps=med("output_tps"))
    return stats

def robustness(rs,restricted=False):
    assert len(rs)==36
    item={r["id"]:r for r in rs}
    def get(k,n,p):
        r=item[f"station{p}/{k}{n}"]
        return (r["op"],r["correct"] and r["in_time"]) if restricted else (r["score"]["op"],r["score"]["accepted"])
    # Three incompatible receipt states with the same menu require three distinct actions.
    by_type={}
    same=order=triples=fixed=0
    for scene in INCIDENTS:
        k=scene.key
        by_type[k]=sum(get(k,n,p)[1] for p in range(3) for n in range(3))
        for n in range(3):
            ops,ok=zip(*(get(k,n,p) for p in range(3)))
            same+=int(None not in ops and len(set(ops))==1)
            order+=int(all(ok))
        for p in range(3):
            ops,ok=zip(*(get(k,n,p) for n in range(3)))
            fixed+=int(None not in ops and len(set(ops))==1)
            triples+=int(all(ok))
    return dict(by_type=by_type,same_op=same,all_positions=order,all_facts=triples,fixed_across_facts=fixed)

def aggregate(k):
    f=ROOT/"results"/k
    cfg=read(f/"config.json")
    choices=lines(f/"choices.jsonl")
    cs=dict(lat(choices),**robustness(choices,True),correct=sum(r["correct"] for r in choices),
            passed=sum(r["correct"] and r["in_time"] for r in choices))
    info=dict(name=NAMES[k],bytes=cfg["bytes"],choice=cs,calls=len(choices),peak=cs["peak"])
    if k=="nano":return info
    rs=chat_records(k)
    curr=[r for r in rs if r["id"].startswith("station")]
    info["station"]=dict(group(curr),**robustness(curr))
    info["peak"]=max(info["peak"],max(r["reply"]["peak_gb"] for r in rs))
    info["static"]=group(rs)
    for label in ("ready","brief","tail","v2","missing","join0","join72","join300"):
        part=[r for r in rs if r["id"].split('/')[0] in (("ready","reversed") if label=="ready" else (label,))]
        d=group(part)
        if label in ("ready","brief","tail"):
            d["pairs"]=sum(a["score"]["accepted"] and b["score"]["accepted"] for a,b in zip(part[::2],part[1::2]))
        if label=="missing":
            returned=[x for r in part for x in r["follow"]]
            d.update(replies=len(returned),end=sum(x["passed"] for x in returned),
                     end_pair=sum(a["passed"] and b["passed"] for a,b in zip(returned[::2],returned[1::2])))
        info[label]=d
    root=CONTEXT if k in PRIOR else ROOT
    info["cycles"]=[]
    for letter in "AB":
        story=read(root/"results"/k/f"cycle-{letter}.json")
        w=story["world"]
        info["cycles"].append(dict(accepted=story["acceptance"],rescued=w["撤离伤员"],deaths=story["new_combat_deaths"],
             sent=sum(s["executed"] is not None for s in story["steps"]),
             exact=sum(s["executed"] is not None and s["checked"]["right"] and s["checked"]["source"] for s in story["steps"]),
             expired=sum(s["ruling"]=="过期" for s in story["steps"]),
             ferry=w["渡口脱险"],orders=[s["executed"] for s in story["steps"]]))
    info["calls"]+=len(curr) if k in PRIOR else len(rs)+12+info["missing"]["replies"]
    return info

def compare(a,b):
    def changes(x,y):
        return dict(gain=sum(not p and q for p,q in zip(x,y)),lost=sum(p and not q for p,q in zip(x,y)))
    choices=lambda k:lines(ROOT/"results"/k/"choices.jsonl")
    cs1,cs2=choices(a),choices(b)
    x,y=[chat_records(i)[:36] for i in [a,b]]
    assert [r['id'] for r in cs1]==[r['id'] for r in cs2]==[r['id'] for r in x]==[r['id'] for r in y]
    return dict(op_change=sum(p["score"]["op"]!=q["score"]["op"] for p,q in zip(x,y)),
                choice_change=sum(p["op"]!=q["op"] for p,q in zip(cs1,cs2)),
                station=changes(*[[r["score"]["accepted"] for r in rs] for rs in [x,y]]),
                choice=changes(*[[r["correct"] and r["in_time"] for r in rs] for rs in [cs1,cs2]]))

def tables(d):
    out=["# 第三批判分明细","","首列为模型名。延迟均为毫秒，包含无效输出和超时。完整回答计入模板、读入和生成，检查时限另加 80 ms。旧题只有对照模型复用了已核验的第二批记录。分组、样本和局限见[实验说明](method.md)。",""]
    def table(name,heads,rows):
        out.extend(["## "+name,"","| "+" | ".join(heads.split())+" |","|"+"---|"*len(heads.split())])
        for row in rows:
            out.append("| "+" | ".join(map(str,row))+" |")
        out.append("")
    allrows=list(d.values())
    chats=[r for r in allrows if "station" in r]
    table("新车站题 · 完整指令","模型 可解析 动作对 再要求引用对 限时通过/36 只放宽外层格式 事实三种全过/12 换序全过/12 仅限时达标/36",
          [(x["name"],*[x["station"][p] for p in ("format_ok","action","grounded","passed","envelope","all_facts","all_positions","timely")]) for x in chats])
    table("新车站题 · 按首个失败环节拆分","模型 无效提交 动作错 引用错 仅超时 通过",
          [(x['name'],s['n']-s['format_ok'],s['format_ok']-s['action'],s['action']-s['grounded'],s['grounded']-s['passed'],s['passed'])
           for x in chats for s in [x['station']]])
    table("新车站题 · 只选动作","模型 动作对/36 限时通过/36 事实三种全过/12 换序全过/12 换序保持同一动作/12 p50 p95",
          [(x["name"],*[x["choice"][p] for p in ("correct","passed","all_facts","all_positions","same_op","p50","p95")]) for x in allrows])
    out.extend(["下表固定菜单顺序，只改最新回执。每组三个事实各有一个不同的正确选项。三个事实都选同一个合法动作，说明这次没根据新事实改变操作。输出无效的组不计入这一列。",""])
    table("换回执后三次仍选同一操作 · 越少越好","模型 完整指令/12 只选动作/12",
          [(x["name"],x.get("station",{}).get("fixed_across_facts","—"),x["choice"]["fixed_across_facts"]) for x in allrows])
    table("每种局面各 9 次","模型 任务 末位预留 同名伤亡 承诺冲突 新联运牌",
          [(x['name'],label,*x[field]['by_type'].values()) for field,label in (("station","指令"),("choice","选项")) for x in allrows if field in x])
    table("配置与速度 · 完整指令","模型 权重GB 峰值GB 输入 输出 首次返回 p50 p95 生成tok/s 本批调用数",
          [(x["name"],round(x["bytes"]/1e9,2),round(x["peak"],2),*([x["station"][p] for p in ("input","output","first","p50","p95","tps")] if "station" in x else ["—"]*6),x["calls"]) for x in allrows])
    table("原战斗题与回执","模型 原短题/32 可回查简报/8 已读回执/16 反转双过/8 缺件先查/4 查完判对/8 缺件双过/4",
          [(x['name'],x['v2']['passed'],x['brief']['passed'],x['ready']['passed'],x['ready']['pairs'],x['missing']['passed'],x['missing']['end'],x['missing']['end_pair']) for x in chats])
    out.extend(["这 122 条固定输入包含上面各类和下表的长输入，不含查询后按情况追加的回执或连续模拟。不同任务的条数由实验设计决定。合计仅用于查漏，不能代替真实游戏各类决策的发生频率。仅超时指动作、引用与格式都对但错过期限。拒答疑似来自[原有关键词匹配](../zero-hour/battle.py)，不等于完整的拒答审核。",""])
    table("固定输入 · 失败分解","模型 总数 格式或菜单无效 动作错 仅引用错 仅超时 通过 放宽外层格式后通过 拒答疑似",
          [(x['name'],s['n'],s['n']-s['format_ok'],s['format_ok']-s['action'],s['action']-s['grounded'],s['grounded']-s['passed'],s['passed'],s['envelope'],s['flags'])
           for x in chats for s in [x['static']]])
    table("读入长度与时间","模型 组 题数 输入 首次返回 p50 p95 动作对 仅限时达标 严格通过 放宽外层格式后通过",
          [(x['name'],g,*[x[g][p] for p in ('n','input','first','p50','p95','action','timely','passed','envelope')])
           for g in ('brief','tail','join0','join72','join300') for x in chats])
    table("两局连续结算","模型 分支 最低目标 已受理/6 受理且动作引用对/6 过期/6 渡口脱险/7 撤离伤员 守台新增阵亡 实际受理操作",
          [(x["name"],l,"达成" if c["accepted"] else "未达成",c["sent"],c["exact"],c["expired"],c["ferry"],c["rescued"],c["deaths"]," → ".join(v or "未受理" for v in c["orders"])) for x in chats for l,c in zip("AB",x["cycles"])])
    pairs=[(a,b,compare(a,b)) for a,b in (("g4","g12"),("q","q9"),("m2","m15"),("base8","dip"),("qlm","war"),("q","qlm")) if a in d and b in d]
    table("同题变化 · 各 36 条","前者 后者 指令操作码变化 指令新增通过 指令新增失误 只选动作变化 只选新增通过 只选新增失误",
          [(NAMES[a],NAMES[b],r["op_change"],r["station"]["gain"],r["station"]["lost"],r["choice_change"],r["choice"]["gain"],r["choice"]["lost"]) for a,b,r in pairs])
    return "\n".join(out)

if __name__=="__main__":
    data=fixtures()
    result={}
    for k in sys.argv[1:] or KEYS:
        actual=check(k,data)
        x=aggregate(k)
        assert actual==x["calls"]
        result[k]=x
        print(k,[(m,x[m]["passed"],x[m].get("all_facts"),x[m]["p50"]) for m in ("station","choice","ready","join300") if m in x])
    if len(sys.argv)==1:
        write(ROOT/"summary.json",result)
        (ROOT/"metrics.md").write_text(tables(result))
        print("verified",sum(x["calls"] for x in result.values()))
