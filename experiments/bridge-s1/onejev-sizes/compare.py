"""Replay saved actions and measured delays, aggregate, and build the local reader."""
from run_onejev import HERE, PREV, SIZES, RAW, CASES, RUNS, TITLES, old, trial, bench, spec, provenance
import json, importlib.util
from collections import Counter
from results import describe, replay, success
from publish_compare import rounds

compact_spec=importlib.util.spec_from_file_location('compact_stats',PREV/'report.py')
compact=importlib.util.module_from_spec(compact_spec)
compact_spec.loader.exec_module(compact)
stats,latency=compact.stats,compact.latency

def read(path):
    return json.loads(path.read_text())

def raw(size,c,r):
    return RAW/size/f'one-{c}-{r}.json'

def commands(g):
    return tuple(d['pick'] for d in g['steps'])

def first_change(g,h):
    for i,(a,b) in enumerate(zip(g['steps'],h['steps'])):
        if a['pick']!=b['pick']:
            return dict(index=i,same_input=bench.encode(a['req'])==bench.encode(b['req']),
                        same_state=a['req']['state']==b['req']['state'],
                        same_options=sorted(a['req']['questions']['contact']['criteria'])==sorted(b['req']['questions']['contact']['criteria']),
                        a=a['action'],b=b['action'])
    return None

def milestone(g):
    """Link to a reaction to the first relevant event, not an invented next action."""
    s=g['case'][0]
    for i,d in enumerate(g['steps']):
        t=d['req']['state']
        if ((s=='A' and ('名册在我身上' in t or '被碎砖堵死' in t))
                or (s=='B' and i and g['steps'][i-1]['status']=='负伤中断')
                or (s=='C' and '改了命令' in t)
                or (s=='D' and ('另一边' in t or '确认已经越过' in t))
                or (s=='Y' and i and g['steps'][i-1]['status']=='负伤中断')):
            return i
    return None

def paired(sets,run_ids):
    both,new,lost,neither=[],[],[],[]
    for c in CASES:
        for j in run_ids:
            a,b=[success(x[c,j]) for x in sets]
            (both if a and b else lost if a else new if b else neither).append(c+'-'+j)
    return dict(both=both,gained=new,lost=lost,neither=neither)

def calculate():
    source=old.lock()
    data=dict(models={k:'OneJev 1.6 '+k for k in SIZES},titles=TITLES,
              cases={c:old.description(c) for c in CASES},files={},games={},stats={},versions={},count=0)
    records={}
    previous=read(PREV/'summary.json')
    same_initial={}
    with trial.referee() as fire:
        for size in SIZES:
            g=records[size]={}
            data['games'][size]={c:{} for c in CASES}
            meta=read(HERE/size/'run.json')
            assert meta['source']==provenance(size)
            data['versions'][size]=meta
            fingerprint=spec(size)
            for c in CASES:
                for j in RUNS:
                    p=raw(size,c,j)
                    r=g[c,j]=read(p)
                    assert r['meta']==meta.setdefault('model',r['meta'])
                    assert (r['case'],r['run'],r['meta']['source'])==(c,j,source)
                    check=r['meta']['checks']
                    assert check['weights']==fingerprint['sha256']['model.safetensors']
                    assert check['repo']==fingerprint['repo'] and check['revision']==fingerprint['revision']
                    assert check['adapter']==bench.digest(PREV/'adapters.py')
                    ds=r['steps']
                    q=ds[0]['req']
                    choices=list(q['questions']['contact']['criteria'])
                    initial=(q['state'],q['questions']['contact']['instructions'],choices[::-1] if j=='R' else choices)
                    assert initial==same_initial.setdefault(c,initial)
                    replay(r,fire)
                    f=str(p.relative_to(HERE))
                    data['files'][f]=bench.digest(p)
                    data['count']+=len(ds)
                    e=describe(r)
                    e.update(file=f,time=latency(ds),mark=milestone(r),first_ticks=ds[0]['ticks'])
                    if size==SIZES[0]:
                        before=PREV/'raw'/p.name
                        assert previous['files'][p.name]==bench.digest(before)
                        prior=read(before)
                        e['old_same_path']=commands(prior)==commands(r)
                        e['old_same_end']=prior['end']==r['end']
                    data['games'][size][c][j]=e
            z=data['stats'][size]=stats(g)
            z['all_runs_pass']=[c for c in CASES if all(success(g[c,j]) for j in RUNS)]
            z['ticks']=dict(Counter(d['ticks'] for c in CASES for j in RUNS[:3] for d in g[c,j]['steps']))
            z['reverse_ticks']=dict(Counter(d['ticks'] for c in CASES for d in g[c,'R']['steps']))
            z['order_change']={c:first_change(g[c,'1'],g[c,'R']) for c in CASES}
            z['initial_same_tokens']=all(g[c,j]['steps'][0]['tokens']==records[SIZES[0]][c,j]['steps'][0]['tokens']
                                         for c in CASES for j in RUNS)
            if size==SIZES[0]:
                z['baseline_mismatches']=[f'{c}-{j}' for c in CASES for j in RUNS
                    if not all(data['games'][size][c][j][k] for k in ('old_same_path','old_same_end'))]
            print(size,z['main'],z['ticks'],z['all_runs_pass'],flush=True)
    assert source==old.lock()
    sets=list(records.values())
    data['pairs']={label:paired(sets,ids) for label,ids in [('normal',RUNS[:3]),('first',RUNS[:1]),('reverse',RUNS[-1:])]}
    data['changes']={c:{j:first_change(sets[0][c,j],sets[1][c,j]) for j in RUNS} for c in CASES}
    data['reader_input']=bench.digest(HERE/'compare.py')
    return data

