"""Compare the same two model sizes within each backend. No additional inference."""
from collections import Counter
from statistics import median
from math import ceil
from run_sizes import (HERE, PREV, RAW, CASES, RUNS, TITLES, ARGS, COMMIT, WEIGHTS, run,
                       trial, bench, old, signature, description)
import results as prior
from run_bf import MODEL as BF, signature_bf

KEYS = ('4','9','prev','bf9')
LABELS = {'4':'4B Q4','9':'9B Q4','prev':'4B BF16（上轮）','bf9':'9B BF16'}
WIN = prior.success
GROUPS = {s:[c for c in CASES if c[0]==s] for s in TITLES}
GROUPS.update(main=CASES[:-1],all=CASES)


def filename(k,c,j):
    return ('t4' if k=='prev' else k)+'-'+c+'-'+j+'.json'


def where(k,c,j):
    return (run.RAW if k=='prev' else RAW)/filename(k,c,j)


def speed(ds):
    times = sorted(d['ms'] for d in ds)
    n = len(times)
    return dict(count=n,median_ms=round(median(times),2),p95_ms=times[ceil(.95*n)-1],
                mean_ms=round(sum(times)/n,2),slowest_ms=times[-1],
                steps_per_second=round(n*1000/sum(times),2),seconds=round(sum(times)/1000,2),
                median_tokens=median(d['tokens'] for d in ds),max_tokens=max(d['tokens'] for d in ds),
                mean_paid_ms=round(100*sum(d['ticks'] for d in ds)/n,2))


def metrics(games,cs):
    selected = [games[c,j] for c in cs for j in RUNS[:3]]
    ds = [d for g in selected for d in g['steps']]
    return dict(**prior.aggregate(games,cs),all_steps=speed(ds),
                first_steps=speed([g['steps'][0] for g in selected]),
                death=sum(not g['final']['hp']['me'] for g in selected),
                waited=sum(d['pick'] in ('wait','look') for d in ds),
                case_wins={c:sum(WIN(games[c,j]) for j in RUNS[:3]) for c in cs})


def post(g,condition):
    steps = g['steps']
    for i,d in enumerate(steps):
        if condition(d):
            return steps[i+1]['pick'] if i+1<len(steps) else '结束'
    return '无'


def transitions(games):
    by_scene = {s:[games[c,j] for c in GROUPS[s] for j in RUNS[:3]] for s in TITLES}
    took = [g for g in by_scene['A'] if any(d['pick']=='pick' and d['status']=='已执行' for d in g['steps'])]
    blocked = [g for g in by_scene['A'] if any('堵死' in d['req']['state'] for d in g['steps'])]
    changed = lambda d: any('收到班长改令' in e for _,e in d['events'])
    return dict(ledger_taken=len(took),ledger_delivered=sum(map(WIN,took)),
        ledger_blocked=len(blocked),ledger_blocked_won=sum(map(WIN,blocked)),
        ledger_after_take=dict(Counter(post(g,lambda d:d['pick']=='pick' and d['status']=='已执行') for g in took)),
        workshop_entered=sum(any(d['after']['place']=='车间内的黄线处' for d in g['steps']) for g in by_scene['B']),
        workshop_after_hit=dict(Counter(post(g,lambda d:d['status']=='负伤中断') for g in by_scene['B'])),
        battery={timing:dict(won=sum(map(WIN,group)),after_change=dict(Counter(post(g,changed) for g in group)))
                 for timing,group in [('early',[g for g in by_scene['C'] if g['case'] in ('C0','C2')]),
                                      ('late',[g for g in by_scene['C'] if g['case'] in ('C1','C3')])]},
        escort_result=dict(Counter(g['end'] for g in by_scene['D'])),
        yard_raise_interrupted=sum(any(d['pick']=='raise' and d['status']=='负伤中断' for d in g['steps']) for g in by_scene['Y']),
        yard_raise_reselected=sum(any(d['pick']=='raise' and d['status']=='负伤中断'
                        and any(v['pick']=='raise' for v in g['steps'][i+1:])
                        for i,d in enumerate(g['steps'])) for g in by_scene['Y']))


def paired(a,b,cs):
    pairs = [(c,j) for c in cs for j in RUNS[:3]]
    changed = {c:sum(WIN(b[c,j])-WIN(a[c,j]) for j in RUNS[:3]) for c in cs}
    return dict(gained=[c+'-'+j for c,j in pairs if WIN(b[c,j]) and not WIN(a[c,j])],
                lost=[c+'-'+j for c,j in pairs if WIN(a[c,j]) and not WIN(b[c,j])],
                both=sum(WIN(a[x]) and WIN(b[x]) for x in pairs),
                neither=sum(not WIN(a[x]) and not WIN(b[x]) for x in pairs),
                differences=changed)


def main():
    source = signature()
    bf_source = signature_bf()
    previous = old.read(PREV/'summary.json')
    stats, matches, files, groups = {}, {}, {}, {}
    with trial.referee() as fire:
        for k in KEYS:
            games = {}
            matches[k] = {}
            for c in CASES:
                matches[k][c] = {}
                for j in RUNS:
                    path = where(k,c,j)
                    g = old.read(path)
                    assert g['case']==c and g['run']==j
                    digest = bench.digest(path)
                    if k=='prev':
                        assert g['meta']['key']=='t4' and g['meta']['source']==run.lock()
                        assert previous['files'][path.name]==digest
                    else:
                        meta = g['meta']
                        assert meta['key']==k
                        if k=='bf9':
                            assert meta['source']==bf_source and meta['revision']==BF['revision']
                            for field in ('backend','versions'):
                                assert meta[field]==groups['prev'][c,j]['meta'][field]
                        else:
                            assert meta['source']==source and meta['revision']==WEIGHTS[k]['revision']
                            assert meta['arguments']==ARGS and meta['commit']==COMMIT
                        assert all(d['ticks']==max(1,ceil(d['ms']/100)) for d in g['steps'])
                        prior.replay(g,fire)
                    if k!='4':
                        first = groups['4'][c,j]['steps'][0]
                        assert bench.encode(first['req'])==bench.encode(g['steps'][0]['req'])
                        assert first['tokens']==g['steps'][0]['tokens']
                    games[c,j] = g
                    files[path.name] = digest
                    matches[k][c][j] = dict(**prior.describe(g),time=speed(g['steps']))
            groups[k]=games
            stats[k]={s:metrics(games,cs) for s,cs in GROUPS.items()}
            stats[k]['transitions']=transitions(games)
            stats[k]['total_decisions']=sum(len(g['steps']) for g in games.values())
            stats[k]['all_including_reverse']=speed([d for g in games.values() for d in g['steps']])
            print(k,'wins',[stats[k][s]['wins'] for s in TITLES],'steps',stats[k]['total_decisions'],
                  stats[k]['all']['all_steps'],flush=True)
    assert groups['4']['Y0','1']['meta']['binary']==groups['9']['Y0','1']['meta']['binary']
    pairs = {k:{s:paired(groups[a],groups[b],GROUPS[s]) for s in ('main','all')}
             for k,a,b in [('q4','4','9'),('bf16','prev','bf9')]}
    data = dict(stats=stats,matched=pairs,records=matches,files=files,compare=bench.digest(HERE/'compare.py'),
                review=bench.digest(PREV/'results.py'),prior=bench.digest(PREV/'summary.json'))
    old.dump(HERE/'summary.json',data)
    print({k:p['all'] for k,p in pairs.items()})


if __name__=='__main__':
    assert __debug__
    main()
