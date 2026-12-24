"""Local inference. Old matches and private world state are never part of the model request."""
import sys
from math import ceil
from importlib.metadata import version
from pathlib import Path

from personal_history import Leg, Memory
HERE = Path(__file__).resolve().parent
PREV = HERE.parent/'stability'
sys.path.insert(0, str(PREV))
import series
import missions
from series import trial, old, bench, local, WEIGHTS, MODELS, CASES, RUNS, yard, description, TITLES

RAW = HERE/'raw'


def lock():
    files = [HERE/f for f in ('personal_history.py', 'run_intent.py', '约定.md')]
    return {**series.lock(), **{str(p.relative_to(HERE.parents[1])):bench.digest(p) for p in files}}


def exits(g, offered):
    return [Leg(k, x.text, g.locations[x.destination]) for k, x in offered.items() if x.destination]


def play(case, fire, ask, reverse):
    west = case == 'Y0'
    g = yard.Yard(fire) if west else missions.TYPES[case[0]](case, fire)
    snap = g.snap if west else g.snapshot
    places = yard.PLACES if west else g.locations
    memory = Memory(places[g.place])
    steps = []
    while not g.result():
        if west:
            view = g.view()
            labels = yard.menu(view)
            personal = yard.words(view)
            routes = {}
        else:
            available = g.offer()
            labels = {k:x.text for k, x in available.items()}
            personal = g.material()
            routes = memory.options(places[g.place], exits(g, available))
        original = list(labels)
        for k, (first, second) in routes.items():
            labels[k] = '经过' + first.to + '，一直走到' + second.to + '。'
        codes = list(labels)
        if reverse:
            codes.reverse()
        choices = [labels[k] for k in codes]
        assert len(choices) == len(set(choices))
        extra = memory.recall(g.t, g.feedback)
        state = personal + ('\n\n'+extra if extra else '')
        req = dict(state=state, questions=dict(contact=dict(type='choice',
                   instructions='我现在做什么？', criteria=dict.fromkeys(choices))))
        before = snap()
        i = len(g.events)
        answer, stats = ask(req)
        cmd = codes[choices.index(answer)]
        ticks = max(1, ceil(stats['ms']/100))
        plan = [x.code for x in routes[cmd]] if cmd in routes else [cmd]
        legs, stop = [], ''
        for n, code in enumerate(plan):
            delay = 0 if n else ticks
            begin = g.t
            origin = places[g.place]
            if west:
                status, g.feedback = g.submit(code, delay, view)
                changed = False
            else:
                order = g.order()
                x = available[code]
                status, g.feedback = g.act(code, x, delay)
                changed = g.order() != order
            here = places[g.place]
            memory.see(here, g.t, answer, status, g.feedback, origin != here, changed)
            legs.append(dict(code=code, start=begin, finish=g.t, origin=origin, place=here,
                             delay=delay, status=status, feedback=g.feedback))
            if n+1 == len(plan):
                break
            first, second = routes[cmd]
            if g.result() or status != '已执行' or here != first.to:
                stop = status
            elif changed or g.heard or g.visible():
                stop = '途中收到改令、听见枪声或看见敌人'
            else:
                available = g.offer()
                ways = exits(g, available)
                memory.options(here, ways)
                if second not in ways:
                    stop = '下一段与记忆不符'
            if stop:
                if not g.result() and status == '已执行':
                    memory.broken = '我刚才选的“' + answer.rstrip('。') + '”只走完了第一段。'
                break
        after = snap()
        assert after['t'] > before['t']
        steps.append(dict(req=req, action=answer, pick=cmd, codes=codes, before=before, after=after,
                          events=g.events[i:], status=status, feedback=g.feedback, ticks=ticks,
                          extra=extra, original=original, plan=plan, legs=legs, stop=stop, **stats))
    return dict(steps=steps, final=snap(), end=g.result(), names=yard.NAMES if west else g.names)


def main(key, root):
    source = lock()
    loader = local.backend if key == 't4' else trial.backend
    RAW.mkdir(exist_ok=True)
    print(key, 'loading', flush=True)
    with loader(key, root) as (ask, backend, checks), trial.referee() as fire:
        meta = dict(key=key, model=MODELS[key], source=source, backend=backend, checks=checks,
                    repo=WEIGHTS[key]['repo'], revision=WEIGHTS[key]['revision'],
                    versions={n:version(n) for n in ('torch','transformers','mlx','mlx-lm','strands-decider')})
        for j, run in enumerate(RUNS):
            for case in CASES[j*5:]+CASES[:j*5]:
                path = RAW/f'{key}-{case}-{run}.json'
                if path.exists():
                    saved = old.read(path)
                    assert saved['meta']==meta and saved['case']==case and saved['run']==run
                    continue
                result = play(case, fire, ask, run=='R')
                assert lock()==source
                temp = path.with_suffix('.tmp')
                temp.write_text(bench.encode(dict(meta=meta, case=case, run=run, **result))+'\n')
                temp.replace(path)
                print(key, case, run, result['end'], result['final']['t']/10, len(result['steps']),
                      ' '.join(d['pick'] for d in result['steps'][:10]), flush=True)


if __name__=='__main__':
    assert __debug__ and sys.argv[1] in MODELS
    main(sys.argv[1], Path(sys.argv[2]).resolve())
