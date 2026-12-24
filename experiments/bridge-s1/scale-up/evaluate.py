"""Run sibling checkpoints through the frozen combatant decision boundary."""
import os
import sys
import tempfile
from contextlib import contextmanager
from importlib.metadata import version
from pathlib import Path
from unittest.mock import patch

HERE = Path(__file__).resolve().parent
PREV = HERE.parent / 'dynamic-context'
sys.path.insert(0, str(PREV))
import experiment as exp
from experiment import old, bench, play, trial, CASES, VERSIONS

RAW = HERE / 'raw'
PAIRS = {'t4': 't2', 'e4': 'v2'}
MODELS = {'t2': 'T-Decision-1 2B', 't4': 'T-Decision-1 4B',
          'v2': 'Strands v2 E2B', 'e4': 'Strands v2 E4B'}
EXTRA = old.read(HERE / 'weights.json')
WEIGHTS = {**trial.SOURCE, **EXTRA}
CONTROLS = PREV / 'controls.json'


def lock():
    files = [HERE / name for name in ('protocol.md', 'evaluate.py', 'weights.json')]
    files += [CONTROLS, PREV / 'verify.py']
    files += [exp.RAW / (k + '.jsonl') for k in PAIRS.values()]
    return {**exp.lock(), **{str(f.relative_to(HERE.parents[2])): bench.digest(f) for f in files}}


def fixed_inputs():
    # Take only the pre-action requests, without the choices or outcomes.
    controls = old.read(CONTROLS)
    assert bench.digest(CONTROLS) == old.read(PREV / 'summary.json')['controls']
    for i, case in enumerate(CASES):
        source = controls[2*i + int(case.startswith('H'))]
        assert source['case'] == case and not source['reverse']
        for d in source['decisions']:
            yield case, d['turn'], d['req'], d['order']


@contextmanager
def backend(key, root):
    alias = 't' if key in ('t2', 't4') else 'v2'
    weight = WEIGHTS[key]
    if alias == 't':
        adapter = 'src/tdecision_adapter.py'
        assert weight['sha256'][adapter] == bench.WEIGHTS['t']['sha256'][adapter]
    with tempfile.TemporaryDirectory() as folder:
        path = Path(folder)
        (path / alias).symlink_to(root / key, target_is_directory=True)
        with patch.dict(os.environ, {'HF_HUB_CACHE': folder}), patch.dict(bench.WEIGHTS, {alias: weight}):
            bench.verify(path, alias)
            print(key, 'verified', flush=True)
            score, check, name, close = bench.tdecision(path) if alias == 't' else bench.strands(path, alias)
            try:
                checks = check()
                for _ in range(3):
                    score(bench.neutral())
                yield play.infer(score), name, checks
            finally:
                close()


def evaluate(key, root):
    frozen = lock()
    weight = WEIGHTS[key]
    base, *prior = old.lines(exp.RAW / (PAIRS.get(key, key) + '.jsonl'))
    assert base['lock'] == exp.lock()
    rows = []
    fixed = []
    with backend(key, root) as (ask, name, checks), exp.referee() as fire:
        versions = {n: version(n) for n in base['versions']}
        assert versions == base['versions'] and base['backend'] == name
        meta = dict(model=key, repo=weight['repo'], revision=weight['revision'],
                    backend=name, lock=frozen, checks=checks, versions=versions)
        print(key, 'ready', checks, flush=True)
        for reverse in (False, True):
            for i, case in enumerate(CASES):
                item = dict(case=case, reverse=reverse)
                start = (i + int(reverse)) % 3
                for mode in VERSIONS[start:] + VERSIONS[:start]:
                    run = exp.game(mode, case, fire, ask, reverse)
                    item[mode] = run
                rows.append(item)
                print(key, 'rev' if reverse else 'main', case, *[int(item[m]['success']) for m in VERSIONS],
                      [d['pick'] for d in item['dynamic']['decisions']], flush=True)
        for case, turn, req, order in fixed_inputs():
            choice, info = ask(req)
            pos = list(req['questions']['contact']['criteria']).index(choice)
            fixed.append(dict(case=case, turn=turn, pick=order[pos], action=choice, **info))
    assert frozen == lock()
    RAW.mkdir(exist_ok=True)
    dest = RAW / (key + '.jsonl')
    temp = dest.with_suffix('.tmp')
    temp.write_text(''.join(bench.encode(x) + '\n' for x in [meta, *rows, dict(fixed=fixed)]))
    temp.replace(dest)
    print(key, 'saved', len(rows)*len(VERSIONS), len(fixed), flush=True)


if __name__ == '__main__':
    key, folder = sys.argv[1:]
    assert __debug__ and key in MODELS
    evaluate(key, Path(folder).resolve())
