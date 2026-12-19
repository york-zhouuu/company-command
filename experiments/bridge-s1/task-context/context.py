"""Four lines of personal task memory. No menu, world, verdict or variant in this interface."""
from dataclasses import dataclass

@dataclass(frozen=True)
class Personal:
    opening: bool
    previous: str
    feedback: str
    moving: str
    order: str
    focus: str
    seen: tuple
    partner_down: bool
    partner_side: str
    post: str
    passed: bool
    radio: tuple
    hurt: bool

def disclose(c, p):
    # Keep only the role's own position, information already available in
    # the original card builder and the result of the last personal attempt.
    position=''
    if c=='E':
        position='起点' if p['x']==6 else '西头' if p['x']<=2 else '桥上'
    if c=='D':
        position='北路' if p['x']<0 else '南路' if p['x']>0 else '路口'
    visible={i:name for i,name,*_ in p['seen']}
    return Personal(not p['turn'],p['last'].partition('.')[0],p['change'],position,
                    p['order'] if c=='D' else '',visible.get(p['aim'],''),
                    tuple(visible.values()),p['down'],p['cover'] if c=='G' else '',
                    p['post'] if c=='H' else '',p['passed'] if c=='H' else False,
                    tuple(p['reported']) if c=='F' else (),p['own']==1)

PURPOSE={
    'A':'我负责北桥的桥头，不能让人从对岸闯过来。',
    'B':'我和江澈原先分守南桥两侧，我负责右侧。',
    'C':'我在北桥拦截过桥的敌人。',
    'E':'我要从东边过南桥，穿过西面的防线。',
    'F':'我在北桥值守，可以向连长报告亲眼看见的敌情。',
    'G':'仓库有两扇门，都在我们的守备范围里。',
    'H':'我在队尾接应电台员，之后还要和队伍会合。'
}
# These constraints are invariant across the entire scene. No runtime
# condition is marked satisfied. No direction is selected for the soldier.
LIMITS={
    'A':'转移视线后得重新辨认目标，能否开火还受射程限制。',
    'B':'低头时看不到桥面，抬起头后得重新确认两侧情况。',
    'C':'原来的瞄准只对原来那个人有效，换人需要时间。',
    'D':'停下还击和赶路不能同时进行。赶路时得能迈步，也得认清方向。',
    'E':'走动时没法还击。停下后能否再走，取决于腿脚和眼前的路况。',
    'F':'短报要靠电台传出去。能否发出和连长是否收到是两件事。',
    'G':'同一时间我只能盯住一边。换边得重新找人。',
    'H':'接应约定以队尾越过街口为界。看不见人时，无法仅凭这一点确认他的位置。'
}

def task_lines(c,m):
    assert c in LIMITS and len(c)==1
    a=m.previous
    task=PURPOSE.get(c)
    if c in 'ABC':
        if m.opening:
            progress={'A':'我在桥头，刚发现的三人还在射程外。',
                      'B':'我在右边瞄着一人，江澈正在守左边。',
                      'C':'我原先对着桥边，瞄准还没完成。'}[c]
        else:
            progress='我仍守在桥头。'
            if m.focus:
                progress+='我手里的枪还对着'+m.focus+'。'
            elif not m.seen:
                progress+='我眼前暂时没有站着的敌人。'
            else:
                progress+='我现在没有瞄住特定的人。'
            if m.partner_down:
                progress+='身旁的同伴已经倒下。'
        pause={'track':'我把视线放在了前面那几个人身上。',
               'scan':'刚才我在往远处辨认人影。',
               'hold':'刚才我停火观察桥面的动静。',
               'check':'刚才我低头看了看身旁的同伴。',
               'fire':'刚才我在瞄准，还没来得及开这一枪。' if '还没打出' in m.feedback else '刚才我开过枪，守桥没有中断。'}.get(a,'目前还在原岗位上。')
    elif c=='D':
        task='我接到的增援任务是去'+('南桥。' if m.order=='south' else '北桥。南桥的命令已经撤销。')
        progress=('我还在去南桥的路上。' if m.opening else
                  {'路口':'我仍在当初遇敌的地方，没到北桥。','北路':'我已经在往北走，还没到桥头。','南路':'我还在先前往南经过的这段路上，没到北桥。'}[m.moving])
        pause={'fire':'为了还击，我在途中停了下来。','scan':'我停下来辨认路况。',
               'hold':'我留在原地看路，脚下没移动。','south':'我往南走的途中收到了改令。',
               'north':'这一段我在赶路。'}.get(a,'途中有人朝我开火，我还在赶路。')
    elif c=='E':
        progress={'起点':'我还在同伴倒下的这一段桥面上。','桥上':'我已经往西走了一段，还没过线。','西头':'我到了桥的西头，还没过线。'}[m.moving]
        pause={'advance':'这一段我在走，没有停下来还击。','check':'我停下查看倒下的同伴。',
               'fire':'我停下脚步还击，没往西走。','hold':'刚才我在原地看路，没有挪动。'}.get(a,'前面的同伴刚倒下，桥头有枪声。')
    elif c=='F':
        labels={'down':'左边有人倒下','l':'左边有人开火','m':'中央有人前进'}
        progress=('电台显示我发过关于'+'、'.join(labels[i] for i in m.radio)+'的短报，我没有收报回执。'
                  if m.radio else '这次接敌还没有短报发出去。')
        pause=('上一次发送失败，守桥仍在继续。' if '没发出去' in m.feedback else
               '上一次我没有发报，仍在守桥。' if a=='skip' else '发短报不占用我守桥的动作。')
    elif c=='G':
        progress=('守门同伴在我身边倒下了。' if m.partner_down else
                  '上次看清时，同伴朝着'+('左门。' if m.partner_side=='l' else '右门。') if m.partner_side else
                  '我还没看清同伴守哪扇门。')
        pause={'watch':'刚才我看的是同伴，没对门外开火。','hold':'我在观察两个门口。',
               'fire':'刚才我把注意力放在了一扇门上。'}.get(a,'同伴正在换位置。')
    elif c=='H':
        progress=('我在街口。' if m.post=='street' else '我在巷口。')
        progress+=('我已看见背电台的人经过街口。' if m.passed else '我还没有看到背电台的人通过。')
        pause={'fire':'刚才我转身还击，没盯着队尾。','mouth':'我换了接应位置，仍看着街口。',
               'watch':'我留在接应位置观察街口。'}.get(a,'队尾有人摔倒，刚又站了起来。')
    if m.hurt:
        pause+='我身上有伤，动作慢了。'
    return (task,progress,pause,LIMITS[c])

LABELS=('当前任务','任务进度','中断原因','恢复条件')
def addition(c,p):
    parts=task_lines(c,disclose(c,p))
    return '\n'.join('【'+title+'】'+v for title,v in zip(LABELS,parts,strict=True))
