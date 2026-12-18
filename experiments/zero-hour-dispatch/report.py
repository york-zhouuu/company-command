"""Offline validation and scorecard. All new numbers come from request-level rows."""
from review import *
from ordering import bundle,TREATMENTS

def ordering():
    folder=OUT/'order'
    cfg=read(folder/'config.json')
    assert cfg['script']==digest(ROOT/'ordering.py')
    env(cfg['engine'],'g4');env(cfg['rr'],'rr')
    trials=lines(folder/'trials.jsonl')
    results={}
    views,keys=fixtures()
    assert len(trials)==48
    for t in TREATMENTS:
        selected=[r for r in trials if r['kind']==t]
        success=[];strict=[];valid_out=[];timely=[];lat=[]
        for r,v,y in zip(selected,views,keys,strict=True):
            assert r['id']==v['id']
            assert r["order"]==bundle(v,t,r["sort"]["probs"])[0]
            assert sorted(r['order'])==sorted(allids(v))
            verify(r['reply'])
            text=r["reply"]["text"]
            valid_out.append(decode(text)!=None)
            strict.append(decode(text)==y['answer'])
            success.append(decode(strip_fence(text))==y['answer'])
            lat.append(r['ms']+DELAY)
            timely.append(success[-1] and lat[-1]<2000)
        results[t]=dict(calls=len(selected)*(1+(t=='rank')),valid=sum(valid_out),strict=sum(strict),answer=sum(success),
                        both=sum(a and b for a,b in zip(success[::2],success[1::2])),timely=sum(timely),
                        p50=round(median(lat)),p95=round(q95(lat)))
    return results

def collect():
    keys=('g2','g4','g12','ibm','nv')
    studykeys=[a+'-'+b for a,b in MODES]+['index-nv','nv-g4']
    d=dict(bursts={k:burst(k)for k in keys},
           selection={k:study(k)for k in studykeys},
           compact={k+'-g4':study(k+'-g4',True) for k in keys},
           dispatch=dispatch(),order=ordering(),chunks=chunks(),split=dispatch(True))
    d['calls']=sum(v['calls']for section in ['bursts','selection','compact','order']for v in d[section].values())+sum(r['calls']for section in ['dispatch','chunks','split']for r in d[section])
    return d