def publish(data):
    doc=['# OneJev 1.6 · 136 局选择与战况','',
         '[打开并排复盘](复盘.html) · [研究结论](README.md) · [原始统计](summary.json)','',
         '箭头依次表示尝试的动作，走一段或交接都有可能中断。点击结局查看完整输入、各轮菜单、用时和执行回执。','']
    for c,opening in data['cases'].items():
        doc+=['## '+TITLES[c[0]]+' · '+opening,'',
              '|轮次|尺寸|结局|游戏秒|判断次数|中位毫秒|依次选择|阵亡人员|',
              '|---|---|---|---:|---:|---:|---|---|']
        for j in RUNS:
            for k in SIZES:
                f=data['games'][k][c][j]
                p=HERE/f['file']
                assert data['files'][f['file']]==bench.digest(p)
                r=read(p)
                f['steps']=rounds(r)
                for x,d in zip(f['steps'],r['steps'],strict=True):
                    x.update(ms=d['ms'],tokens=d['tokens'],delay=d['ticks']/10,stop=d['stop'])
                doc.append('| '+' | '.join(['倒序' if j=='R' else '原序 '+j,k,
                    f"[{f['end']}]({f['file']})",str(f['seconds']),str(f['decisions']),
                    f"{f['time']['p50']:.1f}",f['path'],'、'.join(f['dead']) or '无'])+' |')
        doc.append('')
    (HERE/'逐局对照.md').write_text('\n'.join(doc))
    public={k:v for k,v in data.items() if k not in ('versions','files','reader_input')}
    payload=json.dumps(public,ensure_ascii=False,separators=(',',':'),allow_nan=False).replace('</','<\\/')
    template=(PREV/'reader.in').read_text()
    def section(start,end):
        return template[template.index(start):template.index(end,template.index(start))]
    page=((HERE/'reader.in').read_text()
          .replace('##STYLE##',section('<style>','</style>'))
          .replace('##CONTROLS##',section('function game(i)','function heading()')))
    assert page.count('##DATA##')==1
    (HERE/'复盘.html').write_text(page.replace('##DATA##',payload))

if __name__=='__main__':
    import sys
    p=HERE/'summary.json'
    if '--render' not in sys.argv:
        p.write_text(json.dumps(calculate(),ensure_ascii=False,indent=2,allow_nan=False)+'\n')
    if (HERE/'reader.in').is_file():
        publish(read(p))
