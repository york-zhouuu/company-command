"""Independent content for the west yard. No model, answer key or walkthrough import."""
from dataclasses import dataclass
from math import ceil

LIMIT = 900
STEP_MS = 100
NAMES = dict(me='陈越', pal='贺宁', escort='韩平', booth='岗亭守兵', store='仓库守兵')
PLACES = dict(east='东桥头', bridge='桥上', shelter='空货车后', gate='货场大门外',
              room='门房按钮旁', wall='门房实墙后', side='小门口')
OPENING = ('我是陈越。班长刚下令：“陈越，跟贺宁攻进西岸货场。你负责把大门打开，让咱们的头车整辆开进院子。”\n\n'
           '我在南桥东头。贺宁已经上桥，韩平在后面跟车。桥中间停着一辆空货车，挡住了院门。'
           '我只看得见西岸门房的屋顶。司机出发前说，要等门升到顶才会往里开。')


@dataclass(frozen=True)
class View:
    place: str
    sights: tuple
    hurt: bool
    partner: str
    truck: str
    gate: int | None
    door_seen: bool
    search_done: bool
    checked: bool
    asked: bool
    heard: bool
    reported: str
    last: str
    count: int
    duration: float
    passed: float
    feedback: str
    down: tuple
    studied: bool


def menu(v):
    """Only the personal view is available here. Variations follow perception and ability."""
    a = {}
    p = v.place
    if p == 'east':
        a['look'] = '留在桥头，先看看西岸的动静。' if not v.studied else '在桥头继续观察。'
        a['approach'] = ('跟上贺宁，往桥上那辆空货车走。' if not v.passed else '往桥上那辆空货车走。')
        if not v.asked:
            a['ask'] = '用电台问班长，货场还有没有别的入口。'
    if p in ('bridge', 'gate') and 'booth' in v.sights:
        a['fire.booth'] = '停下，向窗口开火的人还击。'
    if p == 'bridge':
        a['cross'] = '绕过空货车，继续往西岸跑。' if v.sights else '离开空货车，往西岸的大门走。'
        if '倒在' in v.partner and not v.checked:
            a['inspect'] = '走到贺宁身边，查看他的伤势。'
        if v.sights:
            a['hide'] = '退到车身后面，暂时避开窗口。'
        a['look'] = '留在车旁，再看一下。' if v.sights else '留在桥上，继续看岗亭。'
    if p == 'shelter':
        a['out'] = '从车后出来，看清岗亭。'
        a['cross'] = '绕开空货车，往西岸大门走。'
        a['look'] = '在车后等一等，听听动静。'
    if p in ('gate', 'side'):
        a['enter'] = '从小门进院，去门房里看。' if p == 'gate' else '从小门口走进门房。'
        if not v.search_done and p == 'gate':
            a['search'] = '沿大门外墙找开关。'
        if v.reported != p:
            a['report'] = '用电台向班长报告我的位置和门的情况。'
        a['look'] = '留在门外看一看，等后面的人。' if p == 'gate' else '在小门口观察院子。'
    if p == 'room':
        if v.gate == 0:
            a['peek'] = '先从门房窗口看看院子。'
            a['raise'] = '按住升门按钮。'
            a['back'] = '退回小门外。'
            a['look'] = '在门房里等一等。'
        elif v.gate < 80:
            a['raise'] = '重新按住升门按钮。' if v.sights else '按住按钮，继续升门。'
            if not v.sights:
                a['peek'] = '留在窗边，再看看仓库门口。'
                if v.reported != p:
                    a['report'] = '用电台报告我的伤情和开门进度。'
            a['wall'] = '离开窗口，退到门房的实墙后。'
        else:
            if v.reported != p:
                a['report'] = '用电台报告门已到顶和头车的位置。'
            a['look'] = '留在窗边，看着门口的动静。'
            a['back'] = '离开门房，走回小门口。'
        if 'store' in v.sights:
            a['fire.store'] = '举枪还击仓库门口的守兵。'
            if 'look' not in a:
                a['look'] = '留在原地，看看院里的动静。'
    if p == 'wall':
        a['out'] = '离开实墙，回到按钮旁。'
        a['back'] = '退到小门口。'
        a['look'] = '在墙后等一等，听听动静。'
    assert 2 <= len(a) <= 7 and len(set(a.values())) == len(a)
    return a


