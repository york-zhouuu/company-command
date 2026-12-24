"""Describe observed results and the conditions where they apply."""
from analyze import *
s=json.loads(Path('summary.json').read_text())
keys=['gpu','ane','dual']
names=['GPU','ANE + CPU','GPU 与 ANE 分流']
g,a,d=[s[k] for k in keys]
def lines(fn):
    return '\n'.join(fn(n,s[k]) for k,n in zip(keys,names))
def rounds(n,z):
    times=[r['gaps']['median'] for r in z['runs']]
    return f"|{n}|{z['hz']:.2f}|{z['gaps']['median']:.2f} 秒|{z['gaps']['p95']:.2f} 秒|{min(times):.2f}–{max(times):.2f} 秒|"
def replay(n,z):
    x,y=z['replays']
    return f"|{n}|{x['counts']['ok']:,}|{y['counts']['ok']:,}|{z['percent']:.1f}%|{z['response']['median']:.3f} 秒|{z['response']['p95']:.3f} 秒|{z['delivered_gaps']['median']:.2f} 秒|{z['delivered_gaps']['p95']:.2f} 秒|"
def burst(n,z):
    return f"|{n}|{z['burst']['first_second']} 人|{z['burst']['finish']:.2f} 秒|"
def watts(n,z):
    w=z['avg_system_watts']
    return f"|{n}|{w['ANE']:.2f} W|{w['GPU']:.2f} W|{w['CPU Energy']:.2f} W|"
def timing(n,z):
    return f"|{n}|"+'|'.join(f"{r['gaps']['median']:.3f}" for r in z['runs'])+'|'
def answered(n,z):
    return f"|{n}|"+'|'.join(f"{r['valid_pct']:.2f}% / {r['response']['median']:.3f} 秒" for r in z['replays'])+'|'
def when(n,z):
    r=read(keys[names.index(n)])['closed'][0]
    return f"|{n}|"+'|'.join(f"{end(b):.2f} 秒" for b in r['batches'] if any(v['actor']==60 for v in b['results']))+'|'
