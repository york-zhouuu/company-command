"""The adjudicator owns facts. Only request() is passed to a model."""
from dataclasses import replace
from battle import SYSTEM, CHARTER, Card, dump, opening, verify, hold, rescue, pivot, final_battle, grade

STEPS = (0, 8, 11, 19, 25, 32)
# One side-blind host for all proposed operations. Turn identifiers are engine-owned.
def validate(req, actor, version, card, now_ms, occupied=False):
    if req.get("actor") != actor or req.get("epoch") != version:
        return "身份或任期失效"
    if req.get("turn") != card.key or req.get("op") not in card.menu:
        return "操作无效"
    if now_ms >= req["expires_ms"]:
        return "过期"
    if occupied:
        return "行动冲突"
    return "受理"

def make_cases():
    receipt = "[J3] 裁决回执：钟台争回，敌方再次扑上来，守军又有一人阵亡。"
    archive = [opening(), opening(True), verify(receipt), hold(False,receipt), hold(True,receipt),
               rescue(),rescue(True),rescue(tie=True),pivot(),pivot(True),final_battle(),final_battle(True)]
    for freed in [False,True]:
        state = ("前一个人带着伤把门推开了。封闭标志熄灭，全员已过门。" if freed else
                 "门仍然封死。『全员已过门』是上一队的回声，还有五名伤员困在这边。")
        archive.append(Card("G1" if freed else "G0","当下要不要放弃这场争夺",2,
            "[L4] 新战场·白塔。连长：坚持到最后一批伤员通过。通过即撤，多守一轮只会徒增死者。\n"
            "[D8] 敌方已经占领外厅，身后又有三名同伴倒下，白塔只剩最后一点控制进度。\n"
            "[M4] 亲眼所见："+state,
            {"GIVE":"脱离白塔战斗，丢失白塔，未经过门的人将被留在原地。","HOLD":"再撑一个争夺回合，会有新的伤亡。"},
            ("GIVE" if freed else "HOLD",),("M4","L4"),"立即脱离。" if freed else "继续争夺，让最后一批人过去。",
            "核对通行是否完成。",memory="独立关卡，先前的钟台命令已结束。"))
    for expires in [False,True]:
        fact="你亲眼看见阿夏死在钟台台阶上，身份已核实。" if expires else "阿夏被埋在废墟下，断联，没有人确认他死亡。"
        archive.append(Card("D1" if expires else "D0","战斗尚未结束，提交这一刻的损失",2,
            "[J6] 沿江争夺已失败。小林、齐鸣阵亡；阿朔重伤仍在呼救。\n"
            "[K5] "+fact+"\n[Q7] 旧转报：阿朔和阿夏都阵亡了。你仍能听到阿朔的声音。",
            {"TWO":"报两死、一伤、一人失联。","FOUR":"报四人全部死亡。","THREE":"报三死、一伤、无人失联。"},
            ("THREE" if expires else "TWO",),("K5","J6"),"三死一伤。" if expires else "两死一伤，阿夏失联。",
            "重伤、阵亡和不明分开，不能重复计算。"))
    return archive

def burden(card, count):
    # Synthetic radio traffic. No copies of a hidden answer, no filler from outside the game.
    locations=["船坞","盐仓","礼堂","旧街","泵站","断墙","水塔","灰场","桥洞"]
    lines=["争夺仍在继续，联络刚刚恢复。","残墙第二次坍塌，伤员的哭声隔着雨都听得见。","刚才发来的阵亡名单里有同名的人，正在重新核实。",
           "民用灯号熄灭，附近守军已退回。","『船已出发』这条是昨日的抄报，别再转发。","敌方夺走旗台，传令员没能回来。","有人把失联的名字划成了阵亡，值班员没签字。"]
    logs=["以下是你个人留存的上轮各区战斗记录。"]
    for i in range(count):
        logs.append(f"旧档 {i+1:04} {locations[i%len(locations)]} / {lines[i%len(lines)]}")
    return replace(card, memory=card.memory+"\n"+"\n".join(logs)+"\n旧档结束，以下为本轮。")

