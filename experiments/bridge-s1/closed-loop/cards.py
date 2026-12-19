"""Only the personal view crosses into question construction."""
from scenes import FIRST

def view(b):
    c=b.c
    here=b.units['me']
    visible=[(i,b.names[i],b.in_reach(i),b.x(i),b.enemies[i][1].endswith('*')) for i in b.seen]
    return dict(turn=b.turn,change=b.change,own=here['hp'],x=here['x'],seen=visible,
                last=b.last,aim=here['target'] if here['target'] in b.seen else '',
                down=b.saw_pal_down,checked=b.checked,cover=b.cover,post=b.place,
                passed=b.passed,order=b.order,reported=sorted(b.radio_known),
                facts=b.facts() if c=='F' else [])

def describe(c,p):
    seen=p['seen']
    if c=='H':
        return ('街对面的人还在。' if seen else '街对面的枪声停了。')
    if c=='E':
        return '桥头的人还在。' if seen else '我眼前没人再朝我开火。'
    if c=='G' and len(seen)==2 and seen[0][3]==seen[1][3]:
        return '两边的人还在往里跑，离门差不多远。'
    if c=='D':
        return '路边的人还在，路口还有一人。' if len(seen)==2 else (
            seen[0][1]+'还在。' if seen else '拐过路弯，已经看不见刚才交火的地方。' if p['x']<0 else '眼前的路暂时没人拦着。')
    if c=='A' and len(seen)==5 and p['turn']==1:
        return '现在我看清了五个人。前面三人都进了射程，桥中央那人走在最前，左右两人稍落后。后面两人还在射程外。'
    words=[]
    for i,name,near,x,still in seen:
        if not near:
            words.append(name+'还在射程外')
        elif still:
            words.append(name+'还在原地举着枪')
        elif x<=2:
            words.append(name+('就要冲进门了' if c=='G' else '快冲过桥头了'))
        elif c=='G':
            words.append(name+'还在往里跑')
        else:
            words.append(name+'还在往前走')
    return '，'.join(words)+'。' if words else '我暂时看不到站着的敌人。'

def make_card(c,first,p):
    if not p['turn']:
        assert len(FIRST[c])==len(first['options'])
        return dict(state=first['state'],question=first['question'],
                    options=dict(zip(FIRST[c],first['options'].values())))
    task=first['state'].split('\n')[0]
    text=p['change']
    question='我接下来做什么？'
    actions={}
    last=p['last']
    seen=p['seen']
    if c=='D':
        task='我是预备队员陈越。命令已经改了，我现在要赶到北桥，途中可以短暂停下还击。'
        if p['x']<0:
            text+='北桥就在前面。'
        elif p['x']>0:
            text+='我先前往南跑了一段，现在去北桥要折回去。'
        else:
            text+='去北桥要掉头。'
        actions['north']='立即往北桥赶。' if p['x']>=0 else '继续赶往北桥。'
    if c=='A' and p['turn']>1 and p['down'] and '方原' not in text:
        text+='方原先前倒在我身旁。'
    if c=='B' and p['down']:
        task='我是许晴，守南桥。我原来看着右边，负责左边的江澈倒下了。'
    if c=='E':
        text+=('防线就在眼前。' if p['x']<=2 else '离防线还有一段。')+'我得站住才能还击。'
        actions['advance']='继续越过西侧防线。' if p['x']<=2 else '继续往西边赶。'
    if c=='G':
        question='我现在先看住哪边？'
        if p['down']:
            task='我要守住仓库的两扇门。守门的同伴已经倒下了。'
        elif p['cover'] and '同伴' not in text:
            text+='上次我看见同伴守着'+('左门' if p['cover']=='l' else '右门')+'。'
    if c=='H':
        task='我在接应队尾的电台员。等他过去，我就跟着撤进巷子。'
        task+='我还在街口。' if p['post']=='street' else '我已经退到了巷口。'
        if p['passed'] and '亲眼' not in text:
            text+='刚才我亲眼看见他进了巷子。'
        elif not p['passed'] and '没看见' not in text:
            text+='我还不能确定他过了街口没有。'
        if p['post']=='street':
            actions['mouth']='先退到巷口，继续接应。'
        actions['watch']='继续留在这里，看清街口的动静。'
        actions['leave']='跟上前面的队伍，撤进巷子深处。'
    if c=='F':
        task='我是林川，在北桥和敌人交火。我发短报的同时还能守桥。'
        question='这次我要发什么？'
        fresh=set(p['facts'])-set(p['reported'])
        if not fresh:
            return None
        if 'l' in fresh:
            actions['send.l']='重发刚才的短报。' if last=='send.l' else '报左边桥栏旁有人开火。'
        if 'm' in fresh:
            actions['send.m']='报桥中央有人在往前跑。'
        if 'down' in fresh:
            actions['send.down']='报左边桥栏旁的人倒下了。'
        if len(fresh)>1:
            left='左边有人开火' if 'l' in fresh else '左边的人倒地'
            actions['send.'+('l' if 'l' in fresh else 'down')+'.m']='一起报'+left+'、桥中央有人往前跑。'
        if p['reported']:
            text+='我发过的短报提到过'+'、'.join(
                {'l':'左边有人开火','down':'左边的人倒地','m':'桥中央有人前进'}[f] for f in p['reported'])+'。'
        if 'down' in p['facts'] and '倒下' not in text and 'down' not in p['reported']:
            text+='之前左边桥栏旁的人倒下了。'
        actions['skip']='暂时不发，继续观察。'
    if p['own']==1 and '中弹' not in text:
        text+='我身上有伤，行动比原来慢。'
    text+=describe(c,p)
    if c!='F':
        aim=p['aim']
        if aim and len(seen)>1:
            text+='我还瞄着'+next(n for i,n,*_ in seen if i==aim)+'，换人要重新瞄准。'
        for i,name,near,_,_ in seen:
            if not near:
                continue
            action='fire.'+i
            if aim==i:
                actions[action]='继续瞄着'+name+'，能开枪就开枪。'
            elif c=='G':
                actions[action]='转向'+('左' if i=='l' else '右')+'门，拦住'+('左' if i=='l' else '右')+'边的人。'
            elif c in 'DE':
                actions[action]='停下来，向'+name+'还击。'
            else:
                actions[action]='转向'+name+'，瞄好就开火。'
        if c in 'BE' and p['down'] and not p['checked'] and (c=='B' or p['x']==6):
            actions['check']='低头看一眼江澈，暂时顾不上桥面。' if c=='B' else '停一下，看倒下的同伴能不能起来。'
        if c=='G':
            if not p['down'] and last!='watch' and len(seen)>1:
                actions['watch']='先看一眼身旁同伴的动向。'
            if len(actions)<2:
                actions['hold']='先不开火，再看一眼两扇门。'
        elif c!='H' and (len(actions)<4 or c=='A' and not seen):
            actions['hold']='停一下，看清前面的路。' if c in 'DE' else '先不开火，再看看桥面上的动静。'
        if len(actions)==1:
            actions['scan']='把视线移远一些，看看对面还有没有人。'
    assert len(actions)>=2 and len(set(actions.values()))==len(actions)
    return dict(state=task+'\n\n'+text,question=question,options=actions)
