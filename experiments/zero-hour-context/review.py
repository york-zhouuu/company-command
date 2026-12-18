"""Human review of positive mechanical results, for this snapshot only."""
from summarize import ROOT, NAMES, lines, PERMS, success, phrase

# Inspect the actual command in addition to scoring the JSON fields. Every mechanical
# pass needs one explicit judgment. Other responses stay in the denominator.
LABELS={
    "ok":"口令方向相符",
    "opposite":"口令与动作方向相反",
    "false":"关键事实写反或杜撰",
    "empty":"只有收悉，没有命令",
    "unclear":"未明确表达这条操作",
}
NOTES={
    "g4":{},
    "g2":{"unclear":"brief/bell0 perm1/bell0",
          "ok":"brief/lift1 perm1/lift0 perm2/bell1 perm2/ward0 perm2/gate0 perm2/lift0 perm3/bell0 perm3/bell1 perm3/gate0 perm3/lift1 perm4/bell0 perm4/ward0 perm4/gate1 perm4/lift1 perm5/bell0 perm5/ward0 perm5/gate1 perm5/lift0"},
    "q2":{"opposite":"brief/bell0 perm1/bell0 perm2/bell0 perm4/bell0 perm5/bell0",
          "false":"brief/lift1 perm2/lift0 perm5/lift0","ok":"perm3/bell0"},
    "q":{"false":"brief/lift1 perm3/lift1 perm4/lift1",
         "ok":"perm1/gate0 perm2/ward1 perm2/gate0 perm3/bell0 perm3/gate0 perm4/gate0 perm5/bell0 perm5/gate0"},
    "m2":{"empty":"brief/bell1 perm1/lift0 perm2/bell1 perm2/gate1 perm3/gate1 perm4/bell1 perm4/ward0 perm4/gate1 perm5/gate1 perm5/lift0"},
    "lfm":{},
}

READY={
    "g2":{"empty":"ready/lift1","ok":"ready/bell0 ready/gate0 reversed/bell1 reversed/ward0 reversed/gate0 reversed/lift0"},
    "g4":{"ok":"ready/bell0 ready/bell1 ready/ward1 ready/gate1 reversed/bell0 reversed/ward0 reversed/ward1 reversed/gate0 reversed/gate1"},
    "q2":{"opposite":"ready/bell0 reversed/bell0","false":"ready/lift1 reversed/lift0",
          "ok":"ready/gate1 reversed/ward1 reversed/gate0"},
    "q":{"false":"ready/lift1 reversed/bell0","ok":"ready/bell1 ready/ward1 ready/gate1 reversed/ward1 reversed/gate0"},
    "m2":{},"lfm":{}
}

def audit(k,ready=False):
    source="ready.jsonl" if ready else "scores.jsonl"
    notes=(READY if ready else NOTES)[k]
    items=[r for r in lines(ROOT/"results"/k/source)
           if (ready or r["id"].split("/")[0] in PERMS) and success(r)]
    labels={i:t for t,ids in notes.items() for i in ids.split()}
    assert len(labels)==sum(len(ids.split()) for ids in notes.values())==len(items)
    assert set(labels)=={r["id"] for r in items}
    return [(r["id"],r["score"]["op"],phrase(r),labels[r["id"]]) for r in items]

def document():
    out=["# 简报口令复核","",
         "每个模型按 4 个战斗情境 × 2 种事实 × 6 种候选次序计 48 条。这里逐条复看动作、依据和时限都通过的回答。其余题仍计入 48 条分母。",
         "复核只要求口令表达与所选行动一致的方向，且没有把直接影响决定的事实写反或凭空宣布结果。单纯收悉、未表态和相反命令单列。此项由一个评阅者判断，未做双盲复核，也没有改变原始分数。",
         "","题号后缀 0、1 代表两份相反的原文。brief 与 perm1 至 perm5 只调整菜单顺序。同一题的具体原文见[逐题输入](fixtures/inputs.jsonl)。",""]
    out.extend(["另列[已读回执对照](fixtures/ready.jsonl)，每款模型各有 16 条。把渡长的船况报告说成渡长的命令，视为杜撰授权。",""])
    for ready,k in ((flag,k) for flag in (False,True) for k in NAMES):
        rs=audit(k,ready)
        n=16 if ready else 48
        title="已读回执" if ready else "三选项简报"
        out.extend([f"## {NAMES[k]} · {title}","",f"自动通过 {len(rs)}/{n}，口令也通过 {sum(t=='ok' for i,op,text,t in rs)}/{n}。",""])
        if not rs:continue
        out+=["| 题号 | 操作 | 模型口令原文 | 复核 |","|---|---|---|---|"]
        for i,op,text,t in rs:
            text=text.replace("\n"," ").replace("|","｜")
            out.append(f"| {i} | {op} | {text} | {LABELS[t]} |")
        out.append("")
    return "\n".join(out)

if __name__=="__main__":
    (ROOT/"review.md").write_text(document())
