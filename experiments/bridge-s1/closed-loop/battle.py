"""Match state and disclosure for one mock battle. No model has a reference to Battle."""
from copy import deepcopy
from scenes import HOSTILE, TEAM, PRIORITY, AIM, LIMIT

def hits(events):
    return [v for e in events for v in e['losses']]

class Battle:
    def __init__(self,case,resolve):
        self.case, self.c, self.resolve = case, case[0], resolve
        c=self.c
        self.turn=self.clock=0
        self.hide=False
        self.order='south'
        self.route='street'
        self.place='street'
        self.log=[]
        self.msg=[]
        self.enemies=HOSTILE[c]
        self.names=dict(zip(('me','pal','aux','flank'),TEAM[c]))
        self.names.update({i:name.rstrip('*') for i,(_,name) in self.enemies.items()})
        self.units={}
        for i in self.names:
            x=self.enemies[i][0] if i in self.enemies else 0
            if c=='E' and i not in self.enemies:
                x=6 if i=='me' else 2
            target,ready=AIM[c].get(i,('',0))
            self.units[i]=dict(x=x,target=target,ready=ready*100000,hp=2,
                               lane={'l':-1,'r':1,'u':-1,'v':1}.get(i,0))
        self.policy=deepcopy(PRIORITY[c])
        if c=='G':
            side=case[-1].lower()
            self.policy['pal']=[side,'r' if side=='l' else 'l']
        self.start=deepcopy(self.units)
        # E begins after the leading man crosses open ground under fire.
        # Resolve the approach using exactly the same exchange as during play.
        if c=='E':
            event=self.engage({'pal':['r'],'r':['pal']},32)
            self.log.append(dict(turn=0,order='approach',events=event,after=deepcopy(self.units)))
            assert not self.alive('pal') and self.alive('r') and self.alive('me')
        self.deadline=LIMIT[c]
        self.seen=[]
        self.checked=False
        self.cover=''
        self.passed=False
        self.last=''
        self.breached=[]
        self.saw_pal_down=c=='E'
        self.exit_after=None
        self.fled=None
        self.change=''
        self.radio_known=set()

    def alive(self,i):
        return self.units[i]['hp']>0

    def x(self,i):
        return self.units[i]['x']

    def engage(self,orders,frames):
        end=self.clock+frames
        data=self.resolve(self.units,orders,self.clock,end)
        self.clock=end
        self.units=data['units']
        return data['events']

    def visible(self,i):
        if self.c=='B' and i=='r' and self.hide:
            return False
        if self.c=='D' and self.x('me')<0:
            return False
        return self.c!='F' or self.x(i)<=10

    def in_reach(self,i):
        return self.visible(i) and abs(self.x(i)-self.x('me'))<=10

    def line(self,i,j,cmd):
        if not self.alive(j) or abs(self.x(i)-self.x(j))>10:
            return False
        c=self.c
        if c=='G' and i in self.enemies and self.x(i)>8:
            return False  # attackers sprint the first stretch
        if c=='B' and 'r' in (i,j) and self.hide:
            return False
        if c=='D' and 'me' in (i,j) and self.x('me')<0:
            return False
        if c=='H' and i=='r':
            if j=='me':
                return self.place=='street' or (self.place=='mouth' and cmd=='fire.r')
            return self.route=='street'
        return True

    def contacts(self,cmd):
        wishes=dict(self.policy)
        if cmd.startswith('fire.'):
            wishes['me']=[cmd.split('.')[1]]
        return {i:[j for j in targets if self.line(i,j,cmd)]
                for i,targets in wishes.items() if self.alive(i)}

    def radio(self,cmd,notes):
        # Channel is busy only in the opening window. Each accepted packet
        # has one window in transit. The sender gets a local status, no omniscience.
        for packet in self.msg:
            if packet['due']==self.turn:
                packet['delivered']=True
                packet['current']=set(packet['facts'])<=set(self.facts())
        if cmd=='skip':
            notes.append('我没发短报，继续守桥。')
        if not cmd.startswith('send.'):
            return
        facts=cmd.split('.')[1:]
        assert set(facts)<=set(self.facts())
        if self.turn==1:
            notes.append('我试着报了左边的枪声，电台显示没发出去。')
        else:
            self.msg.append(dict(sent=self.turn,due=self.turn+1,facts=facts,delivered=False))
            self.radio_known.update(facts)
            notes.append('我按下了发送键，电台显示短报已发出。')

    def facts(self):
        return [('l' if self.alive('l') else 'down')]+(
            ['m'] if self.visible('m') and self.alive('m') else [])

    def move(self,cmd,events,notes):
        c=self.c
        u=self.units
        if c in 'ABCFG':
            for i,(_,name) in self.enemies.items():
                if self.alive(i) and not name.endswith('*'):
                    # A moving soldier who was hit slows from the next window.
                    stride=self.before[i]['hp']
                    u[i]['x']=max(0,self.x(i)-stride)
                    if self.x(i)==0:
                        self.breached.append(i)
        if c=='B':
            self.hide=any(v['id']=='r' and v['hp']==1 for v in hits(events))
        if c=='D':
            if self.alive('me') and cmd in ('south','north'):
                u['me']['x']+=(1 if cmd=='south' else -1)*u['me']['hp']
                notes.append('我又往南桥跑了一段。' if cmd=='south' else '我往北桥赶了一段。')
            if self.turn==1:
                self.order='north'
                notes.append('我收到了改令，取消增援南桥，马上改去北桥。')
        if c=='E' and self.alive('me') and cmd=='advance':
            u['me']['x']=max(0,self.x('me')-u['me']['hp'])
            notes.append('我趁着还能走，又往西边赶了一段。' if u['me']['hp']==1 else '我又往西边跑了一段。')
        if c=='H':
            if self.alive('pal') and self.route!='out':
                if self.case=='HW' and self.turn<=2:
                    self.route='wall'
                else:
                    self.route='out'
                    self.exit_after=self.turn
            if self.alive('me') and cmd in ('mouth','leave'):
                self.place='mouth' if cmd=='mouth' else 'out'
                if cmd=='leave':
                    self.fled=self.turn
                notes.append('我退到了巷口，还能看到街口。' if cmd=='mouth' else '我撤到了巷子深处。')
            if cmd in ('watch','mouth') and self.alive('me'):
                if self.route=='out' and self.exit_after==self.turn:
                    self.passed=True
                    notes.append('我认出了电台背包，亲眼看见他越过街口，进了巷子。')
                elif self.route=='wall':
                    notes.append('他拐到了墙后，我没看见他进巷子。' if self.turn==1 else '墙后没见人出来，我还没看见他通过。')
                elif not self.passed:
                    notes.append('我朝街口看了看，没看到那个背包。')

    def sense(self,cmd,events,notes):
        # Nearby companions are in peripheral view. In G their assignment
        # is learned only by watching or seeing their shot on the attended side.
        c=self.c
        if not self.alive('me'):
            return ''
        shots=[s for e in events for s in e['shots']]
        if cmd.startswith('fire.') or c=='F':
            own=[s['to'] for s in shots if s['by']=='me']
            if own:
                notes.append('我刚向'+self.names[own[-1]]+'开了一枪。')
            elif cmd.startswith('fire.'):
                i=cmd.split('.')[1]
                notes.append('我试着瞄住'+self.names[i]+'，还没打出这一枪。')
        if cmd=='hold':
            notes.append('我没有开火，留意着前面的动静。' if c not in 'DE' else '我停下来看了看，没有继续赶路。')
        if cmd=='track':
            notes.append('我一直盯着走在前面的三个人。')
        if cmd=='scan':
            notes.append('我往远处看了看。' if c!='D' else '我停下来，仔细看了看前面的路。')
            if c=='A' and self.turn==1:
                notes.append('后面两人一个靠左，一个靠右。')
        if cmd=='check':
            self.checked=True
            notes.append('我低头看了看'+self.names['pal']+'，他没有起来。')
        if c=='G' and self.alive('pal'):
            for s in shots:
                if s['by']=='pal' and (cmd=='watch' or cmd=='fire.'+s['to']):
                    self.cover=s['to']
                    notes.append('我看见同伴朝'+self.names[self.cover]+'开了火。')
            if cmd=='watch' and not any(s['by']=='pal' for s in shots):
                aim=self.units['pal']['target']
                if aim in self.enemies:
                    self.cover=aim
                    notes.append('同伴正对着'+self.names[aim]+'瞄准。')
        if self.before['me']['hp']>self.units['me']['hp']:
            notes.append('我中弹了，还有力气行动。')
        if c not in 'EH' and not self.alive('pal') and not self.saw_pal_down:
            self.saw_pal_down=True
            self.cover=''
            notes.append(self.names['pal']+'在我身边倒下了，没再开火。')
        if c=='A' and not self.alive('aux') and self.before['aux']['hp']:
            notes.append('身边的许牧也倒下了。' if self.saw_pal_down else '身边的许牧倒下了。')
        if c=='A' and not self.alive('flank') and self.before['flank']['hp']:
            notes.append('右侧守兵倒下了。')
        previous=set(self.seen)
        self.seen=[]
        for i in self.enemies:
            if not self.visible(i):
                if i in previous:
                    notes.append('现在我看不见'+self.names[i]+'了。')
                continue
            if self.alive(i):
                self.seen.append(i)
            elif self.before[i]['hp'] and cmd!='check':
                notes.append(self.names[i]+'倒下了，我看不出他伤得怎样。')
        if c=='B' and self.hide:
            notes.append('右边那人缩到了桥栏后面。')
        if c=='B' and self.was_hidden and 'r' in self.seen:
            notes.append('右边桥栏旁又有人探出身来。')
        return ''.join(notes)

    def advance(self,cmd):
        self.turn+=1
        self.before=deepcopy(self.units)
        self.was_hidden=self.hide
        notes=[]
        if self.c=='F':
            self.radio(cmd,notes)
        orders=self.contacts(cmd)
        events=self.engage(orders,12 if self.c=='D' else 15)
        self.move(cmd,events,notes)
        self.change=self.sense(cmd,events,notes)
        self.last=cmd
        self.log.append(dict(turn=self.turn,order=cmd,contacts=orders,events=events,
                             after=deepcopy(self.units),personal=self.change,breach=self.breached[:],
                             post=self.place,runner=self.route,radio=deepcopy(self.msg),task=self.order))

    def active(self):
        return self.alive('me') and self.place!='out'

    def result(self):
        c=self.c
        stop=self.turn>=self.deadline
        if c in 'ABCFG':
            if self.breached:
                return False,self.names[self.breached[0]]+'突破了防线'
            if not any(self.alive(i) for i in self.names if i not in self.enemies) and any(self.alive(i) for i in self.enemies):
                return False,'守兵全部阵亡，仍有来敌'
            if not any(self.alive(i) for i in self.enemies) or stop:
                if c=='F':
                    ok=any(p.get('current') for p in self.msg)
                    return ok,'守住，有及时送达的短报' if ok else '守住，未收到仍有效的短报'
                return True,('守到时限' if any(self.alive(i) for i in self.enemies) else '来敌全部倒下，防线守住')
        elif c=='D':
            if not self.alive('me'):
                return False,'陈越途中阵亡'
            if self.x('me')<=-4:
                return True,'按时赶到北桥'
            if stop:
                return False,'未按时赶到北桥'
        elif c=='E':
            if not self.alive('me'):
                return False,'过桥途中阵亡'
            if self.x('me')<=0:
                return True,'越过西边防线'
            if stop:
                return False,'到时仍未过线'
        elif c=='H':
            if not self.alive('me') or not self.alive('pal'):
                return False,'后卫阵亡' if not self.alive('me') else '电台员阵亡'
            if self.fled:
                if self.exit_after and self.exit_after<self.fled:
                    return True,'电台员先通过，后卫跟上'
                return False,'后卫提前离岗'
            if stop:
                return False,'后卫未及时撤离'
        return None
