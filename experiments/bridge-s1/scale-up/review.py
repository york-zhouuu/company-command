"""Reconstruct all model paths in Godot. No labels from this file enter inference."""
from collections import Counter
from math import ceil
from statistics import median
import sys
from evaluate import (HERE, PREV, RAW, PAIRS, MODELS, WEIGHTS, exp, bench, old, CASES, VERSIONS,
                      lock, fixed_inputs, CONTROLS)
import verify


def first_difference(a, b):
    for x, y in zip(a['decisions'], b['decisions']):
        assert x['turn'] == y['turn'] and x['order'] == y['order']
        assert bench.encode(x['req']) == bench.encode(y['req'])
        if x['pick'] != y['pick']:
            return x['turn']
    assert len(a['decisions']) == len(b['decisions']) and a['log'] == b['log']
    assert a['end'] == b['end'] and a['success'] == b['success']
    return None


def repeats(game):
    """Flag adjacent identical requests including menu order. No hidden state."""
    ds = game['decisions']
    return [b['turn'] for a, b in zip(ds, ds[1:])
            if bench.encode(a['req']) == bench.encode(b['req'])]


def verify_fixed(records):
    for d, (c, n, req, order) in zip(records, fixed_inputs(), strict=True):
        assert (d['case'], d['turn']) == (c, n)
        verify.recorded([dict(d, req=req)])(req)
        assert d['pick'] == order[list(req['questions']['contact']['criteria']).index(d['action'])]
    picks = {(r['case'], r['turn']): r['pick'] for r in records}
    latency = sorted(r['ms'] for r in records)
    return dict(count=len(latency), median=round(median(latency), 2),
                p95=round(latency[ceil(.95*len(latency))-1], 2),
                clues={c+str(n): picks[c, n] for c, n in [('D', 2), ('E', 2), ('GL', 2), ('GR', 2),
                                                         ('HP', 2), ('HW', 2), ('HW', 3), ('HW', 4)]})


def validate(key, fire, counts, frozen):
    path = RAW / (key+'.jsonl')
    meta, *rows, probes = old.lines(path)
    prior, *archived = old.lines(exp.RAW / (PAIRS.get(key, key)+'.jsonl'))
    assert meta['lock'] == frozen and meta['model'] == key
    assert all(meta[f] == WEIGHTS[key][f] for f in ('repo', 'revision'))
    assert all(meta[f] == prior[f] for f in ('backend', 'versions'))
    assert len(meta['checks']) == (2 if key.startswith('t') else 3)
    assert [(z['reverse'], z['case']) for z in rows] == [(r, c) for r in (False, True) for c in CASES]
    for z, baseline in zip(rows, archived, strict=True):
        for mode in VERSIONS:
            r = z[mode]
            assert r['case'] == z['case'] and r['reverse'] == z['reverse']
            verify.replay(r, mode, fire)
            if key not in PAIRS:
                assert first_difference(r, baseline[mode]) is None
                counts['prior_decisions'] += len(r['decisions'])
            counts['games'] += 1
            counts['decisions'] += len(r['decisions'])
    fixed = verify_fixed(probes['fixed'])
    counts['fixed'] += fixed['count']
    half = len(CASES)
    stats = dict(sha256=bench.digest(path), fixed=fixed)
    for m in VERSIONS:
        normal = [z[m] for z in rows[:half]]
        reverse = [z[m] for z in rows[half:]]
        stats[m] = dict(main=verify.stats(normal), reverse=verify.stats(reverse),
                        repeats={g['case']: repeats(g) for g in normal if repeats(g)},
                        changes=[a['case'] for a, b in zip(normal, reverse) if verify.divergence(a,b,True)],
                        flips=[a['case'] for a, b in zip(normal, reverse) if a['success'] != b['success']])
    print(key, [[stats[m][s]['completed'] for m in VERSIONS] for s in ('main', 'reverse')], fixed)
    return stats, rows


def compare(small, large):
    results = {}
    for m in VERSIONS:
        results[m] = {}
        for side, rev in [('main', False), ('reverse', True)]:
            gained, lost, changes = [], [], {}
            for a, b in zip(small, large, strict=True):
                if a['reverse'] != rev:
                    continue
                x, y = a[m], b[m]
                turn = first_difference(x, y)
                if turn is not None:
                    changes[a['case']] = turn
                if x['success'] != y['success']:
                    assert turn is not None
                    (gained if y['success'] else lost).append(a['case'])
            results[m][side] = dict(gained=gained, lost=lost, first=changes)
    return results


def main(keys):
    verify.sensitivity()
    frozen = lock()
    scores, games = {}, {}
    counts = Counter()
    with exp.referee() as fire:
        rules = verify.rule_runs(fire)
        assert rules == old.read(CONTROLS)
        assert all(any(r['success'] for r in rules if r['case'] == c) for c in CASES)
        counts['rule_games'] = len(rules)
        for k in keys:
            scores[k], games[k] = validate(k, fire, counts, frozen)
    print(counts)
    if set(keys) == set(MODELS):
        pairs = {big: compare(games[small], games[big]) for big, small in PAIRS.items()}
        old.dump(HERE / 'summary.json', dict(verifier=bench.digest(HERE / 'review.py'), models=scores,
                                            pairs=pairs, counts=counts))


if __name__ == '__main__':
    assert __debug__
    main(sys.argv[1:] or list(MODELS))
