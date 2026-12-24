"""Personal recollection and optional journeys. No access to mission objects or objectives."""
from dataclasses import dataclass


@dataclass(frozen=True)
class Leg:
    code: str
    label: str
    to: str


class Memory:
    def __init__(self, start):
        self.trail = [start]
        self.at = 0
        self.visited_links = set()
        self.exits = {}
        self.actions = []
        self.broken = ''

    def options(self, here, ways):
        assert here == self.trail[-1]
        self.exits[here] = ways
        direct = {x.to for x in ways}
        routes = {}
        for first in ways:
            mid = first.to
            if frozenset([here, mid]) not in self.visited_links:
                continue
            for second in self.exits.get(mid, ()):
                if second.to == here or second.to in direct:
                    continue
                if frozenset([mid, second.to]) not in self.visited_links:
                    continue
                code = '/'.join(('via', first.code, second.code))
                routes[code] = (first, second)
        return routes

    def see(self, here, t, action, status, message, moved, order_changed):
        prev = self.trail[-1]
        if prev != here:
            if moved:
                self.visited_links.add(frozenset([here, prev]))
            self.trail.append(here)
            self.at = t
        self.broken = ''
        if order_changed:
            self.broken = '收到改令时，我原来选的“' + action.rstrip('。') + '”没做完。'
        elif status in ('负伤中断', '依据已变', '未执行', '目标消失'):
            self.broken = '刚才我选的是“' + action.rstrip('。') + '”。'
        if status in ('已执行', '已开火') and not moved:
            if not self.actions or message != self.actions[-1][1]:
                self.actions.append((prev, message))

    def recall(self, t, latest):
        if not t:
            return ''
        bits = []
        if len(self.trail) > 1:
            path = self.trail if len(self.trail) <= 7 else self.trail[:1] + ['……'] + self.trail[-6:]
            bits.append('我走过的地方，按先后是' + '、'.join(path) + '。')
        if t > self.at:
            bits.append(f'我在这里已待了约{(t-self.at)/10:g}秒。')
        for p, s in self.actions[-2:]:
            if s != latest:
                bits.append('之前在'+p+'时，'+s.replace('我刚', '我'))
        if self.broken:
            bits.append(self.broken)
        return ''.join(bits)
