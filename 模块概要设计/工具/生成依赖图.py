"""从模块评审稿生成消费方索引和可独立打开的依赖图。仅用 Python 标准库。"""
from collections import Counter, defaultdict
from pathlib import Path
import argparse
import json
import re

ROOT = Path(__file__).resolve().parent.parent
SOURCE = ROOT / '模块概要设计.md'
TEMPLATE = ROOT / '工具' / '依赖图模板.html'
ATLAS = ROOT.parent / '游戏架构图谱.html'
OUTPUT = ROOT / '模块依赖图.html'
EXTERNAL = {'玩家', '设备', '内容制作', '推理后端'}
TYPES = {'事实', '视图', '提议', '存取', '支撑', '外部'}


def require(ok, reason):
    if not ok:
        raise ValueError(reason)


def fields(row, n):
    xs = [s.strip() for s in row.strip('|').split('|')]
    require(len(xs) == n and all(xs), '检查表格内容 ' + row)
    return xs


def evidence(value):
    if value == '—':
        return None
    link = re.fullmatch(r'\[([^\]]+)\]\((\.\./[^)]+)\)', value)
    require(link and (ROOT / link[2]).is_file(), '找不到进度依据 '+value)
    return dict(title=link[1], url=link[2])


def read_plan(doc, cards):
    plan = doc.split('## 开发分期\n', 1)[1].split('\n## A ·', 1)[0]
    stamp = re.search(r'^\*\*进度快照\*\*　(.+)$', plan, re.M)[1]
    records = {name:evidence(link) for name,link in
               re.findall(r'^\*\*(第.+?期)验收记录\*\*　(.+)$',plan,re.M)}
    phases, assigned, reported = [], set(), set()
    for line in re.findall(r'^\| 第.+期 \| .+\|$', plan, re.M):
        label, name, main, support, goal, case = fields(line, 6)
        require(label not in [p['label'] for p in phases], '期次重复 '+label)
        phase = dict(label=label, name=name, main=main.split(), goal=goal, case=case, record=records.get(label),
                     support=[] if support=='—' else support.split())
        for role in ['main', 'support']:
            for code in phase[role]:
                require(code in cards and code not in assigned, '模块重复排期或编号未知 '+code)
                cards[code].update(phase=len(phases), role=role)
                assigned.add(code)
        phases.append(phase)
    for line in re.findall(r'^\| [A-Z]\d+ \| .+\|$', plan, re.M):
        code, state, implemented, remaining, ref = fields(line, 5)
        require(code in cards and code not in reported, '重复或未知模块进度 '+code)
        require(state in {'已完成', '主干已接通', '部分实现', '待开发'}, '未知进度 '+line)
        require((implemented == '—') == (state == '待开发'), '已实现范围与状态不符 '+code)
        require((remaining == '—') == (state == '已完成'), '未完成必须列出缺口，存在缺口不得标为已完成 '+code)
        link = evidence(ref)
        require(link or state=='待开发', '缺少依据 '+code)
        cards[code].update(state=state, implemented='' if implemented=='—' else implemented,
                           remaining='' if remaining=='—' else remaining, ref=link)
        reported.add(code)
    require(assigned==cards.keys(), '缺少期次 '+str(cards.keys()-assigned))
    require(reported==cards.keys(), '缺少进度 '+str(cards.keys()-reported))
    return dict(phases=phases, stamp=stamp)


