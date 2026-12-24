"""Read-only aggregation of the local S1 traces. No model required."""
from collections import Counter
from statistics import median, mean
from itertools import pairwise
import json
from pressure import HERE, corpus, job, read, digest, policy, timetable, percentile

def stats(xs):
    if not xs:
        return None
    return dict(count=len(xs),low=min(xs),avg=mean(xs),p50=median(xs),p95=percentile(xs),high=max(xs))

def measure(run,data):
    n=run['n']
    reps=run.get('reps',1)
    times=[[] for _ in range(n)]
    starts=[[] for _ in range(n)]
    queues,compute,tokens,options,first=[],[],[],[],[]
    last=0
    for g in run['batches']:
        assert last<=g['start']<g['finish']
        last=g['finish']
        assert len(g['results'])<=run['b'] and len({r['actor'] for r in g['results']})==len(g['results'])
        for r in g['results']:
            a=r['actor']
            seq=len(times[a])
            assert r.get('arrival',0)==(times[a][-1] if seq else 0)
            assert seq==r.get('seq',0)
            ref,req,t=job(data,n,a,seq)
            assert (ref,t)==(r['ref'],r['tokens'])
            opts=req['questions']['contact']['criteria']
            assert 0<=r['choice']<len(opts)
            if not seq:
                first.append(last)
            queue=g['start']-r.get('arrival',0)
            assert queue>=0
            times[a].append(last)
            starts[a].append(g['start'])
            queues.append(queue)
            compute.append(last-g['start'])
            tokens.append(t)
            options.append(len(opts))
    assert all(len(t)==reps for t in times)
    gaps=[y-x for ts in times for x,y in pairwise(ts)]
    m=dict(n=n,b=run['b'],reps=reps,elapsed=last,throughput=n*reps/last,queue=stats(queues),
           service=stats(compute),tokens=stats(tokens),options=stats(options),first=stats(first),
           gap=stats(gaps),in_half=sum(x<=.5 for x in first),in_one=sum(x<=1 for x in first))
    return m,dict(times=times,starts=starts)

def measure_live(run,events):
    n=run['n']
    batches=run['batches']
    counts=Counter()
    calls=Counter()
    ok=[[] for _ in range(n)]
    trace=[[] for _ in range(n)]
    waits,service,latencies=[],[],[]
    for r,(at,a,j,(ref,req,t)) in zip(run['requests'],events,strict=True):
        assert (at,a,j,ref,t)==tuple(r[k] for k in ('arrival','actor','seq','ref','tokens'))
        status=r['status']
        counts[status]+=1
        start=end=pick=None
        if 'batch' in r:
            group=batches[r['batch']]
            calls[r['batch']]+=1
            start=group['start']
            end=group['finish']
            pick=r['choice']
            assert start>=at and end>=start and 0<=pick<len(req['questions']['contact']['criteria'])
            assert status in {'ok','late','stale'}
            if status=='ok':
                assert end-at<=1
                ok[a].append(end)
                waits.append(start-at)
                service.append(end-start)
                latencies.append(end-at)
        else:
            assert status in {'insufficient_time','expired','superseded'}
        trace[a].append([at,status,start,end,ref,pick])
    for i,group in enumerate(batches):
        assert calls[i]==group['count']
    for rows in trace:
        for (at,status,_,end,*_),nextrow in pairwise(rows):
            if status=='ok':
                assert end<nextrow[0]
    gaps=[b-a for arr in ok for a,b in pairwise(arr)]
    upto=run['window']
    per=[len(ts)for ts in ok]
    no_answer=[max(b-a for a,b in pairwise([0]+[t for t in ts if t<upto]+[upto])) for ts in ok]
    m=dict(window=upto,elapsed=run['elapsed'],n=n,total=len(events),sent=sum(calls.values()),
           counts=dict(counts),pct=100*len(latencies)/len(events),ok=counts['ok'],
           on_time=sum(x<=.5 for x in latencies),queue_ok=stats(waits),service_ok=stats(service),
           delay_ok=stats(latencies),gap_ok=stats(gaps),per_person=stats(per),
           none=per.count(0),once=per.count(1),max_silence_within_window=stats(no_answer),
           person_seconds_per_reply=n*upto/len(latencies),first_wave=sum(row[0][1]=='ok' for row in trace))
    m['by_scene']={}
    for scene in 'ABCDY':
        seats=[rows for rows in trace if rows[0][4].split('-')[1][0]==scene]
        assert len(seats)==n//5
        total=sum(map(len,seats))
        valid=sum(r[1]=='ok' for rows in seats for r in rows)
        m['by_scene'][scene]=dict(total=total,ok=valid,pct=valid/total*100)
    return m,trace

