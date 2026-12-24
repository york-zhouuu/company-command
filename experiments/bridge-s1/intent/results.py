"""Match each stored old record with one new record. Replay recorded choices, never call a model."""
from collections import Counter
from itertools import groupby
from statistics import median
import importlib.util
from run_intent import (HERE, PREV, RAW, CASES, RUNS, MODELS, TITLES, trial,
                        series, play, bench, old, lock, description, yard)

spec = importlib.util.spec_from_file_location("stability_review", PREV/'review.py')
base = importlib.util.module_from_spec(spec)
spec.loader.exec_module(base)
success = base.success


def replay(r, fire):
    it = iter(r['steps'])

    def recorded(req):
        d = next(it)
        assert bench.encode(req)==bench.encode(d['req'])
        idx = d['codes'].index(d['pick'])
        labels = list(req['questions']['contact']['criteria'])
        assert labels[idx]==d['action']
        assert len(d['probs'])==len(labels) and max(d['probs'])==d['probs'][idx]
        assert abs(sum(d['probs'])-1)<.001
        assert d['ticks']>0 and d['tokens']>0 and d['ms']>=0
        assert [k for k in d['codes'] if not k.startswith('via/')] == (
            d['original'][::-1] if r['run']=='R' else d['original'])
        assert len(d['original'])>=2
        assert d['plan']==(d['pick'].split('/')[1:] if d['pick'].startswith('via/') else [d['pick']])
        assert [x['code'] for x in d['legs']]==d['plan'][:len(d['legs'])]
        assert sum(x['delay'] for x in d['legs'])==d['ticks']
        assert bool(d['stop'])==(len(d['plan'])>len(d['legs']))
        return d['action'], {n:d[n] for n in ('ms','tokens','probs')}

    game = play(r['case'], fire, recorded, r['run']=='R')
    assert next(it, None) is None and all(game[n]==r[n] for n in game)


def label(r, d):
    code = d['pick']
    if code.startswith('via/'):
        return d['action'].rstrip('。')
    if code.startswith('fire.'):
        return '向'+r['names'][code[5:]]+'开火'
    if code=='enter':
        return '进车间' if r['case'][0]=='B' else '进门房'
    if code=='give':
        return '交名册' if r['case'][0]=='A' else '交电池'
    return base.ACT[code]


def path(r):
    out = []
    for _, group in groupby(r['steps'], key=lambda d:d['pick']):
        ds = list(group)
        out.append(label(r,ds[0])+(' ×'+str(len(ds)) if len(ds)>1 else ''))
    return ' → '.join(out)


def describe(r):
    ds = r['steps']
    end = r['final']
    return dict(win=success(r), end=r['end'], seconds=end['t']/10, decisions=len(ds),
                path=path(r), dead=[n for k,n in r['names'].items() if end['hp'][k]==0],
                at=base.place(r,end), body=['阵亡','负伤','未伤'][end['hp']['me']],
                routes=[n+1 for n,d in enumerate(ds) if d['pick'].startswith('via/')],
                offered=[n+1 for n,d in enumerate(ds) if any(c.startswith('via/') for c in d['codes'])])


def aggregate(games, keys):
    main = [games[c,j] for c in keys for j in RUNS[:3]]
    ds = [d for r in main for d in r['steps']]
    return dict(**base.metrics(games, keys), decisions=len(ds),
                median_tokens=median(d['tokens'] for d in ds), max_ms=round(max(d['ms'] for d in ds),1),
                route_games=sum(bool(describe(r)['routes']) for r in main),
                offered_games=sum(bool(describe(r)['offered']) for r in main),
                route_picks=sum(d['pick'].startswith('via/') for d in ds),
                stopped=sum(bool(d.get('stop')) for d in ds),
                partner_dead=sum(not r['final']['hp']['pal'] for r in main))


def main():
    baseline = old.read(PREV/'summary.json')
    prev_sig, sig = series.lock(), lock()
    files, stats, pairs = {}, {}, {}
    with trial.referee() as fire:
        for k in MODELS:
            before, now = {}, {}
            pairs[k] = {}
            for c in CASES:
                pairs[k][c] = {}
                for j in RUNS:
                    file = f'{k}-{c}-{j}.json'
                    assert bench.digest(series.RAW/file)==baseline['files'][file]
                    a, b = old.read(series.RAW/file), old.read(RAW/file)
                    for r, src in ((a,prev_sig),(b,sig)):
                        assert (r['meta']['key'],r['case'],r['run'])==(k,c,j)
                        assert r['meta']['source']==src
                    for f in ('repo','revision','backend','versions'):
                        assert a['meta'][f]==b['meta'][f], (file,f)
                    assert bench.encode(a['steps'][0]['req'])==bench.encode(b['steps'][0]['req'])
                    replay(b,fire)
                    before[c,j], now[c,j] = a,b
                    files[file] = bench.digest(RAW/file)
                    pairs[k][c][j] = dict(before=describe(a),now=describe(b))
            stats[k] = {}
            for s in [*TITLES, 'main']:
                cs = [c for c in CASES if c[0]==s] if s!='main' else CASES[:-1]
                orig = [(c,j) for c in cs for j in RUNS[:3]]
                counts = Counter(('成' if success(before[x]) else '败')+'→'+
                                 ('成' if success(now[x]) else '败') for x in orig)
                stats[k][s] = dict(before=aggregate(before,cs), now=aggregate(now,cs), paired=dict(counts))
            print(k, stats[k]['main'], flush=True)
    games = [x for m in pairs.values() for c in m.values() for x in c.values()]
    data = dict(pairs=pairs, stats=stats, files=files, baseline=bench.digest(PREV/'summary.json'),
                decisions={w:sum(p[w]['decisions'] for p in games) for w in ['before','now']},
                review=bench.digest(HERE/'results.py'))
    assert len(games)==len(files)==baseline['games'] and data['decisions']['before']==baseline['decisions']
    print(len(games), data['decisions'])
    old.dump(HERE/'summary.json',data)


if __name__=='__main__':
    assert __debug__
    main()
