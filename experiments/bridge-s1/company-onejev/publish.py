"""Aggregate measured arrival and completion times, checking identities before pairing."""
from collections import Counter
from itertools import pairwise
from statistics import median
import csv,json
from run import KEYS,HERE,SHARED,RAW,files,read,digest,workload,annotate,pressure
from report import measure,measure_live,stats
from unittest.mock import patch
import small_report

def analyze(key,original,sources,schedule):
    base=RAW/f'{key}-burst.json'
    run=RAW/f'{key}-pressure.json'
    b=read(base)
    p=read(run)
    assert sources==b['source'] and files(key)==b['code']==p['code']
    assert p['baseline']==digest(base)
    assert p['cap']==pressure.policy(b['bursts'])[0]
    assert b['meta']['revision']==p['meta']['revision']
    data,events=annotate(original,schedule,b['lengths'])
    m=dict(meta=b['meta'],cap=p['cap'],peak=max(b['peak'],p['peak'])/(2**30),warm=b['warm'],
           costs=p['costs'],reloaded=p['meta']['load_s'],burst={},files={f.name:digest(f) for f in [base,run]})
    detail=dict(burst={})
    for r in sorted(b['bursts'],key=lambda x:x['b']):
        metrics,stamp=measure(r,data)
        m['burst'][str(r['b'])]=metrics
        detail['burst'][str(r['b'])]=[arr[0] for arr in stamp['times']]
    people={}
    for n in ['120','160']:
        z,info=measure(p[n],data)
        assert z['gap']['count']==(360 if n=='120' else 320)
        z['actor_medians']=stats([median(y-x for x,y in pairwise(ts))for ts in info['times']])
        z['seat61_s']=info['times'][60]
        m[n],detail[n]=z,info
        people[n]=info['times']
    r,trace=measure_live(p['live'],events)
    detail['live']=trace
    per=[]
    for a,seat in enumerate(trace):
        done=[x[3] for x in seat if x[1]=='ok']
        gaps=[y-x for x,y in pairwise(done)]
        per.append(dict(actor=a+1,requests=len(seat),valid=len(done),completions=done,
                        median=median(gaps) if gaps else None,longest=max(gaps,default=None)))
    r['actor_medians']=stats([v['median'] for v in per if v['median'] is not None])
    assert r['actor_medians']['count']==120-r['none']-r['once']
    r['half_pct']=r['on_time']/r['total']*100
    r['seat61']=per[60]
    r['tokens_sent']=stats([q['tokens'] for q in p['live']['requests']if 'batch' in q])
    r['tokens_requested']=stats([q['tokens'] for q in p['live']['requests']])
    r['batch_sizes']=dict(Counter(group['count'] for group in p['live']['batches']))
    m['live']=r
    people['timed']=per
    with patch.object(small_report,'HERE',HERE):
        m['padded']=small_report.padded_lengths(key)
        m['choice_delta']=small_report.batch_effect(key,m['cap'])
    names={ref:list(obj['questions']['contact']['criteria']) for pool in data.values()for ref,obj,_ in pool}
    for d in m['choice_delta']:
        options=names[d['ref']]
        d.update(single_text=options[d['single']],batch_text=options[d['batch']])
    return m,detail,people

def viewer(ms,ds,events):
    inputs={ref:[obj['state'],list(obj['questions']['contact']['criteria'])] for _,_,_,(ref,obj,_) in events}
    view=(SHARED/'view.in').read_text()
    view=view[:view.index("if(m['0.8'])")]+view[view.index('const scaleMax='):]
    view=view.replace('T-Decision-1','OneJev 1.6 与 T-Decision-1 · 0.8B')
    view=view.replace('4B 输出层按原厂权重保留 FP32。','两者均为原生 BF16 档，使用各自的模板和选项评分。')
    view=view.replace('./计时口径.md','./约定.md')
    view=view.replace("Object.keys(m).sort((a,b)=>Number(a)-Number(b))","Object.keys(m), label={one:'OneJev 1.6',td:'T-Decision-1'}")
    view=view.replace("k+'B", "label[k]+'").replace("['4'].live","[keys[0]].live")
    view=view.replace('max="25"','max="4"').replace('data-t="5">5 秒','data-t="2">2 秒').replace('data-t="25"','data-t="4"')
    view=view.replace('下方为两次答复间隔的中位数。','下方为两次答复间隔的中位数。两款模型依次运行，独立计时。')
    view=view.replace('相邻有效答复间隔中位数 ', "按人计算的典型间隔 '+fixed(r.actor_medians.p50)+' 秒<br>全部相邻有效答复间隔中位数 ")
    view=view.replace('每人平均收到 ', "半秒内有效 '+r.on_time+' 次（'+fixed(r.half_pct,1)+'%）<br>有效请求从发出到收到的中位用时 '+fixed(r.delay_ok.p50,3)+' 秒<br>每人平均收到 ")
    view=view.replace('一直打仗不等于每秒提问。','典型间隔先对每人取中位数，再对 120 人取中位数。')
    view=view.replace('一格代表一个人。','一格代表一个人。这里从同时发问开始计时，和同一人前后两次收到答复的间隔分开统计。')
    view=view.replace('完整统计</a>', '完整统计</a>　·　<a href="./逐人间隔.csv">逐人数据</a>')
    assert all(x['elapsed']<=4 for m in ms.values()for x in m['burst'].values())
    assert "['4']" not in view and "k+'B" not in view
    packed=json.dumps(dict(m=ms,d=ds,inputs=inputs),ensure_ascii=False,separators=(',',':'),allow_nan=False)
    return view.replace('/*DATA*/',packed.replace('</','<\\/'))

def main():
    data,sources,events=workload()
    ms,ds,actors={},{},{}
    for k in KEYS:
        ms[k],ds[k],actors[k]=analyze(k,data,sources,events)
    for field in ('machine','memory','versions','backend','dtype'):
        assert ms['one']['meta'][field]==ms['td']['meta'][field]
    for a,b in zip(ds['one']['live'],ds['td']['live'],strict=True):
        assert [(x[0],x[4])for x in a]==[(x[0],x[4])for x in b]
    for stem,content in [('summary',ms),('people',actors)]:
        (HERE/(stem+'.json')).write_text(json.dumps(content,ensure_ascii=False,allow_nan=False,indent=2)+'\n')
    (HERE/'全连并发.html').write_text(viewer(ms,ds,events))
    with (HERE/'逐人间隔.csv').open('w',encoding='utf-8-sig',newline='') as f:
        writer=csv.writer(f)
        writer.writerow(['模型','人数','负载','席位','提出次数','收到次数','间隔中位秒','最长间隔秒','收到答复的秒数'])
        for k in KEYS:
            name=ms[k]['meta']['repo']
            for n in ('120','160'):
                for a,ts in enumerate(actors[k][n],1):
                    gaps=[y-x for x,y in pairwise(ts)]
                    writer.writerow([name,n,'连续排队',a,len(ts),len(ts),round(median(gaps),4),round(max(gaps),4),
                                     ' → '.join(f'{x:.4f}' for x in ts)])
            for item in actors[k]['timed']:
                writer.writerow([name,120,'限时有效',item['actor'],item['requests'],item['valid'],
                                 *[round(item[i],4) if item[i] is not None else '' for i in ('median','longest')],
                                 ' → '.join(f'{x:.4f}' for x in item['completions'])])
    for k,m in ms.items():
        print(k,m['cap'],m['120']['gap'],m['160']['gap'],m['live']['pct'],len(m['choice_delta']))

if __name__=='__main__':
    main()