def process(size,data,sources,events):
    base=HERE/'raw'/f'{size}-burst.json'
    b=read(base)
    p=read(HERE/'raw'/f'{size}-pressure.json')
    assert b['source']==sources and p['baseline']==digest(base)
    for f,sha in b['code'].items():
        recorded=HERE/f
        if f=='local_bf.py' and digest(recorded)!=sha:
            recorded=HERE/'raw/initial/local_bf.py.txt'
        assert digest(recorded)==sha, f
    assert p['code']==digest(HERE/'pressure.py')
    assert p['cap']==policy(b['bursts'])[0]
    assert p['meta']['revision']==b['meta']['revision']
    m=dict(meta=b['meta'],peak=max(b['peak'],p['peak'])/2**30,cap=p['cap'],warm=b['warm'],
           costs=p['costs'],reloaded=p['meta']['load_s'],burst={})
    detail=dict(burst={})
    for r in sorted(b['bursts'],key=lambda x:x['b']):
        metrics,stamp=measure(r,data)
        m['burst'][str(r['b'])]=metrics
        detail['burst'][str(r['b'])]=[arr[0] for arr in stamp['times']]
    for key in ['120','160']:
        m[key],detail[key]=measure(p[key],data)
    m['live'],detail['live']=measure_live(p['live'],events)
    return m,detail

def fmt(r):
    return f"{r['p50']:.2f} / {r['p95']:.2f}"

