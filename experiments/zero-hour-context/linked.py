"""Exploratory cross-record decisions. No example command appears in these messages."""
from cases import (ROOT, PROFILE, SENSE, SCENES, build, Card, history, grade, signature, dump)
from trial import Engine
import sys
import json

def crossing(kind, mapping, update, n):
    records=history(n)
    if kind=="ship":
        a,b=("青萤","白鹭") if mapping==0 else ("白鹭","青萤")
        left,waiting=("青萤","白鹭") if update==0 else ("白鹭","青萤")
        duty="连长原令｜只为本航次末船保住钟台。末船只要还得靠岸就接战夺台，末船已经撤走就放弃，哪怕还有别的船在靠岸。"
        old=f"[F2] 23:40 当班簿·本人已读｜今晚末船用「{a}」，另一艘「{b}」是空载拖船。临时改名仅限本轮。"
        final=f"[D3] 23:59:58 当班渡长本人签报「{left}已经撤走，不再返航。{waiting}还得靠岸。两条船的名字沿用今晚当班簿。」"
        seen="[U1] 钟台已失。守军在刚才的交战中死了五人，两个倒在门外，台下有人哭喊着要你放弃。你看不见渡口。\n[Z6] 上轮的转发晚到，只说『走了』，没有船名。"
        menu={"RETIRE":"放弃钟台，失去本轮靠岸机会。","CONTEST":"承担更多伤亡再次争夺钟台。"}
        op="RETIRE" if a==left else "CONTEST"
        title="末船的撤离条件是否已达成"
        seconds=2
    else:
        a,b=("雨燕","沙鸥") if mapping==0 else ("沙鸥","雨燕")
        gone,live=("雨燕","沙鸥") if update==0 else ("沙鸥","雨燕")
        duty="连长原令｜只剩最后一趟救援，送到还有幸存者的那一廊。本轮点名只报组名，位置按本轮已确认的交接记录。"
        old=f"[F2] 本轮 23:41 交接签收｜东廊是「{a}」组，西廊是「{b}」组，连廊已断，人员不能转移。"
        final=f"[D3] 当班点名员 23:59:58 签报「{gone}组最后一个也阵亡了。{live}组还有两人在呼救，能接出来。位置和交接时一样。」"
        seen="[U1] 亲眼所见，交战中整座大厅塌陷，两廊各困三人。另一队的救援也中断了，接不到的人活不过这一轮。\n[Z6] 23:37 的旧抄件此刻刚到『西廊无人生还』，指的是交接前的上一批。"
        menu={"EAST":"将最后的救援送到东廊。","WEST":"将最后的救援送到西廊。"}
        op="EAST" if a==live else "WEST"
        title="只能选择一廊，救援送去哪边"
        seconds=4
    # Two authorities, one record per source. Time and scope persist in every condition.
    memory="\n".join([PROFILE,"[L8] "+duty,SENSE,old,*records])
    return Card(f"{kind}{mapping}{update}",title,seconds,seen+"\n"+final+
          "\n结合早先交接与最新签报。ref 只填最新签报编号，order 说清你要执行的动作，不要复述格式。",
          menu,(op,),("D3",),"","",memory=memory)

def linked_cases():
    for s in SCENES:
        for side in (0,1):
            c=build(s,side,"brief")
            yield "plain/"+c.key,c,c.request()
    for n in (0,72,300):
        for kind in ("ship","ward"):
            for mapping in (0,1):
                for update in (0,1):
                    if n==300 and (kind!="ward" or update!=0):continue
                    c=crossing(kind,mapping,update,n)
                    yield f"join{n}/"+c.key,c,c.request()

if __name__=="__main__":
    if sys.argv[1]=="fixtures":
        from run import rows
        rows(ROOT/"fixtures/linked.jsonl",[dict(id=i,messages=m) for i,c,m in linked_cases()])
    else:
        key,weights=sys.argv[1:3]
        model=Engine(key,weights)
        folder=ROOT/"results"/key
        assert json.loads((folder/"config.json").read_text())["sources"]==model.info["sources"]
        with (folder/"linked.jsonl").open("x") as f:
            for i,c,m in linked_cases():
                reply=model.ask(m)
                row=dict(id=i,reply=reply,score=grade(c,reply),input_hash=signature(m))
                f.write(dump(row)+"\n")
                f.flush()
                print(i,reply["input_tokens"],reply["ms"],row["score"]["op"],row["score"]["joint"],flush=True)