def render(d):
    out=['# 零时第四批 · 本地实测明细','',
         f'本批 {d["calls"]:,} 个请求。一次对八条材料的重排算一个请求。预热和旧批次的请求未计入。时间均为毫秒，模拟提交 80 毫秒，主时限统一按两秒严格小于判断。详见[方法](method.md)。','']
    def table(head,rows):
        out.extend(['| '+' | '.join(head.split())+' |','|'+'---|'*len(head.split())])
        for r in rows:out.append('| '+' | '.join(map(str,r))+' |')
        out.append('')
    def label(tag):
        a,b=tag.split('-')
        return NICK[a]+' → '+NICK[b]
    out.extend(['## 同题质量与并发分开计分','',
      '固定每批四条，36 条新跑的原车站题中，每题只计一次。完整指令看可解析、动作和来源，不在此表扣时间。三选一无来源字段。吞吐量压力测试另列。',''])
    table("模型 任务 输入中位token 输出中位token 合法/36 动作正确/36 动作及所需来源正确/36",
          [(NICK[k],label,*[x[key]['common'][f]for f in ('input','output','valid','right','exact')])
           for key,label in [('command','指令'),('fast','快选')]for k,x in d["bursts"].items()])
    out.extend(['## 突发请求','',
     '每行同一时刻到达，给出整批最后可用时间的中位数、最大值、各请求完成时间的 P95 和限时达标次数。逐条达标按各自解码完成时刻，整批达标按整批返回。每秒数用总请求数除以繁忙时间，未扣正确性，未模拟渲染。峰值为 MLX 峰值分配 GB。',''])
    for key,title in [('command','完整短指令'),('fast','三选一')]:
        out.extend(['### '+title,''])
        table("模型 并发 整批中位 最慢批 单条P95 逐条<2秒 整批<2秒 整批<4秒 每秒请求 峰值GB",
         [(NICK[k],r['n'],r['p50'],r['worst'],r['individual_p95'],f"{r['under2']}/{r['n']*r['repeats']}",
           f"{r['all2']}/{r['repeats']}",f"{r['all4']}/{r['repeats']}",r['rate'],round(r['peak'],2))
             for k,x in d['bursts'].items() for r in x[key]['waves']])
    out.extend(['## 整理与最终判断','',
     '一组 16 题、8 对变化、31 条标注相关的原始材料。去重后的规则对照保留全部八条。整理输出无效时回退全集。遗漏按最终传给班长的材料计算，回退不会漏材料。全选对要求所选集合与人工标注完全一致。判断的原始严格分检查 JSON 和操作码。去围栏分仅额外允许整个对象外有一对 Markdown 代码围栏。其后各列沿用去围栏分。齐证按时还要求未漏标注片段。整理耗时不含班长推理，端到端时间含整理和提交。',''])
    for name,h in [('selection','原始请求'),('compact','只在整理请求末尾补一个格式示例')]:
        out.extend(['### '+h,''])
        table('整理→判断 整理格式/16 全选对/16 漏片段/31 发生遗漏/16 平均保留条数 下游平均token 整理中位 整理平均',
            [(label(k),v['valid'] if not k.startswith('index-') else '—',
              v['exact'] if not k.startswith('index-') else '—',v['missed'],v['loss'],v['kept'],v['dec_input'],v['sort_ms'],v['sort_mean'])
               for k,v in d[name].items()])
        table('整理→判断 原始严格/16 去围栏/16 成对都对/8 按时答对/16 齐证按时/16 超时/16 端到端中位 P95',
            [(label(k),*[v[f] for f in ('strict','answer','both','timely','supported','late','median','p95')])for k,v in d[name].items()])
    out.extend(['### 全部保留的补充对照','',
      '固定 E4B 作为班长，分别只改材料顺序或只加强输出格式说明。重排的 0.6B 模型只负责打分。各组均保留同一批原话。',''])
    base=d['selection']['index-g4']
    table('处理方式 原始严格/16 去围栏/16 成对都对/8 按时答对/16 中位 P95',
        [('按编号',*[base[f] for f in ('strict','answer','both','timely','median','p95')])]+
        [(n,*[d['order'][k][f] for f in ('strict','answer','both','timely','p50','p95')])for k,n in
          [('clock','按原发时刻'),('rank','重排后最相关放最后'),('schema','按编号加单行格式示例')]])
    out.extend(['## 调度中心的混合负载','',
       '每种安排实跑两个 10 秒片段。每段 20 次快选、2 次指令均用 E4B，排队计入期限，同批一起释放。整理是额外的独立工作。下表中超时按两段共 44 次前台请求统计，指令超时是其中的 4 次。末批和忙时各列分别显示两段的数值，末批超过 10000 表示处理延伸到了下一段。',''])
    policies={'fifo':'先到先服务','priority':'前台优先','limited':'拥堵回退索引'}
    table('整理模型 计划每段 调度 两段实际整理 最长前台排队 前台P95 最慢前台 超时/44 指令超时/4 答对且及时/44 末批返回 忙时 峰值GB',
        [(NICK[r['mode']],r['n'],policies[r['policy']],r['sort_calls'],r['max_wait'],r['p95'],r['worst'],
          r['expired'],r['expired_cmd'],r['correct'],' / '.join(map(str,r['last'])),' / '.join(map(str,r['busy'])),round(r['peak'],2))
         for r in d['dispatch']])
    out.extend(['## 调度补测','',
       '同样的片段，E4B 负责两次指挥，重排器每段跑两次。只切换前台快选的模型。每套配置两个片段。',''])
    table('快选执行者 前台P95 最慢前台 超时/44 快选及时且正确/40 全部及时且正确/44',
         [(NICK[r['mode']],r['p95'],r['worst'],r['expired'],r['correct_fast'],r['correct']) for r in d['split']])
    out.extend(['同一瞬间的 30 个 E4B 请求，改变一次释放的批量。两轮的数字用斜线分开，每个时限计数各以 30 人为分母。',''])
    table('任务 分批大小 首组返回 最后一组返回 两秒内返回 两秒内且答对',
        [('指令' if r['kind']=='command'else '快选',r['cap'],*[ ' / '.join(str(x[n]) for x in r['times']) for n in (0,1)],
          ' / '.join(map(str,r['under2'])),' / '.join(map(str,r['right'])))for r in d['chunks']])
    return '\n'.join(out)

if __name__=='__main__':
    if not __debug__:raise RuntimeError("Enable assertions")
    d=collect()
    text=render(d)
    if '--check' in sys.argv:
        assert read(ROOT/'summary.json')==d and (ROOT/'metrics.md').read_text()==text
    else:
        (ROOT/'summary.json').write_text(json.dumps(d,ensure_ascii=False,indent=2)+'\n')
        (ROOT/'metrics.md').write_text(text)
    print("verified",d["calls"])
