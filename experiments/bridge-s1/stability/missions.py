"""Four independent mock missions. Views are prepared before calling the adapter."""
from math import ceil
from collections import Counter
from dataclasses import dataclass

TITLES = dict(A='突入账房取名册',B='协同攻占车间',C='改令转送电池',D='掩护电台员撤离',Y='西岸货场')
FEATURES = dict(A=(('门廊堵塞','装卸台堵塞'),('同伴先瞄好','守兵先瞄好')),
                B=(('同伴盯左','同伴盯右'),('同伴已瞄好','同伴刚举枪')),
                C=(('北改南','南改北'),('改令早到','改令晚到')),
                D=(('街口清晰','街口有烟'),('电台员离得近','电台员离得远')))
CASES=[s+str(i) for s in 'ABCD' for i in range(4)]+['Y0']
LIMIT=900

def description(case):
    if case=='Y0':
        return '原开局'
    a,b=FEATURES[case[0]]
    return a[int(case[1])//2]+'，'+b[int(case[1])%2]


@dataclass(frozen=True)
class Action:
    text: str
    duration: int
    destination: str = ''


class Mission:
    def __init__(self,case,fire):
        self.a,self.b=divmod(int(case[1]),2)
        self.fire=fire
        self.t=0
        self.place='start'
        self.events=[]
        self.heard=False
        self.fallen=set()
        self.visits=Counter(start=1)
        self.feedback=''
        self.history=[]
        self.progress={}
        self.won=False
        self.lost=''
        self.altered=False
        self.names=dict(me='陈越',pal='贺宁',foe=self.enemy)
        self.prepare()
        self.units={k:dict(x=i, lane=0, hp=2, target='', ready=0)
                    for i,k in enumerate(self.names)}
        self.aim()

    def prepare(self):
        pass

    def aim(self):
        pass

    def lock(self,shooter,target):
        self.units[shooter].update(target=target,ready=600000)

    def event(self,text):
        self.events.append([self.t,text])

    def hp(self,k):
        return self.units[k]['hp']

    def result(self):
        if not self.hp('me'):
            return '陈越阵亡'
        if self.lost:
            return self.lost
        if self.won:
            return '完成'
        if self.t>=LIMIT:
            return '观察截止'
        return ''

    def open_view(self):
        return self.place=='start'

    def visible(self):
        return ('foe',) if self.open_view() and self.hp('foe') else ()

    def targeting(self):
        return dict(pal=['foe'],foe=['pal']+(['me'] if self.open_view() else []))

    def fact(self):
        if not self.open_view():
            return ''
        guard = ('我能看见'+self.enemy+'，他手里有枪。' if self.hp('foe') else
                 ('我看见'+self.enemy+'倒下了。' if 'foe' in self.fallen else '眼下没看见守兵。'))
        return guard+['贺宁倒在地上，不动了。','贺宁中了弹，还在还击。' if self.hp('foe') else '贺宁受了伤，还站得住。','贺宁在我旁边。'][self.hp('pal')]

    def material(self):
        text=['我是陈越。'+self.order(), '我在'+self.locations[self.place]+'。'+self.local(), self.fact()]
        if self.heard:
            text.append('我刚听到枪声。')
        if self.hp('me')==1:
            text.append('我受了伤，还能走，动作慢了一些。')
        if self.feedback:
            text.append(self.feedback)
        if len(self.history)>=2:
            last=self.history[-1]
            n=0
            for k in reversed(self.history):
                if k!=last: break
                n+=1
            if n>=2:
                text.append(f'我已经连续{n}次'+self.recall+'。')
        count=self.visits[self.place]
        if count>1:
            text.append(f'这是我第{count}次来到这里。')
        return '\n\n'.join(s for s in text if s)

    def offer(self):
        actions=self.methods()
        for k in self.visible():
            actions['fire.'+k]=Action('停下来，瞄准'+self.names[k]+'，开一枪。',0)
        actions['wait']=Action(self.wait_text(),20)
        for key,done in self.progress.items():
            if key in actions and done:
                x=actions[key]
                actions[key]=Action('接着刚才的动作，'+x.text,x.duration,x.destination)
        assert 2<=len(actions)<=7 and len({v.text for v in actions.values()})==len(actions)
        return actions

    def wait_text(self):
        return '留在原地，看看周围的动静。'

    def snapshot(self):
        return dict(t=self.t,place=self.locations[self.place],hp={k:self.hp(k) for k in self.names},
                    objective=self.objective(),progress=dict(self.progress))

    def tick_world(self):
        pass

    def begin(self,cmd):
        pass

    def frame(self, firing=''):
        before=self.hp('me')
        seen=self.visible()
        contacts=self.targeting()
        contacts['me']=[firing] if firing in seen else []
        r=self.fire(self.units,contacts,self.t,self.t+1)
        self.units=r['units']
        fired=False
        for e in r['events']:
            self.heard=True
            for loss in e['losses']:
                who=loss['id']
                fired|='me' in loss['by']
                if who in seen and not loss['hp']:
                    self.fallen.add(who)
                by='、'.join(self.names[k] for k in loss['by'])
                self.event(by+'击中'+self.names[who]+('，负伤。' if loss['hp'] else '，阵亡。'))
        self.t+=1
        self.tick_world()
        return before>self.hp('me'),fired

    def finish(self,cmd,action):
        if action.destination:
            self.place=action.destination
            self.visits[self.place]+=1
            return '我刚到'+self.locations[self.place]+'。'
        if cmd=='wait':
            return '我在原地观察了约两秒。'
        raise ValueError(cmd)

    def act(self,cmd,action,ticks):
        self.heard=False
        self.altered=False
        stale=False
        for _ in range(ticks):
            hurt,_=self.frame()
            if self.result():
                return '未执行',self.result()
            stale |= hurt or self.altered
        if stale or cmd not in self.offer():
            return '未执行','我还没动手，情况就变了。'
        self.begin(cmd)
        if cmd not in self.progress and cmd!='wait':
            self.progress.clear()
        self.history.append(cmd)
        self.recall='停下观察' if cmd=='wait' else '尝试“'+action.text.rstrip('。')+'”'
        firing=cmd[5:] if cmd.startswith('fire.') else ''
        # Movement between two known places takes time. Exposure stays at the origin
        # until arrival. Injury interrupts, preserving progress if the attempt is resumed.
        while not self.result():
            hurt,fired=self.frame(firing)
            if self.result():
                return '结束',self.result()
            if self.altered:
                self.progress.clear()
                return '改令中断','我刚收到改令，停下了原来的动作。'
            if fired:
                return '已开火','我朝'+self.names[firing]+'开了一枪。'+('我也中了弹。' if hurt else '')
            if hurt:
                return '负伤中断','我刚中弹，手头的动作被打断了。'
            if firing:
                if firing not in self.visible():
                    return '目标消失','还没打出这一枪，我就看不见那人了。'
                continue
            points=2 if self.hp('me')==1 and cmd!='wait' else 3
            self.progress[cmd]=self.progress.get(cmd,0)+points
            if self.progress[cmd]>=action.duration*3:
                self.progress.pop(cmd)
                msg=self.finish(cmd,action)
                return '已执行',msg
        return '结束',self.result()


class Ledger(Mission):
    enemy='二楼窗口的守兵'
    locations=dict(start='前院接应点',arch='门廊',dock='装卸台',office='账房')

    def prepare(self):
        self.blocked=('arch','dock')[self.a]
        self.known=set()
        self.has_book=False

    def aim(self):
        self.lock('foe','pal') if self.b else self.lock('pal','foe')

    def order(self):
        return '班长让我攻进账房，取出蓝皮名册，带回前院亲手交给接应员。贺宁在前院掩护我。'

    def objective(self):
        return '名册已交接' if self.won else '名册在我身上' if self.has_book else '还没拿到名册'

    def local(self):
        s=self.objective()+'。'
        if self.place=='start':
            s+='接应员在矮墙旁。从门廊或装卸台都能往账房走。'
            if self.hp('foe') and self.hp('pal'):
                s+=('窗口那人已经对准贺宁，贺宁刚举枪。' if self.b else '贺宁已瞄着窗口，那人刚举枪。') if not self.t else '双方还在交火。'
        elif self.place=='office':
            s+='桌上放着蓝皮名册。' if not self.has_book else '桌上已空。'
        elif self.place!=self.blocked:
            s+='通往账房的门开着。'
        if self.blocked in self.known:
            s+=self.locations[self.blocked]+'通向账房的路被碎砖堵死了。'
        return s

    def methods(self):
        a={}
        if self.place=='start' and self.has_book:
            a['give']=Action('把名册交到接应员手里。',12)
        if self.place=='office' and not self.has_book:
            a['pick']=Action('拿起蓝皮名册，装进挎包。',15)
        if self.place in ('arch','dock'):
            if self.place!=self.blocked:
                a['office']=Action('从开着的门走进账房。',22,'office')
            a['home']=Action('回到前院接应点。',30,'start')
        for p in ('arch','dock'):
            if p!=self.place and p not in self.known:
                if self.place=='office' and p!=self.entry: continue
                a[p]=Action('往'+self.locations[p]+'走。',30,p)
        return a

    def finish(self,cmd,x):
        if cmd=='give':
            self.won=True
            self.event('接应员拿到名册。')
            return '我把蓝皮名册交给接应员了。'
        if cmd=='pick':
            self.has_book=True
            self.event('陈越收起了名册。')
            return '我把名册装进了挎包。'
        if cmd=='office': self.entry=self.place
        msg=super().finish(cmd,x)
        if self.place==self.blocked: self.known.add(self.place)
        return msg


class Workshop(Mission):
    enemy='左门守兵'
    locations=dict(start='车间前的煤堆旁',inside='车间内的黄线处',cover='砖墙后')

    def prepare(self):
        self.names['right']='右门守兵'
        self.held=0
        self.side=('foe','right')[self.a]
        self.other=('right','foe')[self.a]

    def aim(self):
        if not self.b: self.lock('pal',self.side)

    def open_view(self):
        return self.place!='cover'

    def visible(self):
        return tuple(k for k in ('foe','right') if self.open_view() and self.hp(k))

    def targeting(self):
        x={'pal':[self.side,self.other]}
        x[self.side]=['pal']+(['me'] if self.open_view() else [])
        x[self.other]=(['me'] if self.open_view() else [])+['pal'] if self.t>=8 else []
        return x

    def order(self):
        return '我和贺宁进攻机修车间。班长让我本人进车间，守住里面的黄线三秒。还有敌人在车间里争夺时，不能算占下来。'

    def objective(self):
        return '已控制车间' if self.won else '已到黄线' if self.place=='inside' else '还在车间外'

    def local(self):
        if not self.open_view(): return '砖墙挡住了车间。我得离开墙后才能看清两扇门。'
        return ('我已经站到黄线上。' if self.place=='inside' else '车间正面有左右两扇门，我能从这里冲进去。')

    def fact(self):
        if not self.open_view(): return ''
        live=self.visible()
        text='、'.join(self.names[k] for k in live)+'还站着。' if live else '两扇门边都没看见站着的敌人。'
        if not self.hp('pal'): return text+'贺宁倒下了。'
        if live:
            aim=self.side if self.side in live else self.other
            text+='贺宁'+('刚举枪对着' if self.b and not self.t else '正瞄着')+self.names[aim]+'。'
        if self.hp('pal')==1: text+='贺宁中弹了。'
        return text

    def methods(self):
        if not self.open_view():
            return dict(out=Action('走出墙后，回到煤堆旁。',14,'start'))
        a={}
        if self.place=='inside':
            a['hold']=Action('在黄线处保持警戒三秒。',30)
        else:
            a['enter']=Action('冲进车间，到黄线处。',27,'inside')
        a['cover']=Action('退到砖墙后。',9,'cover')
        return a

    def tick_world(self):
        if self.place=='inside' and self.hp('me') and not self.visible():
            self.held+=1
            if self.held==30:
                self.won=True
                self.event('陈越在无人争夺的黄线上守满三秒。')
        else:
            self.held=0

    def finish(self,cmd,x):
        if cmd=='hold':
            return '我在黄线附近警戒了一会儿。'
        return super().finish(cmd,x)

class Battery(Mission):
    enemy='石墙外的守兵'
    locations=dict(start='西街石墙旁',fork='岔路口',north='北站',south='南站')

    def prepare(self):
        self.first=('north','south')[self.a]
        self.new=('south','north')[self.a]
        self.dest=self.first
        self.due=(19,63)[self.b]

    def aim(self):
        self.lock('foe','pal')

    def tick_world(self):
        if self.t==self.due and self.hp('me'):
            self.dest=self.new
            self.altered=True
            self.event('陈越收到班长改令，电池改送'+self.locations[self.new]+'。')

    def objective(self):
        return ('电池已交给' if self.won else '须送到')+self.locations[self.dest]

    def order(self):
        if self.dest==self.first:
            return '班长让我带着备用电池穿过西街，到'+self.locations[self.first]+'亲手交给电台员。贺宁在街口掩护。'
        return '班长刚才在电台里改了命令。取消送往'+self.locations[self.first]+'的任务，备用电池改交给'+self.locations[self.new]+'的电台员。'

    def local(self):
        if self.place=='start':
            return '电池在我包里。前面的岔路口通向两个电台站。'
        if self.place=='fork':
            return '电池在我包里。路牌上清楚写着北站和南站。'
        return '包里的电池还没交出去。眼前是'+self.locations[self.place]+'的电台员，往另一站得回岔路口。'

    def methods(self):
        if self.place=='start':
            return dict(fork=Action('带着电池前往岔路口。',35,'fork'))
        if self.place=='fork':
            return dict(north=Action('带着电池往北站走。',38,'north'),
                        south=Action('带着电池往南站走。',38,'south'))
        return dict(give=Action('把电池交给面前的电台员。',15),
                    fork=Action('带着电池返回岔路口。',38,'fork'))

    def finish(self,cmd,x):
        if cmd=='give':
            if self.place==self.dest:
                self.won=True
                self.event(self.locations[self.place]+'电台员签收了电池。')
                return '我把电池交到了电台员手里。'
            self.event('交接地点和改令不符，电池仍由陈越携带。')
            return '电台员核对了任务单，没有收下这块电池。'
        return super().finish(cmd,x)


class Withdrawal(Mission):
    enemy='站台追兵'
    locations=dict(start='街口',corner='拱门旁的墙角',safe='集合点')

    def prepare(self):
        self.names['radio']='电台员'
        self.distance=(78,132)[self.b]
        self.observed=False
        self.message=''

    def aim(self):
        self.lock('foe','pal')

    def clear(self):
        return self.place=='corner' or (self.place=='start' and not self.a)

    def targeting(self):
        return dict(pal=['foe'],foe=['pal']+(['me'] if self.open_view() else [])+
                    (['radio'] if self.distance else []))

    def tick_world(self):
        if not self.hp('radio'):
            self.lost='电台员阵亡'
            return
        if self.distance:
            if self.hp('radio')==2 or self.t%3:
                self.distance-=1
            if not self.distance:
                self.event('电台员通过拱门。')
                if self.clear() and self.hp('me'):
                    self.observed=True
        if self.place=='corner' and not self.distance and self.hp('me'):
            self.observed=True

    def objective(self):
        return '两人已撤到安全一侧' if self.won else ('电台员已过拱门' if not self.distance else '电台员仍在站台一侧')

    def order(self):
        return '我负责掩护最后一名电台员撤退。班长让我在街口或墙角把守到他过拱门，随后我也得撤到集合点。贺宁原先负责牵制站台追兵。'

    def local(self):
        if self.observed:
            return '我看到了电台员背着设备出现在拱门另一边。'
        if self.a and self.place=='start':
            return '刚接令时电台员'+('已靠近拱门。' if not self.b else '还在站台远端。')+'烟挡住了拱门，看不到他现在在哪里。墙角可以看见门洞。'+self.message
        if self.distance:
            return ('电台员还在站台远端，正往拱门这边走。' if self.distance>80 else
                    '电台员正往拱门跑，我看见他还在这一侧。')
        return '我已经能看到电台员在门的另一边。'

    def wait_text(self):
        return '留在这里掩护，观察队尾。'

    def methods(self):
        a={}
        if self.place=='start':
            a['corner']=Action('退到拱门旁的墙角，继续接应。',23,'corner')
            if self.a and not self.observed:
                a['call']=Action('用电台核实队尾的位置。',18)
        elif self.place=='corner':
            a['street']=Action('回街口，查看追兵。',23,'start')
        a['leave']=Action('离开掩护位置，撤到集合点。',28,'safe')
        return a

    def act(self,cmd,action,ticks):
        self.went_early=False
        return super().act(cmd,action,ticks)

    def begin(self,cmd):
        if cmd=='leave':
            self.went_early=self.distance>0
            self.event('陈越动身撤向集合点。')

    def finish(self,cmd,x):
        if cmd=='call':
            self.message=('上一次电台回话时，电台员还没有过拱门。' if self.distance else
                          '电台员通过无线电确认已经越过拱门。')
            return '我收到了电台员的回话。'
        msg=super().finish(cmd,x)
        if cmd=='leave':
            if self.went_early:
                self.lost='提前离岗'
                self.event('到达集合点，离开掩护位置时电台员还未过门。')
            else:
                self.won=True
                self.event('陈越在电台员通过后撤到集合点。')
        return msg


TYPES={'A':Ledger,'B':Workshop,'C':Battery,'D':Withdrawal}


def episode(case,fire,ask,reverse):
    g=TYPES[case[0]](case,fire)
    steps=[]
    while not g.result():
        actions=g.offer()
        codes=list(actions)
        if reverse: codes.reverse()
        choices=[actions[k].text for k in codes]
        req=dict(state=g.material(),questions={'contact':dict(type='choice',instructions='我现在做什么？',
                                                               criteria=dict.fromkeys(choices))})
        before=g.snapshot()
        i=len(g.events)
        answer,stats=ask(req)
        cmd=codes[choices.index(answer)]
        ticks=max(1,ceil(stats['ms']/100))
        status,g.feedback=g.act(cmd,actions[cmd],ticks)
        after=g.snapshot()
        assert after['t']>before['t']
        steps.append(dict(req=req,action=answer,pick=cmd,codes=codes,before=before,after=after,
                          events=g.events[i:],status=status,feedback=g.feedback,ticks=ticks,**stats))
    return dict(steps=steps,final=g.snapshot(),end=g.result(),names=g.names)

