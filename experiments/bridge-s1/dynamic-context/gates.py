"""Select a subset of previously frozen lines using personal evidence only."""
from dataclasses import dataclass
from context import disclose, task_lines, LABELS

# A role has a current activity and a conditional reminder that applies
# to a particular activity. No target, option, outcome or pass flag here.
PROFILE = {
    'A':('guard','look'), 'B':('guard','inspect'), 'C':('guard','aim'),
    'D':('travel','route'), 'E':('travel','route'), 'F':('radio','link'),
    'G':('gate','attention'), 'H':('escort','sight')
}

@dataclass(frozen=True)
class Evidence:
    activity: str
    reminder: str
    prior: str
    had_aim: bool
    pending_shot: bool
    order_changed: bool
    send_failed: bool
    sent: bool

def gate(e):
    """Return review-only explanations. Each extra line has its own gate."""
    a=e.prior
    reason=condition=''
    if e.activity=='travel':
        if a in ('fire','scan','check','hold'):
            reason='行军中停步'
            condition='停步期间存在行进限制'
        elif e.order_changed:
            reason='原行进任务被改令打断'
    elif e.activity=='guard':
        if a in ('scan','check'):
            reason='视线离开原观察范围'
        elif a=='hold' and e.had_aim:
            reason='从瞄准转为停火观察'
        elif e.pending_shot:
            reason='射击尝试尚未打出'
        if e.reminder=='look' and a=='scan':
            condition='观察方向改变'
        elif e.reminder=='inspect' and a=='check':
            condition='低头查看使视线中断'
        elif e.reminder=='aim' and (e.pending_shot or (a=='hold' and e.had_aim)):
            condition='上次瞄准仍未打出或已放下'
    elif e.activity=='radio':
        if e.send_failed:
            reason='本人看到发送失败'
        if e.send_failed or e.sent:
            condition='电台的发送状态与收报状态有区别'
    elif e.activity=='gate':
        if a=='watch':
            reason='注意力暂时转向同伴'
        if a in ('watch','fire'):
            condition='上一段注意力集中在一个方向'
    elif e.activity=='escort':
        if a=='fire':
            reason='还击期间没有盯着队尾'
        if a in ('fire','mouth'):
            condition='刚才视线转移或接应位置改变'
    return reason,condition

class Organizer:
    """One empty personal history per rollout. Only the previous aim is retained."""
    def __init__(self):
        self.had_aim=False

    def make(self,c,p):
        m=disclose(c,p)
        # Two initial personal descriptions explicitly say this person is aiming.
        aimed_now=(c in 'BC') if m.opening else bool(m.focus)
        evidence=Evidence(*PROFILE[c],m.previous,self.had_aim,
            m.previous=='fire' and '还没打出' in m.feedback,
            '收到了改令' in m.feedback,
            '没发出去' in m.feedback,bool(m.radio))
        self.had_aim=aimed_now
        why,when=gate(evidence)
        # Gate first; the wording and the role's observations cannot change eligibility.
        parts=task_lines(c,m)
        all_lines=['【'+label+'】'+value for label,value in zip(LABELS,parts,strict=True)]
        kept=[0,1]+([2] if why else [])+([3] if when else [])
        trace=dict(why=why,when=when,included=[LABELS[i] for i in kept])
        return '\n'.join(all_lines[i] for i in kept),trace
