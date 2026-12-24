"""Three-size comparison from completed local runs, including the archived 4B baseline."""
import json
from statistics import median
from report import HERE, read, corpus, process, timetable, comparison_page, fmt, stats

SIZES=('0.8','2','4')

def batch_effect(size,cap):
    bursts=read(HERE/'raw'/f'{size}-burst.json')['bursts']
    def selected(b):
        run=next(r for r in bursts if r['b']==b)
        return {r['actor']:(r['ref'],r['choice']) for g in run['batches'] for r in g['results']}
    solo=selected(1)
    together=selected(cap)
    return [dict(seat=a+1,ref=ref,single=pick,batch=together[a][1])
            for a,(ref,pick) in solo.items() if together[a]!=(ref,pick)]

def padded_lengths(size):
    p=read(HERE/'raw'/f'{size}-pressure.json')
    full=[[r['tokens'] for r in b['results']] for b in p['120']['batches']]
    timed=[[] for b in p['live']['batches']]
    for r in p['live']['requests']:
        if 'batch' in r:
            timed[r['batch']].append(r['tokens'])
    def width(rows):
        return sum(max(batch)*len(batch) for batch in rows)/sum(map(len,rows))
    return dict(continuous=width(full),timed=width(timed))

def report(ms,ds):
    pad=ms['0.8']['padded']
    text=['# 战斗员每隔多久能再做一次判断？','',
          '[逐人查看答复和输入](小模型并发.html)　·　[三款统计数据](small-summary.json)　·　[原始记录](raw/)　·　[计时细节](计时口径.md)　·　[此前 4B 与 9B](README.md)','',
          '本机 Apple M5 Pro、48 GiB。0.8B、2B 本轮实测。4B 直接使用同机上轮记录。三款均为官方 T-Decision-1 BF16 权重，按原文件保留 FP32 输出层。各型号单独运行，使用同一组个人材料和选项，同一套 MLX 计算与模拟 X3 调度。','',
          '## 一直排队，等多久再轮到自己？','',
          '每人同时只有一条请求。拿到答复就带下一条请求重新排队，允许迟到。对每个席位的相邻两次返回时刻做差，再汇总所有间隔。120 人每人收到 4 次，统计 360 个间隔。160 人每人收到 3 次，统计 320 个间隔。P95 是 95% 的间隔不超过的时间。','',
          '| 人数 | 模型 | 每批人数 | 每秒全连答复 | 个人间隔中位数 | P95 | 最长 | 吞吐相对 4B |',
          '|---:|---|---:|---:|---:|---:|---:|---:|']
    for n in ('120','160'):
        for k,m in ms.items():
            r=m[n]
            x=r['gap']
            text.append(f"| {n} | {k}B | {r['b']} | {r['throughput']:.2f} | **{x['p50']:.2f} 秒** | {x['p95']:.2f} 秒 | {x['high']:.2f} 秒 | {r['throughput']/ms['4'][n]['throughput']:.2f} 倍 |")
    text+=['','同一个例子，第 61 号席位从 120 人一起发问起算的四次答复时刻。每一行都是一遍独立计时。','']
    for k,d in ds.items():
        text.append(f"- {k}B　"+' → '.join(f"{t:.2f}" for t in d['120']['times'][60])+' 秒')
    live=ms['4']['live']
    need=live['total']/live['window']
    text+=['','## 只给 1 秒，真正拿到多少条仍有效的答复？','',
           f"120 个席位按五场旧战斗的间隔，在 {live['window']} 秒内发出 {live['total']:,} 个请求，平均每秒 {need:.2f} 个。每种场景占 24 个席位，片段结束就接下一段。保留未执行请求，最后一秒发出的请求也可再等到自己的截止时刻。按时仅表示在 1 秒内返回且未被新请求替代，不评价选择是否正确或能否在游戏中落实。",'',
           '| 模型 | 半秒内有效 | 1 秒内有效（含半秒内） | 有效比例 | 每人平均获得 | 最少至最多 | 平均分摊每次 |',
           '|---|---:|---:|---:|---:|---:|---:|']
    for k,m in ms.items():
        r=m['live']; per=r['per_person']
        text.append(f"| {k}B | {r['on_time']}（{100*r['on_time']/r['total']:.1f}%） | {r['ok']} | **{r['pct']:.1f}%** | {per['avg']:.2f} 次 | {per['low']} 至 {per['high']} 次 | {r['person_seconds_per_reply']:.2f} 秒 |")
    text+=['','项目的试验目标是 95% 在 0.5 秒内得到答复。这三档都未达到。每次请求本身的延迟和同一人连续收到两次答复的间隔是两个不同的时间。','',
           f"为什么 0.8B 限时回放每秒的有效答复数可以超过上表的持续排队吞吐？两组输入的到达顺序、批量和长度组合不同。每批按最长一条补齐，0.8B 持续排队平均每条实际计算 {pad['continuous']:.0f} 个位置，限时回放送算的请求平均 {pad['timed']:.0f} 个。限时回放也给最后一秒的请求留了各自的剩余窗口。持续排队的每秒答复数只代表该组负载。"]
    text+=['','均摊用全连 7,200 人秒除以有效答复数。下一表只统计实际观察到的相邻两次有效答复，第一次之前和最后一次之后的等待无法组成完整间隔。答复频繁的席位会贡献更多间隔，因此另列先按人取中位数、再对所有人取中位数的结果。','',
           '| 模型 | 全部相邻间隔中位 / P95（秒） | 按人取中位数（秒） | 最长完整间隔（秒） | 未送算 | 算后失效 |',
           '|---|---:|---:|---:|---:|---:|']
    for k,m in ms.items():
        r=m['live']
        text.append(f"| {k}B | {fmt(r['gap_ok'])} | {r['actor_medians']['p50']:.2f} | {r['gap_ok']['high']:.2f} | {r['total']-r['sent']} | {r['sent']-r['ok']} |")
    text+=['','未送算包含过期、被新请求替代以及按剩余时间预计赶不上的请求。算后失效包括计算期间换了依据和算完时已超期。调度只处理计算，未获得选择的请求没有代选。','',
           '| 输入来源 | 请求数 | 0.8B 有效答复 | 2B 有效答复 | 4B 有效答复 |','|---|---:|---:|---:|---:|']
    for key,title in zip('ABCDY',['突入账房取名册','协同攻占车间','改令转送电池','掩护电台员撤离','西岸货场']):
        vals=[m['live']['by_scene'][key]for m in ms.values()]
        assert len({x['total'] for x in vals})==1
        text.append(f"| {title} | {vals[0]['total']} | "+' | '.join(f"{v['ok']}（{v['pct']:.1f}%）" for v in vals)+' |')
    text+=['','## 同时发出 120 条请求，谁能赶上第一秒？','',
           '这里的 120 条输入从五个场景等额取样。每批量各算一遍，允许迟到以便看到队尾。按原规则，从单批处理时间 P95 不超过 0.5 秒的批量里选总耗时最短的一档（加粗），再用于上面的持续排队。限时回放允许在预计来不及时缩小批量。','',
           '| 模型 | 批量 | 首批（秒） | 半秒内人数 | 首秒内人数 | 末批（秒） |','|---|---:|---:|---:|---:|---:|']
    for k,m in ms.items():
        for b in ('1','2','4','8','16'):
            r=m['burst'][b]
            label=f'**{b}**' if int(b)==m['cap'] else b
            text.append(f"| {k}B | {label} | {r['first']['low']:.3f} | {r['in_half']} | {r['in_one']} | {r['elapsed']:.3f} |")
    text+=['','## 比较边界与记录','',
           '本机模型真实计算，C3 与 X3 尚未接入正式游戏。调度规则与旧版一致，模型返回不改写本次回放的后续时间和战况。计时从个人材料和选项已备好开始，到可以交回应答为止。不计感知、渲染、指挥员规划、信息整理和游戏正式采纳。每档一组，不能把批量间微小差异理解为稳定排名。','',
           '| 模型 | 120 人排队中位（秒） | 本批处理中位（秒） | MLX 峰值（GiB） | 加载两次（秒） | 拼批与单条首选不同 |',
           '|---|---:|---:|---:|---:|---:|']
    for k,m in ms.items():
        r=m['120']
        text.append(f"| {k}B | {r['queue']['p50']:.3f} | {r['service']['p50']:.3f} | {m['peak']:.2f} | {m['meta']['load_s']:.2f} / {m['reloaded']:.2f} | {len(m['choice_delta'])}/120 |")
    text+=['','最后一列使用同步排队中相同的 120 条输入，对照选定批量和逐条运算的首选。不同批量可能产生数值差异，具体位置在统计文件的 choice_delta。速度结果不能推出选择质量等同。','']
    for k,m in ms.items():
        for diff in m['choice_delta']:
            text.append(f"- {k}B　第 {diff['seat']} 号，同一请求逐条计算选了「{diff['solo_action']}」每批 {m['cap']} 人时选了「{diff['batch_action']}」")
    text.append('')
    for k,m in ms.items():
        text.append(f"- {k}B　版本 {m['meta']['revision'][:12]}　[集中请求](raw/{k}-burst.json) · [持续与限时](raw/{k}-pressure.json)")
    text+=['','[原始加载器快照](raw/initial/local_bf.py.txt)用于校对上轮指纹。新加载器扩展了尺寸、权重清单及输出层精度检查，分词和推理计算保持一致。两轮使用同一份 burst.py、pressure.py 和相同来源档案，MLX 及依赖版本相同。沿用[原计时口径](计时口径.md)，新增尺寸参数 0.8、2。用 [small_report.py](small_report.py) 汇总已有记录。']
    return '\n'.join(text)+'\n'

