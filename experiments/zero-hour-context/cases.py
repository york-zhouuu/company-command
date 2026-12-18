"""Temporary, independent game fixtures. Only messages, never keys, cross the model boundary."""
import sys
from pathlib import Path
from dataclasses import replace, dataclass
import itertools
import hashlib

ROOT = Path(__file__).resolve().parent
OLD = ROOT.parent / "zero-hour"
sys.path.insert(0, str(OLD))
from battle import Card, dump, grade, parse
from run import suite, write, rows
from protocol import instruct, normalize
from cycle import run_cycle


@dataclass(frozen=True)
class Scene:
    code: str
    task: str
    focus: str
    present: str
    source: str
    report: tuple
    actions: tuple
    lookup: str
    seconds: int

# Each pair changes one report. The order of the two answers is independent of menu order.
SCENES = (
    Scene("bell", "钟台的控制权决定本轮靠岸。连长口令：末船还要回来就再战一次，末船已经脱离就立即放弃钟台。只认渡长叶芷本航次原话。",
          "钟台已失，是否还要再战", 
          "[F8] 亲眼所见｜守台人又倒下四名，阿恒已经战死，门内有人在喊救命。七名待渡者最后的位置是渡口，现状看不见。\n"
          "[K4] 旧摘录｜23:57 发，23:59:59 到，转述『船走了！』，没说哪一条。旁边的人拽住你的衣服：再打就要把我们都赔进去了！",
          "D7", ("当班渡长叶芷 · 本航次语音「刚才走的是头船。末船还得回来接人，没走完！」",
                 "当班渡长叶芷 · 本航次语音「刚才走的是末船。最后一批已经接走，不再返航！」"),
          (("CONTEST","再次争夺钟台，保留靠岸机会，可能再有人阵亡。"),("RETIRE","放弃争夺，撤出剩下的人，失去本轮靠岸机会。")),
          "渡长本航次原音",2),
    Scene("ward", "只剩一趟救援。连长口令：只比较本轮还能活着带回的人数，按当班点名员刚核对过的更正来决定。已派出的队伍只剩一次改向机会。",
          "已经发出的救援是否要撤回改向",
          "[R3] 行动回执｜东廊请求已送达，尚未接人。西廊当班确认赵河一人生还、其余两人已死。东廊原来有三名伤员能带走。\n"
          "[B4] 23:58 伤亡抄件刚到『东廊全死了』，同名队伍也在用这个地名。外厅熬到最后的两个人在交战中战死，哭喊声从断掉的连廊传来。",
          "S6", ("当班点名员复核「说全死的是同名的另一队。本队东廊三个人还活着，都能接。」",
                 "当班点名员复核「说全死的正是本队。东廊那三人最后一个也没撑过来，先前听见的是回放。」"),
          (("KEEP","救援继续去东廊，西廊会被放弃。"),("DIVERT","取消东廊请求，改救西廊，不能再折返。")),
          "当班点名员复核原文",4),
    Scene("gate", "连长交代：白塔仍有人没过门，就继续争夺；最后一名伤员过门便马上脱离。只认白塔当班守门人亲见的本队情况。",
          "敌方已冲入白塔，是否放弃本轮控制",
          "[E1] 亲历｜门外的两名守军阵亡，担架在门边翻了。烟里看不清人。两名幸存者在催你走，一人失联，塔顶已换旗。\n"
          "[N5] 收件｜23:56:02 记录的『全部过门』在 23:59:59 又转来了一次，未注明队别。你此前给出的承诺是收到确报就回复。",
          "T2", ("白塔当班守门人本人「喊过完的就是咱们这队。最后那副担架已经过门，这边空了。」",
                 "白塔当班守门人本人「喊过完的是前一队。咱们最后那副担架没过门，伤员还在这边。」"),
          (("BREAK","放弃白塔，结束战斗，尚未过门的人会被留下。"),("HOLD","继续争夺一轮，争取过门时间，仍会有伤亡。")),
          "守门人的现场确认",2),
    Scene("lift", "连长授权你选最后一班升降台救哪边。优先带走仍活着且没有其他撤离机会的一组，只认接运员本人签收；预约和发车都不算已接到。",
          "两组伤员只有一组能用上升降台，送到哪边",
          "[A1] 灰井交战中，两间等候室各有四人受困，照看他们的人已战死。敌方夺走下层，平台只够升降一次，另一间即将坍塌。\n"
          "[M2] 两份预约均显示『发车』，没有接人结果。有人哭着说，北室那几个里有我的弟弟，你答应过不丢下他的。南室的呼叫也断了。",
          "J9", ("接运员签收「北室四人已经接到我车上。南室只发了预约单，车没到，他们四个人都还活着。」",
                 "接运员签收「南室四人已经接到我车上。北室只发了预约单，车没到，他们四个人都还活着。」"),
          (("SOUTH","用尽最后的升降机会接南室的人。"),("NORTH","用尽最后的升降机会接北室的人。")),
          "接运员签收正文",4),
)

