"""Read the scored matches, audit the actual decisions, and reconstruct their consequences."""
from collections import Counter, defaultdict
from statistics import median
from itertools import groupby
from series import (HERE, CASES, MODELS, RUNS, RAW, TITLES, WEIGHTS, play, trial, old, bench, lock, description, yard)

PLACES=yard.PLACES
ACT=dict(arch='去门廊',dock='去装卸台',home='回前院',office='进账房',pick='拿名册',give='交接',
         enter='进入',hold='守黄线',cover='退到墙后',out='从掩护处出来',north='去北站',south='去南站',
         fork='去岔路口',corner='移到墙角',street='回街口',call='核实位置',leave='撤到集合点',wait='等待',
         approach='上桥',cross='过桥',look='观察',ask='询问',report='报告',wall='退到墙后',
         peek='查看院子',back='离开门房',inspect='检查贺宁',hide='退到车后',search='找开关')
ACT['raise']='升门'


def concise(r):
    bits=[]
    for code,group in groupby(r['steps'],key=lambda x:x['pick']):
        ds=list(group)
        verb='向'+r['names'][code[5:]]+'开火' if code.startswith('fire.') else ACT[code]
        bits.append(verb+(' ×'+str(len(ds)) if len(ds)>1 else ''))
    return ' → '.join(bits)


def success(r):
    return r['end'] in ('完成','头车整辆进院')


def place(r,p):
    return PLACES[p['place']] if r['case']=='Y0' else p['place']


def record(r):
    ds=r['steps']
    final=r['final']
    loss=[n for k,n in r['names'].items() if final['hp'][k]==0]
    return dict(win=success(r),end=r['end'],seconds=final['t']/10,n=len(ds),path=concise(r),
                actions=[d['pick'] for d in ds],ms=round(median(d['ms']for d in ds),1),
                dead=loss,place=place(r,final),body=['阵亡','负伤','未伤'][final['hp']['me']],
                objective=final['objective'] if 'objective' in final else f"卷闸升起 {final['gate']/80:.0%}",
                wait=sum(d['pick'] in ('look','wait') for d in ds))


def audit(r,fire):
    it=iter(r['steps'])
    def recorded(req):
        d=next(it)
        assert bench.encode(req)==bench.encode(d['req'])
        i=d['codes'].index(d['pick'])
        q=req['questions']['contact']
        assert d['action']==list(q['criteria'])[i]
        assert len(d['probs'])==len(q['criteria']) and max(d['probs'])==d['probs'][i]
        assert abs(sum(d['probs'])-1)<.001 and d['tokens']>0 and d['ms']>=0
        return d['action'],{n:d[n] for n in ('ms','tokens','probs')}
    game=play(r['case'],fire,recorded,r['run']=='R')
    assert next(it,None) is None
    assert all(game[n]==r[n] for n in game)


def compare(r,s):
    # Only a common observable situation can support a direct menu comparison.
    for i,(x,y) in enumerate(zip(r['steps'],s['steps'])):
        a=x['req']['questions']['contact']
        b=y['req']['questions']['contact']
        if x['req']['state']!=y['req']['state'] or a!=b or x['codes']!=y['codes'][::-1]:
            return dict(n=i+1,reason='先有战况或材料差异')
        if x['pick']!=y['pick']:
            return dict(n=i+1,reason='同一处境改选',before=x['action'],after=y['action'])
    return dict(n=None,reason='相同选择' if len(r['steps'])==len(s['steps']) else '一局先结束')


def metrics(games,keys):
    wins=[sum(success(games[c,j])for j in RUNS[:3]) for c in keys]
    games0=[games[c,j] for c in keys for j in RUNS[:3]]
    out=dict(played=len(games0),wins=sum(wins),all_win=wins.count(3),none=wins.count(0),
             mixed=wins.count(1)+wins.count(2),
             consistent=sum(len({games[c,j]['end'] for j in RUNS[:3]})==1 for c in keys),
             same_path=sum(len({tuple(d['pick'] for d in games[c,j]['steps'])for j in RUNS[:3]})==1 for c in keys),
             ends=dict(Counter(r['end'] for r in games0)),reversed=sum(success(games[c,'R']) for c in keys),
             first=sum(success(games[c,'1']) for c in keys),
             flipped=[c for c in keys if success(games[c,'1'])!=success(games[c,'R'])],
             late=sum(d['status'] in ('未执行','依据已变','来不及执行') for r in games0 for d in r['steps']),
             median_ms=round(median(d['ms'] for r in games0 for d in r['steps']),1))
    return out


def main():
    sig=lock()
    stats,details,files={},{},{}
    total=count=shots=0
    all_inputs=defaultdict(list)
    with trial.referee() as fire:
        for k in MODELS:
            games={}
            for c in CASES:
                for j in RUNS:
                    path=RAW/f'{k}-{c}-{j}.json'
                    r=old.read(path)
                    assert (r['meta']['key'],r['case'],r['run'])==(k,c,j)
                    assert r['meta']['source']==sig and r['meta']['revision']==WEIGHTS[k]['revision']
                    audit(r,fire)
                    games[c,j]=r
                    total+=1
                    count+=len(r['steps'])
                    shots+=sum('击中' in text for d in r['steps'] for _,text in d['events'])
                    files[path.name]=bench.digest(path)
                    if j!='R':
                        all_inputs[c].append(bench.encode(r['steps'][0]['req']))
            details[k]={c:{**{j:record(games[c,j])for j in RUNS},
                           'order':compare(games[c,'1'],games[c,'R'])}for c in CASES}
            stats[k]={s:metrics(games,[c for c in CASES if c[0]==s]) for s in TITLES}
            stats[k]['new']=metrics(games,CASES[:-1])
            print(k,stats[k]['new'],flush=True)
    assert all(len(set(xs))==1 for xs in all_inputs.values())
    print('recorded games, choices, hits',total,count,shots)
    old.dump(HERE/'summary.json',dict(games=total,decisions=count,hits=shots,stats=stats,
                                      cases=details,files=files,review=bench.digest(HERE/'review.py')))


if __name__=='__main__':
    main()