def parse(doc):
    raw = re.search(r'^const raw=(.+)$', ATLAS.read_text(), re.M)
    require(raw, '原图数据入口变化，请检查图 02')
    ref = {r.split('|')[0]: r.split('|')[1] for r in json.loads(raw[1]).splitlines()}
    additions = {'D5':'任务与承诺管理', 'X3':'模型推理与算力调度',
                 'C5':'人物心理与恢复', 'E5':'装备与维护'}
    require(len(ref)==37 and not ref.keys() & additions.keys(), '检查图 02 与新增模块编号')
    ref.update(additions)
    head, issues = doc.split('## 待讨论清单\n', 1)
    groups = dict(re.findall(r'^## ([A-Z]) · (.+)$', head, re.M))
    cards, facts, incoming, seen = {}, [], defaultdict(list), set()
    blocks = re.split(r'^### ([A-Z]\d+) (.+)\n', head, flags=re.M)
    for code, title, body in zip(blocks[1::3], blocks[2::3], blocks[3::3]):
        require(code not in cards and code[0] in groups, code)
        data = dict(re.findall(r'^\*\*(.+?)\*\*　(.+)$', body, re.M))
        require(set(data) == {'职责','写入权','禁止覆盖','消费','改动示例','复查路径','验收','应保持'}, code+' 检查模块小标题')
        cards[code] = dict(k=code, name=title, purpose=data['职责'], write=data['写入权'],
                           deny=data['禁止覆盖'], change=data['改动示例'], path=data['复查路径'].split(' → '),
                           expect=data['验收'], stable=data['应保持'])
        for row in re.findall(r'^\| .+\|$', body, re.M)[2:]:
            kind, product, users, note = fields(row, 4)
            require(kind in TYPES and product not in seen, code+' 重复交付物或类型不明 '+product)
            seen.add(product)
            dests = users.split()
            require(len(set(dests)) == len(dests), '使用方重复 '+row)
            for dest in dests:
                require(dest in (EXTERNAL if kind == '外部' else set(ref)|EXTERNAL) and dest != code, row)
                a,b = (dest,code) if kind=='外部' else (code,dest)
                facts.append([a,b,product,kind,note])
                incoming[b].append((a,product))
    require({k:v['name'] for k,v in cards.items()}==ref, '编号或名称与原图及已批准的扩展不符')
    edges = {(a,b) for a,b,*_ in facts}
    for a,b in [('A1','D1'),('D1','D5'),('D5','B1'),('D3','D5'),('B1','D5'),
                ('X1','X3'),('X3','推理后端'),('推理后端','X3'),('D4','E1'),('E1','X3'),
                ('B2','C5'),('C5','B3'),('C5','E2'),('E2','C5'),('C2','C5'),
                ('H3','E5'),('E5','E2'),('E2','E5'),('E3','E5'),('E5','D2'),
                ('C5','X2'),('E5','X2'),('E1','X1'),('X2','E1')]:
        require((a,b) in edges, f'缺少独立模块交接 {a} → {b}')
    for user in ['B3','C1','C3']:
        require((user,'X3') in edges and ('X3',user) in edges, '检查调度往返 '+user)
    for a,b in [('A1','B1'),('D3','A1'),('D1','A1'),('X1','推理后端'),('推理后端','X1'),
                ('C5','C3'),('C5','B4'),('E5','B4'),('H3','H4')]:
        require((a,b) not in edges, f'仍有旧职责路径 {a} → {b}')
    for code, item in cards.items():
        require(incoming[code] and any(a==code for a,b in edges), code+' 输入或输出缺失')
        path = item['path']
        require(path[0]==code and len(path)>1, code+' 路径起点错误')
        for a,b in zip(path,path[1:]):
            require((a,b) in edges, f'{code} 复查路径缺少实际交付关系 {a} → {b}')
    writers = {a for a,b,_,t,_ in facts if b=='X2' and t=='存取' and a!='G6'}
    restores = {b for a,b,_,t,_ in facts if a=='X2' and t=='存取' and b!='G6'}
    require(writers == restores, '存档与恢复范围不一致 '+str(writers ^ restores))
    review = []
    for line in re.findall(r'^\| R\d+ .+\|$', issues, re.M):
        entry = fields(line,8)
        require(set(entry[4].split()) <= cards.keys(), line)
        require(entry[1] in {'已确认','建议','待确认'}, '评审状态无法筛选 '+line)
        review.append(entry)
    require(review and len({r[0] for r in review})==len(review), '评审项为空或编号重复')
    def update(m):
        key=m[1]
        refs=defaultdict(list)
        for src, label in incoming[key]:
            refs[src].append(label)
        return m[0][:m[0].index('**消费**')]+'**消费**　'+'。'.join(src+' 提供'+ '、'.join(labels) for src,labels in refs.items())+'。'
    revised, changed=re.subn(r'^### ([A-Z]\d+) [^\n]+\n(?:(?!^### ).)*?^\*\*消费\*\*　[^\n]+',update,doc,flags=re.M|re.S)
    require(changed == len(cards),'消费清单位置不完整')
    return revised,dict(cards=cards,flows=facts,issues=review,groups=groups,plan=read_plan(doc,cards))


def main():
    args = argparse.ArgumentParser(description=__doc__)
    args.add_argument('--check',action='store_true',help='只检查，不写入')
    check = args.parse_args().check
    doc, data=parse(SOURCE.read_text())
    temp=TEMPLATE.read_text()
    require(temp.count('/*DATA*/')==1, '模板数据入口不唯一')
    def encode(value):
        return json.dumps(value,ensure_ascii=False,separators=(',',':')).replace('<',r'\u003c')
    html=temp.replace('/*DATA*/',encode(data))
    # 在原图中单独生成进度视图的数据，保持旧版图 02 的编号与历史布局。
    phases = data['plan']['phases']
    snapshot = dict(stamp=data['plan']['stamp'],
                    phases=[{key:p[key] for key in ('label','name','main','support')} for p in phases],
                    cards={})
    for k, m in data['cards'].items():
        card = {key:m[key] for key in ('name','phase','role','purpose','state','implemented','remaining')}
        if m['ref']:
            card['ref'] = dict(title=m['ref']['title'], url=m['ref']['url'][3:])
        snapshot['cards'][k] = card
    atlas = ATLAS.read_text()
    edges = {(a,b) for a,b,*_ in data['flows']}
    for a,b in re.findall(r"stageFlow\('([A-Z]\d+)','([A-Z]\d+)'",atlas):
        require((a,b) in edges,'进度图缺少对应的交付关系 '+a+' → '+b)
    atlas, n = re.subn(r'^const scheduleSnapshot=.+$',lambda _: 'const scheduleSnapshot='+encode(snapshot),atlas,flags=re.M)
    require(n==1,'请保留原图的分期数据入口')
    outputs={SOURCE:doc,OUTPUT:html,ATLAS:atlas}
    for file, text in outputs.items():
        if not file.exists() or file.read_text()!=text:
            require(not check, file.name+' 需要重新生成')
            file.write_text(text)
    cards, flows=data['cards'],data['flows']
    pairs={(a,b) for a,b,*_ in flows if a in cards and b in cards}
    print(len(cards),'模块 /',len(set(f[2] for f in flows)),'交付条目 /',len(pairs),'有向模块对 /',len(data['issues']),'评审项')
    print(dict(Counter(f[3] for f in flows)))
    print(len(data['plan']['phases']), '期', dict(Counter(m['state'] for m in cards.values())))


if __name__=='__main__':
    main()