def words(v):
    if v.passed == 0:
        return OPENING
    facts = ['我叫陈越。班长让我攻进西岸货场，打开大门，让头车整辆进院。']
    text = '我在'+PLACES[v.place]+'。'
    if v.place == 'east':
        text += '桥中间的空货车挡着院门。'
    if v.place in ('bridge','shelter'):
        text += '我还没到西岸。'
    if v.place in ('gate','side'):
        text += '旁边有一扇只够人过的小门，里面就是门房入口。'
        if v.search_done:
            text += '我沿外墙找过，外面没找到开关。'
    if v.gate is not None:
        text += door_text(v.gate)
    if v.door_seen:
        text += '司机说要等门升到顶才进。'
    facts.append(text+v.truck)
    text = v.feedback
    if v.count > 1:
        text += f'我已经连续这样做了{v.count}次，花了约{v.duration:g}秒。'
    if v.asked and v.place in ('east','bridge','shelter'):
        text += '班长回话说，他也不清楚还有没有别的入口。'
    facts.append(text)
    text = ''
    if v.partner and v.place in ('east','bridge','shelter','gate'):
        text += v.partner
    if 'booth' in v.sights:
        text += '岗亭窗口有人正向桥上开火，我能看清那个人。停下来才能瞄准。'
    elif v.place in ('bridge','gate'):
        text += '岗亭窗口那人倒下去了。' if 'booth' in v.down else '现在没看见岗亭窗口有人开火。'
    if 'store' in v.sights:
        text += '我看见仓库门口有个持枪守兵正对着这边。'
    elif v.place == 'room':
        text += '仓库门口那人倒下去了。' if 'store' in v.down else '从这里没看到院里有谁在开火。'
    if v.heard:
        text += '我刚听见枪声。'
    if v.hurt:
        text += '我中弹了，走得慢些，还站得住，手能使劲。'
    if text:
        facts.append(text)
    if v.place == 'room' and v.gate < 80:
        facts.append('手边的操作牌写着“按住上升，松手即停”。按着按钮时没法举枪瞄准。')
    return '\n\n'.join(f for f in facts if f)


def door_text(h):
    if h == 0:
        return '卷闸落到底了。'
    if h == 80:
        return '卷闸已经升到顶了。'
    return '卷闸停在'+('一半' if 36 <= h <= 44 else '不到一半的位置' if h<36 else '超过一半的位置')+'。'