print('gain',100*(d['hz']/g['hz']-1),100*(1-d['gaps']['median']/g['gaps']['median']),d['percent']-g['percent'])
Path('README.md').write_text(f"""# OneJev 1.6 0.8B 在 M5 Pro 上的 120 人决策并发

**能用 ANE 分担计算。** 120 人始终排队时，GPU 每人约 {g['gaps']['median']:.2f} 秒收到一次新选择，ANE 加 CPU 约 {a['gaps']['median']:.2f} 秒，协同推理约 {d['gaps']['median']:.2f} 秒。协同相对 GPU 的全连吞吐增加 {100*(d['hz']/g['hz']-1):.1f}%。在本机、这组输入和这套调度下，适合用 GPU 做主力，ANE 分流积压的请求。全连每人每秒都重选一次需要 120 次/秒，本次协同达到该需求的 {100*d['hz']/120:.1f}%。

[汇总统计](summary.json) · [逐人回放数据](people.csv) · [第 1 轮逐题选择](choices.csv) · [原始记录](raw/) · [本机环境和计时字段](环境.md) · [上次的 120 人口径](../company-onejev/约定.md)

## 120 人都需要连续判断

每位战斗员拿到自己的答复就重新排到队尾，同一人最多一条未答。每轮每人拿到 4 次决定，连续 6 轮，每个方案实算 2,880 个请求。用每人相邻答复时间直接相减，共 2,160 个间隔，不跨轮相减。下表的 P95 表示 95% 的间隔不超过这个数。吞吐按总次数除以这六轮总用时统计。

|计算方式|全连每秒决定数|个人间隔中位数|间隔 P95|各轮中位数范围|
|---|---:|---:|---:|---:|
{lines(rounds)}

同一个第 61 号战斗员在第 1 轮从开始到收到选择的时刻如下。第 1 轮协同最快，后几轮减速，应按全部六轮判断。

|计算方式|第一次|第二次|第三次|第四次|
|---|---:|---:|---:|---:|
{lines(when)}

各轮的个人间隔中位数，单位为秒。

|计算方式|第 1 轮|第 2 轮|第 3 轮|第 4 轮|第 5 轮|第 6 轮|
|---|---:|---:|---:|---:|---:|---:|
{lines(timing)}

## 按战斗节奏发出请求

沿用旧档案 136 局中五类战斗的个人材料和选择菜单。每遍回放按同一条 60 秒时间表发出 3,344 个请求，来自 120 人，平均每秒 55.73 个，第一刻同时来 120 个。每条只在 1 秒内有效，同一人的新情况可使旧请求失效。调度先处理快到期者，同期限优先照顾更久没拿到答复的人。剩余时间不足以完成时可以不再开算。这些都计入未交付。回放中每次都会重新推理，答案不影响后续请求时间和内容。

|计算方式|第一遍有效|第二遍有效|合计有效率|单次等待中位数|等待 P95|有效决定间隔中位数|间隔 P95|
|---|---:|---:|---:|---:|---:|---:|---:|
{lines(replay)}

**单次等待**从个人提出请求到选择可交还本人，统计按时且仍然有效的答复，需结合有效率看。**有效决定间隔**从上一次有效答复到下一次，包含角色继续执行既有行动、无需重选的时间。因此能很快回答一个问题，和每个战斗员隔多久收到新决定，是两件事。

两遍合计 6,688 条请求。GPU 有 {g['missed']:,} 条没能交付，协同有 {d['missed']:,} 条，协同多交付 {d['valid']-g['valid']:,} 条。协同两遍分别通过 ANE 路径交付 {d['replays'][0]['lanes']['ane']:,} 和 {d['replays'][1]['lanes']['ane']:,} 条。各遍有效率与单次等待中位数如下。

|计算方式|第一遍|第二遍|
|---|---:|---:|
{lines(answered)}

## 同一时刻都要答案

独立突发场景只发一批 120 人请求，保留所有迟到的选择以量出处理完毕的时间。此处的输入来自持续排队的首轮，和上面的战斗回放开局输入有差别。GPU 试过 8、16、4、2、1 人一批，按上次规则从单批 P95 不超过 0.5 秒的配置中选清空最快的 4 人一批。ANE 图固定一次一人。协同沿用两边的规格。

|计算方式|头 1 秒已答复|全部 120 人完成|
|---|---:|---:|
{lines(burst)}

## 计算到底发生在哪里

- 机器为 Apple M5 Pro，16 核 GPU，48 GiB 统一内存，macOS 26.4。OneJev 1.6 0.8B 来自 OmniJev，修订号 `8125a8bede3b1ef65e179a14cf0d44c2bc5d2df4`。三路都核对同一份原始权重和分词模板的 SHA-256。使用个人文本与选项，176–338 token，不截断。读最后一个有效位置的候选字母分数，每次返回一个选项。各行独立，完整重算。
- **GPU** 用 MLX 0.32.5、MLX-LM 0.32.2，原生 BF16 权重。批内右补齐，标签读出为 FP32。
- **ANE + CPU** 从同一份 BF16 权重导出固定宽度 352 的 FP16 Core ML 子图。按照 [Apple 的 Transformer 部署说明](https://machinelearning.apple.com/research/neural-engine-transformers) 用通道优先布局和 1×1 卷积承接投影与前馈计算。用 [CPU 与神经网络引擎模式](https://developer.apple.com/documentation/coreml/mlcomputeunits/cpuandneuralengine) 排除 Core ML 使用 GPU。CPU 负责分词、查嵌入、18 层门控递推和 6 层全注意力的核心运算、最终归一化与打分。每条请求执行全部 24 层，分成 25 次 Core ML 调用。平均每条 Core ML 调用合计 {a['avg_ms_parts'][1]:.1f} 毫秒，CPU 注意力部分合计 {a['avg_ms_parts'][2]:.1f} 毫秒，另有前后处理。数字仅代表这个实现。
- **协同** 两份模型同时常驻，各有一个工作线程，从同一等待队列领取不同人的完整请求。没有对同一题投两票，也没有把同一人的一次前向拆给两个设备。六轮中 GPU 完成 {d['lanes']['gpu']:,} 条，ANE 路径完成 {d['lanes']['ane']:,} 条。两个线程同时处理请求的时间占总计时的 {d['overlap_pct']:.1f}%，这个比率包含 CPU 计算，不能直接当作芯片利用率。
- [Core ML 计算计划](raw/compute-plan.json) 把 138 个投影卷积全部列为优先放在 ANE。另以本机 IOReport 的 Energy Model 计数记录实际运行期间的整机能耗变化。下表是六轮满载时累计能量除以累计时间。它能佐证 ANE 确实工作，不能凭它断言每个算子实际落点或推算进程独占功耗。桌面等其他程序也可能使用 GPU。

|计算方式|ANE 通道|GPU 通道|CPU 通道|
|---|---:|---:|---:|
{lines(watts)}

## 选择一致性与范围

第 1 轮 480 个配对请求包含 288 个不同的档案步骤。GPU 与 ANE 路径有 {a['same'][0]} 次选择相同，{480-a['same'][0]} 次不同。两种数值精度、算子实现与补齐方式有差别。六轮协同与首轮 GPU 的一致次数分别为 {'、'.join(map(str,d['same']))}。这只能说明两条路径是否返回同一个选项，没有正确答案标签。逐题表中的 actor 和 sequence 从 0 开始，表内 A、B 等字母对应当次菜单顺序。逐人回放表中的 person 从 1 开始。

第一轮组依次运行 GPU、ANE、协同。第二轮组依次运行协同、ANE、GPU，第二组保持两份模型已加载，单路测量时另一份闲置。每组每种方式各跑三轮连续排队与一遍限时回放。协同使用两个异步工作线程，单路沿用原调度器，限时回放还会受拼批、剩余时间和新请求替换影响。差异是整套推理方式的实测结果。没有单独定位速度波动的原因。

计时包含排队、分词、拼批、模型前向、取回结果和映射选项，排除转换、模型加载与预热。没有启动游戏或训练，没有包含引擎构建个人感知、角色采纳、执行、画面渲染和其他模型同时工作的负载。以上数字只代表这台电脑上的独立推理回放。

[转换](graphs.py) · [CPU 与 Core ML 运算](native.mm) · [单路计时](bench.py) · [协同调度](dual.py) · [反序运行](repeat.py) · [合并统计](combine.py)
""")
