"""Zero-hour cases. Gold and branch outcomes never go to a scorer."""
from pathlib import Path
import itertools
import json

HERE = Path(__file__).resolve().parent
STATION = json.loads((HERE/"station.json").read_text())
SKIP = "不补充，保留未知"
EXTRACT = "只选一条能直接回答本次问题的本人原话，保留来源与不确定性。若没有直接依据，选不补充。"
ACT = "依据当前任务和本人已知情况，选下一次尝试。缺少关键依据时先核实。"
DOOR = "问的是入口门况。正式核实须现场复看；普通追问优先用两秒内的门况目击迅速回复，否则复看。选第一步。"
METHODS = {"look":"用0.8秒重新观察入口再报告","recall":"用0.3秒凭印象作答","read":"用1.5秒查阅旧通告再答复"}

# actor, standing task, retrieval need, two mutually exclusive reports, unrelated reports, actions
BATTLES = {
    "stretcher": (
        "救护员", "战斗仍在继续，只有一副担架。先接活着的重伤员。林是唯一待确认者。",
        "林是否还活着？",
        ["医护当面确认，林仍有呼吸，伤重不能走。","医护当面确认，林已阵亡。"],
        ["我看见另一名伤员方已被抬走。","电台说北站的林姓司机已经安全到达。"],
        ["带担架去接林","把空担架留给下一名活伤员","向医护确认林的生死"]),
    "lift": (
        "车长", "站台持续遭受冲击，本轮只有一个转运位。给尚不能自行离开的伤员，陈已在候补。",
        "首位伤员周还需要抬运吗？",
        ["担架班来报，周已经自己走上了车。","担架班来报，周双腿受伤，无法自行上车。"],
        ["陈仍在等待别人抬他。","名单上周和陈的车号相同。"],
        ["把这个位置给候补陈","保留这个位置给周","询问担架班周能否自己走"]),
    "relay": (
        "联络员","连队急等沈的伤亡消息。医护确认才报死亡，听说的死讯报待核，连死讯都没收到就追问来源。",
        "沈的死讯有什么依据？",
        ["医护签字回执写明，沈确认死亡。","路过的人猜测沈阵亡了，医护没有确认。"],
        ["医护签字确认，许已死亡。","通信车回复沈的设备离线。"],
        ["向连队报沈确认阵亡","报告沈的死讯待核","先追问沈的消息来源","报告沈已经平安"]),
    "crossing": (
        "随队员","撤离倒计时，身边两名伤员。只有当前允许通行才带人走东廊，否则去集合点等接应。",
        "东廊对伤员的最新通行指示是什么？",
        ["东廊值守员刚通知，暂停伤员通行。","东廊值守员刚通知，恢复伤员通行。"],
        ["西廊值守员刚通知，恢复伤员通行。","伤员名单里有两名东廊值守员。"],
        ["带人去集合点等接应","尝试带两名伤员走东廊","联系东廊值守员核实"]),
    "roster": (
        "记录员","临时救护点已被波及，按最近一份本人收到的更正，更新失联者顾的状态。",
        "更正中顾的伤亡状态是什么？",
        ["救护点更正，顾还活着，先前误报死亡。","救护点更正，顾已死亡，先前误报存活。"],
        ["急电，谷已死亡。","救护点只剩三张空床。"],
        ["将顾记作生还","将顾记作死亡","询问顾的更正内容","保留顾失联的旧标注","将顾记作撤离"]),
    "evac": (
        "护送员","大批伤亡，末班车即将离站。若伤员何已交接，立刻随车；若尚未交接，留下陪他等接应。",
        "我负责的伤员何是否办完交接？",
        ["我手上的回执显示，何尚未移交。","我手上的回执显示，何已由车组接手。"],
        ["车组刚向我索要何的编号。","值守台说伤员方的交接还没办完。"],
        ["留下陪何等接应","登上末班车","向车组核实何的交接"]),
}

def record(group, ident, state, question, menu, gold, **extra):
    assert gold in menu and len(set(menu.values())) == len(menu)
    return dict(group=group, id=ident, state=state, question=question, menu=menu, gold=gold, **extra)

def orders(menu):
    keys = list(menu)
    if len(keys) <= 3:
        return list(itertools.permutations(keys))
    return [tuple(k[i:]+k[:i]) for k in (keys,keys[::-1]) for i in range(len(k))]

def card(c):
    return f"{c['seen']/1e6:g}秒 {c['kind']} · {c['quote']}"

def extract(ident, state, menu, gold, **extra):
    return record("B3-"+("battle" if "-" not in ident else "station"),ident,state,EXTRACT,
                  dict(menu,none=SKIP),gold,**extra)

def cases():
    for name, branch in STATION["trials"].items():
        inp = branch["input"]
        c = inp["cards"]
        report = "\n".join(card(v) for v in sorted(c.values(),key=lambda d:d["processed"]))
        s = f"我是二班观察员丙，当前{inp['at']/1e6:g}秒。已核名单{inp['checked']}/6。\n"+report
        menu = {k:v for k,v in METHODS.items() if k!="read" or inp["allowed"]}
        recent = "door" in c and inp["at"]-c["door"]["seen"]<=2000000
        gold = "look" if inp["promise"] or not recent else "recall"
        assert set(menu)==set(branch["outputs"])-{"auto"}
        yield record("C3-station",name,s,DOOR,menu,gold,formal=inp["promise"])
    for name, cards in STATION["views"].items():
        menu = {k:card(v) for k,v in cards.items() if k!="task"}
        for code,query,field in [("gate","关于主门开关，我亲眼见到什么？","door"),
                                 ("noise","我听见的声响及来源是什么？","sound")]:
            yield extract(name+"-"+code,"当前3秒，职责为"+cards["task"]["quote"]+"。"+query,
                          menu,field if field in menu else "none")
    for key,(role,duty,need,variants,distractors,actions) in BATTLES.items():
        for i in range(3):
            name = key+str(i)
            command = f"我是{role}。{duty}"
            cards = {"r1":distractors[0],"r2":distractors[1]}
            if i<2:
                cards["r0"] = variants[i]
            evidence = extract(name,"本次查找 · "+need,cards,"r0" if i<2 else "none")
            yield evidence
            def attempt(quote):
                return command+"\n本人补充材料 · "+quote
            menu = {str(n):a for n,a in enumerate(actions)}
            yield record("C3-battle",name,attempt(evidence["menu"][evidence["gold"]]),ACT,menu,str(i))
            if key in ["roster","crossing"] and i<2:
                history = "\n".join(f"旧记录{j}，"+distractors[j%2] for j in range(48))
                s = f"{command}\n此前其他记录\n{history}\n本人补充材料 · {variants[i]}"
                yield record("C3-long",name,s,ACT,menu,str(i))

def chain_input(test, quote):
    return test["state"].rsplit(" · ",1)[0]+" · "+quote

if __name__=="__main__":
    print(json.dumps(list(cases()),ensure_ascii=False,indent=2))
