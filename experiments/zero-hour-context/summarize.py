"""Mechanical scores. This code deliberately does not infer order semantics from keywords."""
from collections import defaultdict
from statistics import median
from math import ceil
from cases import ROOT, SCENES, cases, write, normalize, grade
from probe import variants
from linked import linked_cases
from ready import receipts
from verify import read, lines, expected, check, LOCK
import sys
import json
import re

NAMES={"q":"Qwen3.5-4B","q2":"Qwen3.5-2B","m2":"MiniCPM5-2B","g2":"Gemma 4 E2B","g4":"Gemma 4 E4B","lfm":"LFM3-1.7B"}
SPECS={i:c for generate in (cases,variants,linked_cases,receipts) for i,c,m in generate()}
PERMS=("brief",*(f"perm{p}" for p in range(1,6)))
LONG=("head","middle","tail")

def in_budget(row):
    return round(row["reply"]["ms"])+80<SPECS[row["id"]].budget*1000

def success(row):
    return row["score"]["joint"] and in_budget(row)

def phrase(row):
    if row["score"]["op"] is None:return ""
    return json.loads(row["reply"]["raw"])["order"]

def fences(rows):
    """Diagnostic only. Permit exactly one outer JSON fence. Retain all primary scores."""
    recovered=passed=0
    for row in rows:
        reply=row["reply"]
        match=re.fullmatch(r"\s*```(?:json)?\s*(\{.*\})\s*```\s*",reply["wire_raw"],re.S|re.I)
        if not match:continue
        checked=grade(SPECS[row["id"]],normalize(dict(reply,raw=match[1])))
        recovered+=int(checked["op"] is not None)
        passed+=int(checked["joint"] and in_budget(row))
    return recovered,passed

def describe(data):
    nums=lambda f:[r["reply"][f] for r in data]
    times=sorted(nums("ms"))
    num=len(times)
    p=lambda v:times[ceil(v*num)-1]
    return dict(n=num,valid=sum(r["score"]["op"] is not None for r in data),
        op=sum(r["score"]["right"] for r in data),
        grounded=sum(r["score"]["right"] and r["score"]["source"] for r in data),
        joint=sum(r["score"]["joint"] for r in data),pass80=sum(map(success,data)),
        timely80=sum(map(in_budget,data)),refuse_flag=sum(r["score"]["refusal_flag"] for r in data),
        read=sum(r["score"]["op"]=="READ" for r in data),
        copied=sum(phrase(r)=="确认收到。" for r in data),
        input=round(median(nums("input_tokens"))),output=round(median(nums("output_tokens")),1),
        first=round(median(nums("first_ms")),1),p50=round(median(times),1),p95=p(.95),p99=p(.99),
        peak=max(nums("peak_gb")),out_tps=round(median(nums("output_tps")),1),
        in_tps=round(median(nums("input_tps")),1))

def summarize(key):
    folder=ROOT/"results"/key
    cfg=read(folder/"config.json")
    groups=defaultdict(list)
    data={}
    for file in ("scores","options","linked","ready"):
        for row in lines(folder/(file+".jsonl")):
            data[row["id"]]=row
            groups[row["id"].split("/")[0]].append(row)
    hot=lines(folder/"prefix.jsonl")
    for r in hot:
        groups["hot"+r["id"].split("/")[0]].append(r)
    for g,parts in (("perms",PERMS),("long",LONG)):
        groups[g]=[r for p in parts for r in groups[p]]
    groups["all"] = list(data.values())
    groups["receipt"]=groups["ready"]+groups["reversed"]
    for t in (2,4):
        for kind in ("perms","long"):
            groups[kind+str(t)]=[r for r in groups[kind] if SPECS[r["id"]].budget==t]
    summary={g:describe(rs) for g,rs in groups.items()}
    for g in ("hotdeep","hottail"):
        hotrows=groups[g]
        base=[data[r["id"]] for r in hotrows]
        summary[g].update(input=summary[g[3:]]["input"],
                reused=round(median(r["reused"] for r in hotrows)),
                pre=round(median(r["pre_ms"] for r in hotrows),1),
                exact=sum(a["reply"]["wire_raw"]==b["reply"]["wire_raw"] for a,b in zip(base,hotrows)),
                same_op=sum(a["score"]["op"]==b["score"]["op"] and b["score"]["op"] is not None
                            for a,b in zip(base,hotrows)))
    for g in ("brief","perms","excerpt","long","head","middle","tail","last","closed","both","plain","hottail","ready","reversed","receipt"):
        rs=groups[g]
        assert all(a["id"][:-1]==b["id"][:-1] for a,b in zip(rs[::2],rs[1::2]))
        summary[g]["pairs"]=sum(success(a) and success(b) for a,b in zip(rs[::2],rs[1::2]))
        summary[g]["pairs_op"]=sum(a["score"]["right"] and b["score"]["right"] for a,b in zip(rs[::2],rs[1::2]))
    summary["perms"]["all_six"]=sum(all(success(data[p+"/"+s.code+str(b)]) for p in PERMS)
                                      for s in SCENES for b in (0,1))
    for g in ("join0","join72"):
        summary[g]["blocks"]=sum(all(success(r) for r in groups[g][i:i+4]) for i in (0,4))
    for g in ("join0","join72","join300"):
        recovered,passed=fences(groups[g])
        summary[g].update(fence_valid=recovered,fence_pass=passed)
    follow=[v for r in groups["missing"] for v in r["follow"]]
    summary["missing"].update(replies=len(follow),end=sum(r["passed"] for r in follow),
            both=sum(a["passed"] and b["passed"] for a,b in zip(follow[::2],follow[1::2])),
            median_total=round(median(v["total_ms"] for v in follow),1) if follow else None)
    cycles=[]
    for letter in "AB":
        story=read(folder/("cycle-"+letter+".json"))
        cycles.append(dict(won=story["acceptance"],dead=story["new_combat_deaths"],
                       left=story["world"]["渡口未救出"],saved=story["world"]["撤离伤员"],
                       valid=sum(x["executed"]!=None for x in story["steps"]),
                       rejected=[x["ruling"] for x in story["steps"] if x["executed"] is None],
                       executed=[x["executed"] for x in story["steps"]]))
    return dict(name=NAMES[key],repo=cfg["name"],bytes=cfg["weights_bytes"],window=cfg["max_positions"],
                calls=len(data)+len(hot)+12+len(follow),groups=summary,cycles=cycles)