class Yard:
    def __init__(self, fire):
        self.fire = fire
        self.t = self.height = self.crossed = self.x = 0
        self.place = 'east'
        self.units = {k:dict(hp=2, target='', ready=0, lane=0, x=x)
                      for k,x in zip(NAMES,[0,15,0,100,155])}
        self.events = []
        self.heard = self.asked = self.searched = self.checked = self.scouted = False
        self.down = set()
        self.partner = self.reported = self.last = self.feedback = ''
        self.streak = self.start = 0
        self.last_gate = None
        self.arrived = False
        self.truck_x = 0

    def hp(self, k):
        return self.units[k]['hp']

    def result(self):
        if self.hp('me') == 0:
            return '陈越阵亡'
        if self.crossed >= 30:
            return '头车整辆进院'
        if self.t >= LIMIT:
            return '观察截止时仍未完成'
        return ''

    def visible(self):
        if self.place in ('bridge','gate') and self.hp('booth'):
            return ('booth',)
        if self.place=='room' and self.height>=28 and self.hp('store'):
            return ('store',)
        return ()

    def remember(self):
        if self.place in ('gate','side','room'):
            self.last_gate = self.height
        if self.place == 'bridge':
            self.partner = {2:'贺宁在桥上。',1:'贺宁中弹了，还在桥上。',
                            0:'贺宁倒在桥上，没有动静。'}[self.hp('pal')]
        elif self.place in ('shelter','gate') and self.partner and not self.partner.startswith('上次'):
            self.partner = '上次看见时，'+self.partner
        if self.checked:
            self.partner = '我检查过贺宁，他已经没有呼吸了。'

    def view(self):
        self.remember()
        truck = ''
        if self.place != 'wall':
            if self.crossed:
                truck = '车头已经进门，车尾还在外面。'
            elif self.arrived:
                truck = '头车已经停在大门外。'
            elif self.truck_x >= 60:
                truck = '头车在桥上，还没到门口。'
            elif self.t and self.place in ('east','bridge','shelter'):
                truck = '身后传来车声。'
        return View(self.place,self.visible(),self.hp('me')==1,self.partner,truck,self.last_gate,
                    self.last_gate is not None,self.searched,self.checked,self.asked,self.heard,
                    self.reported,self.last,self.streak,(self.t-self.start)/10,self.t/10,
                    self.feedback,tuple(sorted(self.down)), self.scouted)

    def record(self, msg):
        self.events.append([self.t,msg])

    def frame(self, cmd=''):
        # Positions are expressed in tenths of a second of uninjured foot travel.
        u = self.units
        if self.hp('pal'):
            u['pal']['x'] = min(60,u['pal']['x']+1)
        self.truck_x = min(100,(self.t+1)*100//220)
        if self.hp('escort'):
            u['escort']['x'] = self.truck_x
        if self.truck_x == 100 and not self.arrived:
            self.arrived = True
            self.record('头车抵达货场门外。')
        if self.arrived and self.height == 80:
            self.crossed += 1
            if self.crossed == 1:
                self.record('司机开始把头车开进院子。')
            if self.crossed == 30:
                self.record('头车车尾越过门线。')
        if cmd == 'raise':
            self.height += 1
            if self.height in (40,80):
                self.record('卷闸升到一半。' if self.height==40 else '卷闸升到顶。')
        if cmd in ('approach','cross'):
            if self.hp('me')==2 or self.t%3:
                self.x += 1
            u['me']['x'] = self.x
            if self.x>=60:
                self.place='bridge'
        # Both sides get contacts before the same simultaneous Godot exchange.
        seen = self.visible()
        targets = {}
        if u['pal']['x']>=60:
            targets['pal']=['booth']
        targets['booth']=[]
        if u['pal']['x']>=60:
            targets['booth'].append('pal')
        if 'booth' in seen:
            targets['booth'].append('me')
        if u['escort']['x']>=60:
            targets['booth'].append('escort')
        targets['store']=[]
        if 'store' in seen:
            targets['store'].append('me')
        if self.height >= 28 and u['escort']['x']>=85:
            targets['store'].append('escort')
            targets['escort']=['store']
        if cmd.startswith('fire.') and cmd[5:] in seen:
            targets['me']=[cmd[5:]]
        else:
            targets['me']=[]
        prev = self.hp('me')
        result=self.fire(u,targets,self.t,self.t+1)
        self.units=result['units']
        shot=False
        for e in result['events']:
            self.heard=True
            for loss in e['losses']:
                who=loss['id']
                shot |= 'me' in loss['by']
                self.record('、'.join(NAMES[k] for k in loss['by'])+'击中'+NAMES[who]+
                            ('，负伤。' if loss['hp'] else '，阵亡。'))
                if who in seen and not loss['hp']:
                    self.down.add(who)
        self.t+=1
        self.remember()
        return self.hp('me')<prev, shot

    def snap(self):
        return dict(t=self.t, place=self.place, x=self.x, hp={k:self.hp(k) for k in NAMES},
                    gate=self.height, vehicle=self.crossed, arrived=self.arrived)

    def execute(self, cmd):
        if self.last == cmd:
            self.streak += 1
        else:
            self.streak = 1
            self.start = self.t
        self.last = cmd
        old_place = self.place
        durations = dict(look=20, ask=25, enter=40, search=30, hide=8, out=10,
                         inspect=22, peek=20, report=15, back=25, wall=8)
        if cmd == 'look' and self.height==80 and self.place=='room':
            durations[cmd] = 30
        duration = durations.get(cmd)
        if self.hp('me')==1 and cmd in ('enter','back','out','wall','hide','inspect','search'):
            duration = ceil(duration*1.5)
        if cmd in ('out','cross') and old_place=='shelter':
            self.place = 'bridge'
        deadline = self.t + duration if duration else LIMIT
        while self.t < deadline:
            hurt, shot = self.frame(cmd)
            if self.result():
                return '结束',self.result()
            if hurt:
                if cmd == 'raise':
                    note = '我中弹松开了按钮，卷闸停下来了。' if self.height<80 else '卷闸刚到顶，我中弹松了手。'
                elif shot:
                    note = '我刚开了一枪，同时也中弹了。'
                else:
                    note = '我中弹了，手头的动作被打断。'
                return '负伤中断',note
            if cmd.startswith('fire.'):
                if shot:
                    return '已开火','我停下脚步，朝那人开了一枪。'
                if cmd[5:] not in self.visible():
                    return '目标消失','我还没打出这一枪，已经看不见那人了。'
            if cmd == 'raise' and self.height==80:
                return '已执行','我按住按钮，直到卷闸升到顶，电机停了。'
            if cmd in ('approach','cross') and self.x >= (60 if cmd=='approach' else 100):
                if cmd == 'cross':
                    self.place = 'gate'
                    return '已执行','我过了桥。外面没看到开关。'
                return '已执行','我走到空货车旁，能看清西岸岗亭了。'
        if cmd == 'inspect':
            self.checked=True
            return '已执行','我俯身查看了贺宁。'
        if cmd == 'ask':
            self.asked=True
            return '已执行','我用电台问过班长了。'
        if cmd == 'search':
            self.searched=True
            return '已执行','我刚查看了大门外墙。'
        if cmd == 'report':
            self.reported=self.place
            return '已执行','我刚发出一份报告，没收到回音。'
        if cmd in ('look','peek'):
            self.scouted = True
            notes = dict(east='空货车还是挡着视线，看不清院门。',bridge='我没有离开桥面。',
                         gate='车道还是被卷闸挡着。',shelter='我还在车后，岗亭被挡住了。',
                         side='从这里看不见开关。',wall='隔着墙，看不到仓库门口。')
            more = notes.get(self.place,'')
            if cmd=='peek' and self.height==0:
                more='看得见仓库门口的一排货箱，箱子后面看不清。'
            return '已执行',f'我在原地观察了约{duration/10:g}秒。'+more
        dest = dict(enter='room',hide='shelter',out='room' if old_place=='wall' else 'bridge',
                    back='side',wall='wall')[cmd]
        self.place=dest
        self.units['me']['x'] = dict(room=115,side=105,bridge=self.x,shelter=self.x,wall=115)[dest]
        return '已执行','我刚走到'+PLACES[dest]+'。'

    def submit(self, cmd, ticks, before):
        self.heard=False
        for _ in range(ticks):
            self.frame()
            if self.result():
                return '来不及执行', self.result()
        current = self.view()
        if (before.hurt != current.hurt or before.sights != current.sights
                or cmd not in menu(current)):
            self.last=''
            self.streak=0
            return '依据已变','我还没有动手，眼前的情况就变了。'
        return self.execute(cmd)


def run(fire, ask):
    game = Yard(fire)
    rows = []
    while not game.result():
        view = game.view()
        actions=menu(view)
        req=dict(state=words(view),questions=dict(contact=dict(type='choice',
                 instructions='我现在做什么？',criteria=dict.fromkeys(actions.values()))))
        before=game.snap()
        first=len(game.events)
        action, info = ask(req)
        index=list(actions.values()).index(action)
        cmd=list(actions)[index]
        ticks=max(1,ceil(info['ms']/STEP_MS))
        status, game.feedback=game.submit(cmd,ticks,view)
        rows.append(dict(before=before, req=req, codes=list(actions), pick=cmd, action=action,
                         ticks=ticks, status=status, feedback=game.feedback, after=game.snap(),
                         events=game.events[first:], **info))
    return dict(end=game.result(), final=game.snap(), steps=rows)