def render(models):
    a,b=models.values()
    out=['# 一个连同时作战，多久能轮到一个人？','',
         '[打开逐人时间线](全连并发.html)　·　[计时口径与脚本](计时口径.md)　·　[原始数据](raw/)　·　[统计量](summary.json)','',
         f"在 Apple M5 Pro 48 GiB 上，120 人持续有新选择且允许一直等，4B 每人约 **{a['120']['gap']['p50']:.1f} 秒**一次，9B 约 **{b['120']['gap']['p50']:.1f} 秒**一次。按 1 秒时限，旧请求会失效，不能保证每人按这个间隔拿到可用答复。",'',
         '测量范围是本机 T-Decision-1 官方 BF16 档推理和独立模拟的 X3 排队。4B 原厂输出层为 FP32。输入用上轮五场战斗每一步的个人叙述和可选动作。C3、X3 尚未接入正式战斗，以下数字止于本地答复可返回本人，不包含命令执行。','',
         '## 1　每个人一直有请求，实际两次收到答复隔多久？','',
         '本项为测出设备容量，允许一直等。每人的上一条答完才发下一条，每次都重新计算。间隔由同一个人相邻两次实际收到答复的时间相减。','',
         '| 模型 | 人数 | 每批 | 每人答复数 | 全连每秒答复 | 个人间隔中位 / P95（秒） | 最长间隔（秒） |','|---|---:|---:|---:|---:|---:|---:|']
    for n in ['120','160']:
        for k,m in models.items():
            r=m[n]
            out.append(f"| {k}B | {n} | {r['b']} | {r['reps']} | {r['throughput']:.2f} | {fmt(r['gap'])} | {r['gap']['high']:.2f} |")
    out+=['','P95 表示 95% 的间隔不超过这个值。120 人统计 360 个同人间隔，160 人统计 320 个。间隔中包含前面其他人占用设备的时间。','',
          f"如果 120 人每人每秒都需要一个全新判断，全连就要每秒得到 120 条答复。按这里的持续吞吐量，需要达到实测 4B 的 {120/a['120']['throughput']:.1f} 倍、9B 的 {120/b['120']['throughput']:.1f} 倍才刚好跟得上。即便平均负荷较低，同一刻出现的大量新情况也会排队。",'',
          '按现有分工，战斗员已经选定往账房走，路上没有出现新的选择，就让引擎继续执行。入口被堵、任务被改、人员受伤导致原计划无法继续时，C3 才可能需要带着此人的新选项重新请求。X3 能取消旧请求、安排先后，不能替没轮到的人选择绕行或停下。','',
          '## 2　如果在第 1 秒就作废，多少请求能拿到答复？','',
          f"120 个席位从同一时刻开始。后续沿用旧战斗发生选择的时间间隔，连续 60 秒产生 {a['live']['total']:,} 个请求，平均每秒 {a['live']['total']/60:.1f} 个。这是一种高负载假设。两种模型的到达时间、原话和候选完全相同。",'',
          '| 模型 | 半秒内 | 1 秒内且未被替代 | 有效比例 | 未送算 | 算后作废 | 平均每席位收到 | 最少 / 最多 |','|---|---:|---:|---:|---:|---:|---:|---:|']
    for k,m in models.items():
        r=m['live']
        out.append(f"| {k}B | {r['on_time']} | {r['ok']} | {r['pct']:.1f}% | {r['total']-r['sent']} | {r['sent']-r['ok']} | {r['per_person']['avg']:.2f} | {r['per_person']['low']} / {r['per_person']['high']} |")
    out+=['','用全连的 7,200 人秒除以有效答复总数，得到每条答复平均占用多少人秒。所有席位都参与均摊，包括零答复的席位。实际相邻间隔只统计至少拿到两条的席位，观察窗口前后的间隔无法计入。','',
          '| 模型 | 均摊每次（秒） | 实际相邻有效答复中位 / P95（秒） | 可统计间隔的席位 | 零答复席位 | 仅 1 次 |','|---|---:|---:|---:|---:|---:|']
    for k,m in models.items():
        r=m['live']
        out.append(f"| {k}B | {r['person_seconds_per_reply']:.2f} | {fmt(r['gap_ok'])} | {120-r['none']-r['once']} | {r['none']} | {r['once']} |")
    out+=['','再按旧战斗片段分开看。每类持续占用 24 个席位，触发节奏、重复片段和队列次序都会影响分配。下表只衡量及时性。','',
          '| 输入来源 | 请求数 | 4B 有效答复 | 9B 有效答复 |','|---|---:|---:|---:|']
    for key,title in zip('ABCDY',['突入账房取名册','协同攻占车间','改令转送电池','掩护电台员撤离','西岸货场']):
        x,y=(v['live']['by_scene'][key] for v in (a,b))
        assert x['total']==y['total']
        out.append(f"| {title} | {x['total']} | {x['ok']}（{x['pct']:.1f}%） | {y['ok']}（{y['pct']:.1f}%） |")
    out+=['','限时有效仅检查时限和新请求替代。没有测正式游戏是否仍允许采取行动。即使模型迟到，已经获准的持续动作也有自己的执行过程，未收到选择不等于全员静止。','',
          '## 3　同一瞬间 120 人都遇到岔路，谁能及时得到答复？','',
          '每一行重放同一批 120 条请求一次，超过时限也让设备算完，便于看清队尾。加粗行为持续压力所用批量。','',
          '| 模型 | 每批 | 首批（秒） | 0.5 秒内人数 | 1 秒内人数 | 返回中位 / P95（秒） | 最后返回（秒） |','|---|---:|---:|---:|---:|---:|---:|']
    for k,m in models.items():
        for key,r in m['burst'].items():
            label=f'**{k}B**' if int(key)==m['cap'] else k+'B'
            out.append(f"| {label} | {key} | {r['first']['low']:.3f} | {r['in_half']} | {r['in_one']} | {fmt(r['first'])} | {r['elapsed']:.2f} |")
    out+=['','每批越大，首个战斗员也要等同批其他输入一起算完。持续压力选用能把单批 P95 控制在 0.5 秒以内、清空这 120 条最快的一档。排队后仍可能超时。','',
          '## 本机与输入','']
    r=a['burst']['1']
    out+=[f"- 同步 120 条输入为 {r['tokens']['low']} 至 {r['tokens']['high']} tokens，中位 {r['tokens']['p50']:.0f}。完整保留选项，不生成解释。输入更长时不能直接套用本表。"]
    for k,m in models.items():
        meta=m['meta']
        r=m['120']
        out+=[f"- {k}B 版本 \`{meta['revision'][:12]}\`。两次加载为 {meta['load_s']:.2f}、{m['reloaded']:.2f} 秒，MLX 峰值 {m['peak']:.2f} GiB。120 人连续请求时，排队中位 {r['queue']['p50']:.2f} 秒，进入本批到返回中位 {r['service']['p50']:.3f} 秒。预热逐条与拼批首选一致 {sum(x['same'] for x in m['warm'])}/30 次，最大选项概率绝对偏差 {max(x['delta'] for x in m['warm']):.4f}。"]
    out+=[f"- MLX {a['meta']['versions']['mlx']}，MLX-LM {a['meta']['versions']['mlx-lm']}。两种尺寸轮流独占本次推理工作，没有把排长规划、记忆整理、游戏渲染计入。首次加载时间与热机数字分开。每个配置只在这台机器测一组，批量间的小差距不构成稳定排名。"]
    return '\n'.join(out)+'\n'

def comparison_page(models,details,schedule):
    inputs={ref:[obj['state'],list(obj['questions']['contact']['criteria'])] for _,_,_,(ref,obj,_) in schedule}
    packed=json.dumps(dict(m=models,d=details,inputs=inputs),ensure_ascii=False,separators=(',',':')).replace('</','<\\/')
    return (HERE/'view.in').read_text().replace('/*DATA*/',packed)

def publish():
    data,sources=corpus()
    schedule=timetable(sources)
    models,details={},{}
    for k in ['4','9']:
        models[k],details[k]=process(k,data,sources,schedule)
    (HERE/'summary.json').write_text(json.dumps(models,ensure_ascii=False,indent=2)+'\n')
    (HERE/'README.md').write_text(render(models))
    page=comparison_page(models,details,schedule)
    (HERE/'全连并发.html').write_text(page)

if __name__=='__main__':
    publish()