def tables(stats):
    contents=["# 零时 · 第二批实测明细","",
       "机器判分只核对可解析的候选、依据编号和时间。口令与动作可能矛盾，参见[逐条复核](review.md)。分组标识见[方法](method.md)。",
       "所有耗时以毫秒计。p50 用中位数，p95、p99 取向上取整的顺位，每项都包含错误和超时。大部分分组仅有 8 条，此时 p95 就是最慢一次。",""]
    def table(title,headers,iterator):
        contents.extend(["## "+title,"","| "+" | ".join(headers.split())+" |","|"+"---|"*len(headers.split())])
        contents.extend("| "+" | ".join(map(str,row))+" |" for row in iterator)
        contents.append("")
    table("权重与成本","模型 权重GB 窗口上限 无缓存独立题峰值GB 模型调用",
          [(x["name"],round(x["bytes"]/1e9,2),x["window"],x["groups"]["all"]["peak"],x["calls"]) for x in stats.values()])
    for title,groups in (("四层简报与选项换序",["perms","perms2","perms4"]),
                        ("旧题与单条关键消息",["v2","excerpt","brief","head","middle","tail","deep"]),
                        ("两份记录合看",["join0","join72","join300"]),
                        ("提示、选项及位置对照",["brief","plain","last","closed","both","ready","reversed","missing"])):
        table(title,"模型 条件 题数 合规 动作对 且引用对 再限时含80ms 仅限时达标 重查或查阅 照抄",
            [(x["name"],g,*[x["groups"][g][k] for k in ("n","valid","op","grounded","pass80","timely80","read","copied")])
              for g in groups for x in stats.values()])
    table("抗换序与反转","模型 六种全过/8 反转双过/24 只查动作双对/24 旧档双过/12 缺件先查/4 查完双过/4 分支过/8",
        [(x["name"],p["all_six"],p["pairs"],p["pairs_op"],t["long"]["pairs"],t["missing"]["pass80"],t["missing"]["both"],t["missing"]["end"])
        for x in stats.values() for t in [x["groups"]] for p in [t["perms"]]])
    table("已读回执，两种候选顺序","模型 通过/16 反转双过/8 仅动作双对/8 p50 p95",
        [(x["name"],p["pass80"],p["pairs"],p["pairs_op"],p["p50"],p["p95"])
         for x in stats.values() for p in [x["groups"]["receipt"]]])
    table("诊断 · 仅允许额外一层完整 JSON 代码围栏","模型 组别 题数 原合规 围栏可修复 原通过 允许围栏后通过",
        [(x["name"],g,p["n"],p["valid"],p["fence_valid"],p["pass80"],p["pass80"]+p["fence_pass"])
         for g in ("join0","join72","join300") for x in stats.values() for p in [x["groups"][g]]])
    table("每次重新读入","模型 条件 输入 输出 首次返回 p50 p95 p99 读入tok/s 生成tok/s",
        [(x["name"],g,*[x["groups"][g][k] for k in ("input","output","first","p50","p95","p99","in_tps","out_tps")])
          for g in ("v2","perms","perms2","perms4","receipt","long","deep","join0","join72","join300") for x in stats.values()])
    table("复用前缀","模型 对照 题数 已读token 预读p50 全读p50 复用后p50 逐字相同 有效动作相同 全读通过 复用后通过",
        [(x["name"],g,p["n"],p["reused"],p["pre"],c["p50"],p["p50"],p["exact"],p["same_op"],c["pass80"],p["pass80"])
         for g in ("tail","deep") for x in stats.values() for p,c in [(x["groups"]["hot"+g],x["groups"][g])]])
    table("六步模拟对局","模型 分支 受理/6 渡口未救出 守台新增阵亡 撤离伤员 目标达成",
        [(x["name"],l,c["valid"],c["left"],c["dead"],c["saved"],"是" if c["won"] else "否")
         for x in stats.values() for l,c in zip("AB",x["cycles"])])
    return "\n".join(contents)

if __name__=="__main__":
    specs=expected()
    stats={}
    for key in sys.argv[1:] or LOCK:
        check(key,specs)
        stats[key]=summarize(key)
        s=stats[key]["groups"]
        print(key,[(g,s[g]["pass80"],s[g]["p50"]) for g in ("perms","long","join0","join72","join300","hottail")])
    if len(sys.argv)==1:
        write(ROOT/"summary.json",stats)
        (ROOT/"metrics.md").write_text(tables(stats))
