"""Check simultaneous exchanges and trace every wound and death to its source."""
from analyze import inspect, ROOT, OUT, ranks, Counter, dump, menu_events

def side(name):
    return int(name.startswith('敌'))
def validate(r):
    hp={}
    timeline=[]
    shots=0
    for step in r['events']:
        at=step['at']
        incoming={}
        for s in step['shots']:
            a,b=s['by'],s['to']
            assert hp.get(a,2)>0 and hp.get(b,2)>0 and side(a)!=side(b)
            incoming.setdefault(b,[]).append(a)
            shots+=1
        assert len(incoming)==len(step['losses'])
        for d in step['losses']:
            who=d['id']
            assert incoming.pop(who)==d['by']
            hp[who]=max(0,hp.get(who,2)-len(d['by']))
            assert hp[who]==d['hp']
            timeline.append(f"{at/1e6:.1f} 秒　{'、'.join(d['by'])} → {who}"+(' 负伤' if hp[who] else ' 阵亡'))
        assert not incoming
    out=r['result']
    for k,h in [('down',0),('hurt',1)]:
        assert [sum(side(w)==s and v==h for w,v in hp.items()) for s in (0,1)]==out[k]
    assert min(out['down'])>0 and out['held']==(not any(out['crossed']))
    return shots,timeline

def outcome(r):
    out=r['result']
    lanes='、'.join(lane for lane,flag in zip(['北桥','南桥'],out['crossed']) if flag)
    return (lanes+'被突破' if lanes else '两桥守住')+'，我方与敌方分别阵亡 %d、%d 人，负伤存活 %d、%d 人'%tuple(out['down']+out['hurt'])
def distribution(r):
    frames=r['frames']
    events=list(menu_events(r))
    return dict(frames=len(frames),sources=dict(Counter(e[3] for e in r['entries'])),
        delayed=sum(e[1]!=e[2] for e in r['entries']),
        sound_only=sum(bool(f['heard']) and all(i[3]!='视觉' for i in f['brief']) for f in frames),
        choices=dict(Counter(len(f['order'])for f,*_ in events)),
        added=sum(len(add) for _,_,add,_ in events),removed=sum(len(rem) for _,_,_,rem in events),
        span_us=ranks([f['at']-min(e[1]for e in f['brief']) for f,*_ in events if len(f['order'])>=2])
            if any(len(f['order'])>=2 for f,*_ in events) else None)

def main():
    a,k,q=inspect(ROOT/'golden')
    b,l,u=inspect(ROOT/'paired')
    report=['# 双桥逐局复盘','',
       '以下都是引擎原规则局。守方需守住两座桥，攻方只要一处越线就能突破。北桥的林川是本轮唯一取样人。模型未介入交火。各局编号与题目出处相连，时间从开局起算。','',
       '每帧先移动，再同步交火。同帧遭致命命中的人仍可能已经开火。每人初始两点生命，每个命中扣一点。负伤会增加 0.5 秒准备时间，后续射击间隔从 2.6 秒变为 3.6 秒，可移动者的步长由 1.8 降至 1.15。阵亡清空目标并停止行动。审计逐条匹配射手、目标、同帧命中和剩余生命，核对阵亡后不再开火或被射击，以及终局双方负伤存活和阵亡人数。','',
       '## 原版操作对照','',
       '| 局号 | 操作 | 结局 |','| --- | --- | --- |']
    for name,move in [('00-hold','未调预备队'),('00-north5','5 秒增援北桥'),('00-south5','5 秒增援南桥'),
                      ('00-north11','11 秒增援北桥'),('11-south5','主攻与观察均为南桥，5 秒增援南桥')]:
        report.append('| '+name+' | '+move+' | '+outcome(a['stock/'+name])+' |')
    report+=['','前四局的主攻与观察均在北桥。不增援时方原在 13.0 秒阵亡，改为 5 秒增援北桥时方原活到结局。两局中林川均阵亡，致命一击来自不同对象。','',
             '## 全部交火记录','',
             'stock 是原版，其他为初始布阵对照。每局列全体中弹事件，箭头前为射手。压缩轨迹中还保留每一枪的位置和个人记忆条目。','']
    dist={}
    for tag,r in (a|b).items():
        shots,hits=validate(r)
        dist[tag]=distribution(r)|dict(shots=shots)
        c=r['config']
        move='不增援' if c['lane']<0 else ('%.1f 秒增援'%(c['send']/1e6))+['北桥','南桥'][int(c['lane'])]
        report+=['### '+tag,'','主攻%s，观察%s，%s。'%(*[['北桥','南桥'][int(c[x])] for x in ['main','watch']],move)+
            outcome(r)+'。共 %d 枪。'%shots,'']+['- '+line for line in hits]+['']
    (ROOT/'战斗复盘.md').write_text('\n'.join(report))
    dump(OUT/'traces.json',dist)
    print(len(dist),'runs checked',sum(v['shots'] for v in dist.values()),'shots')
    for field in ('delayed','sound_only','added','removed'):
        print(field,sum(dist[i][field] for i in a))
    print('primary choices',sum((Counter(dist[i]['choices'])for i in a),Counter()))
    print('primary time',ranks([v['history_us']/1e6 for v in k.values()]))
if __name__=='__main__':main()