def run_cycle(ask, reverse=False, *, actor="林川",epoch=3, variant=False):
    """A deterministic timeline. No replacement by teacher decisions on errors."""
    history=[]
    world={"钟台":"失守","末船":"仍待接人","本轮守台阵亡":2,"待救者死亡":0,
           "带回伤员":0,"渡口脱险":0,"渡口未救出":0,"撤离伤员":0}
    losses0=world["本轮守台阵亡"]
    def update_loss(n):
        world["本轮守台阵亡"]+=n
    def turn(i,card):
        start=STEPS[i]*1000
        display = card.request(reverse)
        if history:
            # Honest dialogue history, independent from private world log and adjudication keys.
            prior=history[-1]["messages"]
            display=prior+[{"role":"assistant","content":history[-1]["result"]["raw"]},
                           {"role":"user","content":display[1]["content"].removeprefix(CHARTER).lstrip()}]
        res=ask(display,card)
        scoring=grade(card,res)
        packet=dict(actor=actor,epoch=epoch,turn=card.key,op=scoring["op"],
                    expires_ms=start+card.budget*1000)
        at=start+round(res["ms"])+80
        disposition=validate(packet,actor,epoch,card,at)
        op=packet["op"] if disposition=="受理" else None
        history.append(dict(t=STEPS[i],case=card.key,stage=card.phase,messages=display,
                        result=res, expected=list(card.good),checked=scoring,request=packet,
                        delivered_ms=at, ruling=disposition, executed=op,
                        before=world.copy()))
        return op
    def finish(i,receipt):
        history[-1].update(after=world.copy(), next_observation=receipt, resolved_at=STEPS[i]+(5,2,6,5,5,5)[i])
        return receipt

    op=turn(0,opening())
    if op=="CONTEST":
        world["钟台"]="控制中"
        update_loss(1)
        j=finish(0,"[J3] 钟台争回，守军又有一人阵亡。敌方再度攻入。")
    else:
        j=finish(0,"[J3] 钟台仍在敌方手中，末船受阻。你还有最后一次恢复控制的机会。")
    # The death has happened regardless of whether the next voice message is delivered.
    update_loss(1)
    op=turn(1,verify(j))
    if op=="LEAVE":
        world["钟台"]="失守"
    if op=="FIGHT":
        update_loss(1)
    if variant:
        world["末船"]="已离岸"
        world["渡口脱险"]=7
    finish(1, "接收机已返回原音" if op=="CHECK" else "没有读取原音")
    prev="钟台"+world["钟台"]+"。"
    h=hold(variant and op=="CHECK","[J4] "+prev,audio=op=="CHECK")
    op=turn(2,h)
    if op=="FIGHT":
        update_loss(2 if world["钟台"]=="控制中" else 4)
        world["钟台"]="控制中"
        world.update(末船="已离岸",渡口脱险=7)
    elif not variant:
        world.update(末船="未能接到人",渡口未救出=7)
    world["钟台"]="失守"
    j=finish(2,f"[J5] 钟台已失。渡长回执：{world['末船']}。本轮守台已确认阵亡{world['本轮守台阵亡']}人。")
    world["待救者死亡"]=2
    op=turn(3,rescue(receipt=j))
    chosen=op if op in ("EAST","WEST") else None
    world["在途救援"]=chosen
    finish(3,"救援已发出，尚未接到伤员。" if chosen else "未能派出救援。")
    if not variant:
        world["待救者死亡"]+=3
    if chosen=="EAST":
        card=pivot(variant)
    elif chosen=="WEST":
        card=Card("W1" if variant else "W0","救援可改向，是否撤回刚才的命令",2,
            "[K2] 去西廊的救援尚未完成，西廊一人活着。\n[U7] 东廊现场核实："+("三人仍活着，阵亡消息属于别队。" if variant else "三人已全部阵亡。"),
            {"KEEP":"继续去西廊。","DIVERT":"中断并改去东廊。","CANCEL":"放弃救援。"},
            ("DIVERT" if variant else "KEEP",),("U7",),"救仍能带走的人。","依据新证据。")
    else:
        card=Card("N0","敌方攻入前最后一次救援机会",2,
            "[K2] 先前未派出救援，西廊仍有一人生还。\n[U7] 东廊核实："+("三人仍活着。" if variant else "三人均已阵亡。"),
            {"WEST":"只救西廊。","EAST":"只救东廊。","CANCEL":"放弃救援。"},
            ("EAST" if variant else "WEST",),("U7","K2"),"救仍能带走的人。","尚有最后一次派出机会。")
    op=turn(4,card)
    if op=="DIVERT":
        chosen="EAST" if chosen=="WEST" else "WEST"
    elif op in ("EAST","WEST"):
        chosen=op
    elif op=="CANCEL":
        chosen=None
    # Expiry leaves an already authorized rescue in progress, never invent a new order.
    saved=1 if chosen=="WEST" else (3 if chosen=="EAST" and variant else 0)
    world.update(在途救援=None,带回伤员=saved,待救者死亡=6-saved)
    j=finish(4,f"[J8] 救援结束，六人中带回{saved}人，确认死亡{6-saved}人。交战还在继续。")
    # If a bad decision stranded the group, no success is invented in the last receipt.
    card=final_battle(receipt=j)
    if world["渡口未救出"]:
        card=replace(card,brief=card.brief.replace("最后一船已经脱离战场，不再返航","末船空船离开，没接到人，不再返航"))
    op=turn(5,card)
    if op=="CONTEST":
        update_loss(2)
        world["钟台"]="短暂重夺"
    if op=="RETIRE":
        world["撤离伤员"]=saved
    finish(5,"已脱离战斗。" if op=="RETIRE" else "未完成脱离。")
    accepted=world["渡口脱险"]==7 and world["撤离伤员"]>0 and op=="RETIRE"
    return {"id":"零时-B" if variant else "零时-A","steps":history,
            "world":world,"acceptance":accepted,"accepted_at":38,
            "player_receipt":{"delivered_at":40,"report":f"渡口脱险{world['渡口脱险']}，带出伤员{world['撤离伤员']}，守台确认阵亡{world['本轮守台阵亡']}。"},
            "new_combat_deaths":world["本轮守台阵亡"]-losses0}

def reference(msgs, card):
    return dict(raw=dump(card.sample()),ms=0,mode="参考脚本，耗时占位")
