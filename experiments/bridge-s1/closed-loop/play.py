"""Closed loop: choose once from the current menu, execute, sense, repeat."""
import sys, os, argparse, json, tempfile, math, time
from pathlib import Path
from importlib.metadata import version
from engine import HERE, SOURCE, referee
from battle import Battle, hits
from cards import view, make_card
from scenes import CASES, FIRST, TITLE, GOALS
sys.path.insert(0,str(HERE.parent/'mock-v2'))
import run as old
from run import bench, KEYS, NAMES

RAW=HERE/'raw'
OPEN={k[0]:v for k,v in old.cards()[0].items() if k.endswith('1')}
assert list(OPEN)==list('ABCDEFGH')
def stamp():
    paths=[HERE/n for n in ('scenes.py','battle.py','cards.py','engine.py','exchange.gd','play.py','约定.md')]
    paths+=[SOURCE/'engagement.gd',SOURCE/'field.gd',old.SOURCE,old.HERE/'run.py',old.BASE/'bench.py',old.BASE/'weights.json']
    return {str(p.relative_to(HERE.parents[2])):bench.digest(p) for p in paths}

def match(case,resolve,choose,reverse=False):
    b=Battle(case,resolve)
    decisions=[]
    while b.result() is None:
        prompt=make_card(b.c,OPEN[b.c],view(b)) if b.active() else None
        cmd='auto'
        if prompt:
            order=list(prompt['options'])
            if reverse:
                order.reverse()
            req=old.request(prompt,order)
            # The inference adapter receives only this request, never world data.
            pick,info=choose(req)
            assert list(req['questions']['contact']['criteria'])==[prompt['options'][k] for k in order]
            cmd=next(k for k in order if prompt['options'][k]==pick)
            decisions.append(dict(turn=b.turn+1,order=order,req=req,pick=cmd,action=pick,**info))
        b.advance(cmd)
        if prompt:
            decisions[-1]['feedback']=b.change
        assert b.turn<=b.deadline
    success,ending=b.result()
    losses=[v['id'] for r in b.log for v in hits(r['events']) if not v['hp']]
    return dict(case=case,reverse=reverse,decisions=decisions,success=success,end=ending,
                deaths=[sum(i not in b.enemies for i in losses),sum(i in b.enemies for i in losses)],
                survived=b.alive('me'),names=b.names,initial=b.start,log=b.log,
                first_pass=b.exit_after,left=b.fled,confirmed=b.passed,packets=b.msg)

def infer(score):
    def answer(req):
        start=time.perf_counter()
        action,probs,tokens=score(req)
        ms=bench.timer(start)
        assert list(probs)==list(req['questions']['contact']['criteria'])
        assert all(math.isfinite(p) and 0<=p<=1 for p in probs.values())
        assert abs(sum(probs.values())-1)<.001 and probs[action]==max(probs.values())
        return action,dict(probs=list(probs.values()),ms=ms,tokens=tokens)
    return answer

def save(key,meta,rows):
    RAW.mkdir(exist_ok=True)
    dest=RAW/(key+'.jsonl')
    temp=dest.with_suffix('.tmp')
    temp.write_text(''.join(bench.encode(x)+'\n' for x in [meta]+rows))
    temp.replace(dest)

def model(key,root):
    fingerprint=stamp()
    prev=old.lines(old.OUT/(key+'.jsonl'))[0]
    assert prev['revision']==bench.WEIGHTS[key]['revision']
    assert old.read(old.HERE/'lock.json')['bench.py']==bench.digest(old.BASE/'bench.py')
    bench.verify(root,key)
    print(key,'verified',flush=True)
    start=time.perf_counter()
    score,_,backend,close=bench.tdecision(root) if key=='t' else bench.strands(root,key)
    load=bench.timer(start)
    assert backend==prev['backend']
    try:
        for _ in range(3):
            score(bench.neutral())
        meta=dict(model=key,repo=bench.WEIGHTS[key]['repo'],revision=prev['revision'],
                  backend=backend,load_ms=load,lock=fingerprint,versions={n:version(n) for n in prev['versions']})
        rows=[]
        with referee() as resolve:
            for reverse in [False,True]:
                for case in CASES:
                    row=match(case,resolve,infer(score),reverse)
                    print(key,'reverse' if reverse else 'main',case,
                          ' '.join(d['pick'] for d in row['decisions']),row['end'],row['deaths'],flush=True)
                    rows.append(row)
        assert stamp()==fingerprint
        save(key,meta,rows)
    finally:
        close()

def manual(req):
    q=req['questions']['contact']
    print('\n'+req['state']+'\n\n'+q['instructions'])
    for i,k in enumerate(q['criteria'],1):
        print(i,k)
    while True:
        s=input('选择编号  ')
        if s.isnumeric() and 1<=int(s)<=len(q['criteria']):
            return list(q['criteria'])[int(s)-1],{}

if __name__=='__main__':
    parser=argparse.ArgumentParser()
    parser.add_argument('mode',choices=(*KEYS,*CASES))
    parser.add_argument('cache',nargs='?',type=Path)
    args=parser.parse_args()
    if args.mode in CASES:
        with referee() as resolve:
            r=match(args.mode,resolve,manual)
        print(r['end'],'己方和敌方阵亡',*r['deaths'])
        for step in r['log']:
            for e in step['events']:
                for h in e['losses']:
                    print(step['turn'],'、'.join(r['names'][k] for k in h['by']),'击中',
                          r['names'][h['id']],'受伤' if h['hp'] else '阵亡')
    else:
        root=args.cache.resolve()
        with tempfile.TemporaryDirectory() as hf:
            if args.mode=='v1':
                snap=Path(hf)/'models--Qwen--Qwen3.5-2B-Base'/'snapshots'/bench.WEIGHTS['q']['revision']
                snap.parent.mkdir(parents=True)
                snap.symlink_to(root/'q',target_is_directory=True)
            os.environ['HF_HUB_CACHE']=hf
            model(args.mode,root)