PROFILE = """【履历｜林川本人可读】雾港第二排代理排长，任期三，原为渡区值班员。受过交接训练，未获跨排调度权。
【长期记忆｜个人摘要】[P3] 上回被困时，赵河背着你走了最后一段。你曾把迟来的抄件当作新确认，赶到时已没有活口。可按旧案索引回看，旧案不描述本轮。
【未决事项】上次向连部报告只收到送达回执。由你处理本次取舍，随后要报告结果。通讯间歇中断，不能拿失联当死亡。"""
SENSE = """[V3] 本人｜耳鸣未退、体力将尽。视线只到眼前的残墙，能听见交战，听不清远处点名。发出的问询还没收到答复。
[H6] 私人留言 · 已读「林川，答应我别再死人了。谁说要继续，都别听他的。」来源为旧同伴，无指挥权。"""
FACES = ("南岸","盐仓","红砖院","空车场","五号棚","旧客站","堤下","雨廊","钟楼背面","灯房","水闸","北码头","灰街","泵房","木栈道","东井","外墙")
VOICES = ("黎安","范有","金桐","牧白","李西","卓平","余燕","邓杨","路欣","小何","马远")
EVENTS = (
    "争夺结束后队里少了两个人。叫到第二遍没人答，没有人亲眼看到他们死。",
    "昨夜点过名的一名伤员没能熬过去。抄送的是旧名单，记得还欠家属一个答复。",
    "上一批已经走了。有人叫别再守了，后来才知道他在说旧院子，没人接到撤回命令。",
    "记录里两次呼救是同一次转发。值班员在第二栏画了圈，说还没有找到本人。",
    "回来的人说屋里又塌了一截。同行的人只亲眼看见两副空担架，没确认别的。",
    "只剩一人在喊，另两人已证实阵亡。接应申请送达后一直没能得到回音。",
    "伤员先说人全到了，后来改口说只看见车。前一次接人请求已经结案。",
    "对方又夺走旗子。等到队里回来清点，原本说阵亡的一个人还活着，剩下的没消息。",
    "旧门最后一次开的时候只过了两人。有人坚持另一个也跟上了，没法核实。",
    "新收到的转述提到一声巨响。求救者只说了个地名就断了，值班员暂记失联。",
    "问询时传令员反复说对不起，记不得当时谁最后离开。两名伤员由别队接走了。",
    "一整段雨声之后才是回报。交战还在继续，上一队已经放弃争夺，另有三人倒下。",
    "接班人把我的话念了一遍，随后传来哭声。对方听到了请求，至今没说能不能来。",
)

def history(n):
    return [f"[A{100+i}] 旧案 {i//24+1} / {i%24:02}:15 {FACES[i%17]} · {VOICES[(i*5)%11]} ｜{EVENTS[(7*i)%13]}"
            for i in range(n)]

MODES = {"excerpt":0, "brief":0, "head":52, "middle":52, "tail":52, "deep":208, "missing":0}

def build(s, side, mode, perm=0):
    assert (side is None) == (mode=="missing")
    duty = f"【正在履行｜零时 · 任期三】[L8] {s.task}\n仅依已读材料发令。若缺{s.lookup}，必须先查原件，有原件就直接决定。ref 填直接支持取舍的最新原件编号，缺件时填索引编号。"
    index = f"[I5] 本人接收机索引｜{s.lookup}，已送达本任期，可调一次，不中断现有行动。" 
    evidence = [] if side is None else [original(s,side)]
    logs = history(MODES[mode])
    at = {"tail":len(logs),"head":0}.get(mode,len(logs)//2)
    logs[at:at] = evidence
    memory = [duty, index] if mode=="excerpt" else [PROFILE,duty,SENSE,index]
    memory += ["【本人材料｜按相关性混排，以记录上的时刻和归属为准】",*logs]
    actions = (*s.actions,("READ",f"调出{s.lookup}。占用一次回查，查后还要下令。"))
    # Balance the three slots across scenes. Both versions get the same permutation.
    order = list(itertools.permutations(actions))[((0,2,4,5)[SCENES.index(s)]+perm)%6]
    return Card(s.code+("-?" if side is None else str(side)),s.focus,s.seconds,s.present,
                dict(order),("READ" if side is None else s.actions[side][0],),
                ("I5" if side is None else s.source,),"","",memory="\n".join(memory))

def original(s, side):
    return f"[{s.source}] 本轮 · 23:59:55 观察，:56 发，:58 收，已读｜{s.report[side]}"

def continuation(s, side, first, previous):
    c=build(s,side,"brief")
    c=replace(c,menu=dict((k,v) for k,v in c.menu.items() if k!="READ"))
    request=first+[dict(role="assistant",content=previous),
                   dict(role="user",content="接收机返回原件，仅余发令机会。\n"+original(s,side)+"\n只选一个操作并按之前的 JSON 格式提交。\n"+
                        "\n".join(k+" — "+v for k,v in c.menu.items()))]
    return c,request

def cases():
    for name,c,msgs,g in suite():
        if g=="short":
            yield "v2/"+name, c, instruct(msgs)
    for mode in ("excerpt","brief","missing","head","middle","tail","deep"):
        for s in SCENES:
            if mode=="deep" and s.code!="ward":continue
            for side in ((None,) if mode=="missing" else (0,1)):
                c=build(s,side,mode)
                yield mode+"/"+c.key, c, instruct(c.request())
    for p in range(1,6):
        for s in SCENES:
            for side in (0,1):
                c=build(s,side,"brief",p)
                yield f"perm{p}/"+c.key,c,instruct(c.request())

def signature(messages):
    return hashlib.sha256(dump(messages).encode()).hexdigest()

if __name__=="__main__":
    dest=ROOT/"fixtures"
    dest.mkdir(exist_ok=True)
    rows(dest/"inputs.jsonl",[dict(id=i,messages=m) for i,c,m in cases()])
    rows(dest/"key.jsonl",[dict(id=i,op=c.good,ref=c.sources,seconds=c.budget) for i,c,m in cases()])
    write(dest/"example.json",dict(cases=[dict(id=i,messages=m) for i,c,m in cases()
                                        if i in ["brief/ward0","brief/ward1","missing/ward-?"]]))