def publish():
    data,sources=corpus()
    choices={ref:list(req['questions']['contact']['criteria']) for group in data.values() for ref,req,_ in group}
    schedule=timetable(sources)
    ms,ds={},{}
    for k in SIZES:
        m,d=process(k,data,sources,schedule)
        m['choice_delta']=batch_effect(k,m['cap'])
        for diff in m['choice_delta']:
            opts=choices[diff['ref']]
            diff.update(solo_action=opts[diff['single']],batch_action=opts[diff['batch']])
        m['padded']=padded_lengths(k)
        medians=[]
        for seat in d['live']:
            ends=[x[3] for x in seat if x[1]=='ok']
            if len(ends)>1:
                medians.append(median(y-x for x,y in zip(ends,ends[1:])))
        m['live']['actor_medians']=stats(medians)
        assert len(medians)==120-m['live']['none']-m['live']['once']
        ms[k],ds[k]=m,d
    for field in ('machine','memory','versions','backend','dtype','head'):
        assert all(m['meta'][field]==ms['4']['meta'][field]for m in ms.values())
    for k,m in ms.items():
        print(k,m['120']['gap']['p50'],m['160']['gap']['p50'],m['live']['pct'],m['choice_delta'])
    (HERE/'小模型并发.md').write_text(report(ms,ds))
    (HERE/'small-summary.json').write_text(json.dumps(ms,ensure_ascii=False,indent=2)+'\n')
    (HERE/'小模型并发.html').write_text(comparison_page(ms,ds,schedule))

if __name__=='__main__':
    publish()
