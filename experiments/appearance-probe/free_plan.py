"""Qwen VLM chooses all new coordinates and how to connect pieces in an unmarked lot."""
import os,sys,time,json
from importlib.metadata import version
from post_plan import verify,save,sha,elapsed,MODEL,wait_for
from free_space import SITE,CFG,ROOT,OUT,FACES,shape_at,field,evaluate,linked,valid,connection_mask
from pathlib import Path
import shutil
LOOK="--look" in sys.argv
BRIEF=LOOK and "--brief" in sys.argv
BUDGET=LOOK and not BRIEF and "--direct" not in sys.argv
FULL=BUDGET and "--quota" not in sys.argv
PRUNE=FULL and "--retry" not in sys.argv
TEMP=.85 if FULL else (0.72 if "--direct" in sys.argv else 0)
import numpy as np
IMAGE=ROOT/'views/post/shots/near_plain.png'
CLOCK=time.perf_counter
def instructions(i):
    c=SITE
    items=' '.join(f"{k}={label}{c['stock'][k]}组(防护{guard:+},先手{speed:+})" for k,(label,guard,speed) in c['parts'].items())
    return f"""你是策略游戏里的班长，布置图中中央黄房及附近地面。{c['brief']}
你的作风：{c['profiles'][i][1]}
{items}
左中右区各自累计防护和先手，防护抵销命中，先手提高首次行动速度。总工时{c['minutes']}分钟，每组{c['cost']}分钟，最多10组。可以少用。
没有固定工位。自己选材料、位置、角度、长短和组合法。可在地面、前墙、左右墙及后墙自由放置，也可把不同材料接成连续折线，或把沙袋、箱、网叠在地面沙袋或箱上。箱只能落地或叠放，窗台沙袋必须水平。不要堵前门。"""
COORD="""坐标按每个面宽高的千分比，用三位数000到999。地面横坐标从街景左到右，纵坐标从屋后向街道增大，房体在横218至847、纵215至691，门前留通道。墙面横坐标沿外墙从左到右，纵坐标由墙根到檐口。正面门在横625附近。角度000至359度，000横向，090纵向。长度15至30分米，同量拉长时高度降低。
请决定下一组，先选袋板网箱或停。再选新建(新)、接在已有物体的头或尾、叠在其上。新建给面(地前左右后)、长度、角度、横纵坐标。连接给原件编号、长度与角度，叠放只需原件编号。各项用逗号隔开。只输出本组施工指令。"""
class Decoder:
    """Grammar masks invalid tokens. Candidate positions are calculated for the predicted footprint."""
    def __init__(self,tok,state):
        self.state=state
        self.items=state['actions'] if state else []
        self.trace=[]
        self.cmd=None
        self.error=None
        self.tokens={}
        self.tok=tok
        self.gen=self.command()
        self.legal=next(self.gen)
    def __call__(self,score):
        if not self.legal:return mx.array([self.tok.eos_token_id])
        chars=self.legal
        for c in chars:
            if c not in self.tokens:
                ids=self.tok.encode(c,add_special_tokens=False)
                assert len(ids)==1,c
                self.tokens[c]=ids[0]
        if len(chars)>1:
            ids=mx.array([self.tokens[c] for c in chars])
            values=mx.take(score,ids,axis=-1).reshape(-1)
            i=int((mx.random.categorical(values/TEMP) if TEMP else mx.argmax(values)).item())
        else:i=0
        ch=chars[i]
        self.trace.append([chars,ch])
        try:self.legal=self.gen.send(ch)
        except StopIteration:self.legal=''
        return mx.array([self.tokens[ch]])
    def number(self,options,size):
        prefix=''
        opts=[str(int(v)).zfill(size) for v in options]
        for j in range(size):
            chars=''.join(sorted({s[j] for s in opts if s.startswith(prefix)}))
            prefix+=yield chars
        return int(prefix)
    def literal(self,chars):
        for ch in chars:yield ch
    def command(self):
        if self.state is None:
            self.cmd=yield '零一二三四五六七八九十'
            return
        if BUDGET:yield from self.literal('材料=')
        k=yield ''.join(k for k,n in self.state['left'].items() if n)+('' if BUDGET else '停')
        if k=='停':return
        yield ','
        ends={str(i+1):p for i,p in enumerate(self.items) if p['how']!='叠' and (k!='箱' or p['face']=='地')}
        support={idx:p for idx,p in ends.items() if p['kind'] in ('袋','箱') and p['face']=='地' and k!='板'
            and not any(q['how']=='叠' and q['parent']==int(idx) for q in self.items)}
        if PRUNE:
            choices={'头':{},'尾':{},'叠':{}}
            for way in ['头','尾']:
                for idx,item in ends.items():
                    possible=connection_mask(item,k,way,self.items)
                    if possible.any():choices[way][idx]=possible
            for idx,item in support.items():
                shape=linked(item,k,item['span']/10,item['angle'],'叠')
                if shape is not None and not valid('地',shape,self.items,int(idx)-1):choices['叠'][idx]=True
        if BUDGET:yield from self.literal('组合=')
        how=yield ('新'+''.join(m for m,v in choices.items() if v)) if PRUNE else '新'+('头尾' if ends else '')+('叠' if support else '')
        yield ','
        if how=='新':
            if BUDGET:yield from self.literal('面=')
            face=yield '地' if k=='箱' else '地前左右后'
            cmd=dict(kind=k,how=how,face=face)
        else:
            idx=yield ''.join(choices[how] if PRUNE else (support if how=='叠' else ends))
            parent=ends[idx]
            face=parent['face']
            cmd=dict(kind=k,how=how,face=face,parent=int(idx))
            if how=='叠':
                self.cmd=dict(**cmd,span=parent['span'],angle=parent['angle'])
                return
        yield ','
        if BUDGET:yield from self.literal('长=')
        lengths=np.flatnonzero(choices[how][idx].any(1))+15 if PRUNE and how!='新' else range(15,31)
        span=yield from self.number(lengths,2)
        cmd['span']=span
        yield ','
        angles=[0] if face!='地' and k=='袋' else range(360)
        if PRUNE and how!='新':
            angles=np.flatnonzero(choices[how][idx][span-15])
        elif how!='新':
            angles=[a for a in angles if not valid(face,linked(parent,k,span/10,a,how),self.items)]
            if not angles:
                self.error='此接头在当前长度下已无空间'
                return
        if BUDGET:yield from self.literal('角=')
        a=yield from self.number(angles,3)
        cmd['angle']=a
        if how=='新':
            mask=field(face,shape_at(k,face,span/10,a),self.items)
            if not mask.any():
                self.error='此表面容不下当前尺寸或角度'
                return
            yield ','
            if BUDGET:yield from self.literal('横=')
            x=yield from self.number(np.flatnonzero(mask.any(1)),3)
            yield ','
            if BUDGET:yield from self.literal('纵=')
            y=yield from self.number(np.flatnonzero(mask[x]),3)
            cmd.update(u=x,v=y)
        self.cmd=cmd
def feedback(i,actions):
    global serial
    if not LOOK:return IMAGE,'正前'
    save(target/f'draw{serial}.json',{'actions':actions})
    info=wait_for(target/f'done{serial}.json')
    src=target/f'input{serial}.png'
    serial+=1
    if '--save' in sys.argv:
        path=ARCHIVE/f'feedback/{i}_{len(actions):02d}.png'
        path.parent.mkdir(exist_ok=True,parents=True)
        shutil.copyfile(src,path)
    return src,['正前','左前','屋后','右前'][info['face']]
def ask(model,proc,i):
    t=CLOCK()
    mx.reset_peak_memory()
    mx.random.seed(18126)
    picture,view=feedback(i,[])
    def do(text,limit,**kw):
        prompt=vlm.apply_chat_template(proc,model.config,text,num_images=1,enable_thinking=False)
        r=vlm.generate(model,proc,prompt,image=[str(picture)],temperature=0,max_tokens=limit,verbose=False,**kw)
        mx.synchronize()
        return r.text
    start=instructions(i)
    if FULL:
        start=start.replace("最多10组。可以少用。","这一轮安排十组工作，把50分钟用完。")
    order=start+'\n请用一两句不超过65字的施工口令向队员描述你的空间构思和材料组合。不要列清单，不要解释。'
    note=do(order,104)
    print('ORDER',i,note,flush=True)
    records=[]
    commands=[]
    state=evaluate([])
    fail=[]
    quota=SITE['minutes']//SITE['cost']
    budget=None
    if BUDGET and not FULL:
        question=start+f'\n我的口令：{note}。现在先定总工作量，最多十组，也可以少做或放弃。只回答计划施工几组，用一个中文数字。'
        dec=Decoder(proc.tokenizer,None)
        count=do(question,2,sampler=dec)
        quota='零一二三四五六七八九十'.index(count)
        budget=dict(text=question,raw=count,trace=dec.trace,quota=quota)
        print('QUOTA',quota,flush=True)
    while len(commands)<quota and len(fail)<5:
        t0=CLOCK()
        used=' '.join(f"{n+1}号{c['kind']}{c['face']}{c['how']}"+(f"{c['u']:03},{c['v']:03}" if 'u' in c else str(c['parent'])+'号')+f"方向{c['angle']:03}长{c['span']}" for n,c in enumerate(commands))
        stock=' '.join(k+str(v) for k,v in state['left'].items())
        text=f"""{start}
你的口令：{note}
{COORD}
已建：{used or '无'}。左中右各区[防护,先手]为{state['zones']}。剩余{stock}，还有{SITE['minutes']-state['minutes']}分钟。
{('现场未通过：'+' | '.join(fail)+'。请改用别的组合或新位置。') if fail else ''}
你的作风：{SITE['profiles'][i][1]}。你现在自己决定下一组："""
        if LOOK:
            if commands and not fail:picture,view=feedback(i,state['actions'])
            text=text.replace('000横向，090纵向','水平向右为零度，按面内横轴向纵轴为正').replace('已建：',f'照片从{view}拍摄。横坐标始终按对应外墙朝外时从外面看，地面仍按街景。地面左右分界在375和631，前墙在250和657。已建：')
            text+='还有工时并且有未满足的需求时可以继续，已建的可叠放或接长。确认全部完成才选停。'
        intent=None
        if BRIEF:
            summary=' '.join(f"{n+1}号{SITE['zones'][c['zone']]}区{c['face']}{SITE['parts'][c['kind']][0]}" for n,c in enumerate(state['actions']))
            stats=' / '.join(f"{z}区防护{x[0]}先手{x[1]}" for z,x in zip(SITE['zones'],state['zones']))
            decision=f"""{start}
你的总口令：{note}
当前从{view}看，已建 {summary or "无"}。
{stats}。剩余物资 {stock}，剩余工时{SITE['minutes']-state['minutes']}分钟。{str(fail) if fail else ''}
作风：{SITE['profiles'][i][1]}
可以停工。结合实际布置与缺口，用一句不超过28字的简短命令，决定这一步最想做的一件事，说明材料、地点、与哪件物品如何组合或独立建造。"""
            phrase=do(decision,52)
            intent=dict(text=decision,raw=phrase)
            text=text.split('你的作风：'+SITE['profiles'][i][1]+'。你现在自己决定下一组：')[0]
            text+=f"""把你刚才的决定编码成一条操作。主动放弃剩余时间可选停。独立放选新，接在一件两端选头或尾，叠在上面选叠。当前决定是「{phrase}」。输出这一步的材料字和放法，接着输出对应的位置参数。"""
        if BUDGET:
            stats=' / '.join(f"{z}区防护{x[0]}先手{x[1]}" for z,x in zip(SITE['zones'],state['zones']))
            text=text.split('请决定下一组')[0]+f"""
你自己决定了共建{quota}组，这是第{len(commands)+1}组。当前从{view}看，地面数值仍以原街景为准。左中右分界在地面横375和631，前墙横250和657。
已有物件 {used or '无'}。{stats}
剩余物资 {stock}，剩余工时{SITE['minutes']-state['minutes']}分钟。{str(fail) if fail else ''}
组合方式：叠=叠在第几件上，头或尾=接在第几件的一端，可换材质或转折，新=独立放在地前左右后任一面。自己决定。
作风：{SITE['profiles'][i][1]}
请按你的口令选择下一件的材料、组合、编号或面、长、角、横、纵。"""
        if FULL:
            text=text.replace('你自己决定了共建','本轮共建')
        d=Decoder(proc.tokenizer,state)
        raw=do(text,48 if BUDGET else 26,sampler=d)
        entry=dict(intent=intent,image=sha(picture),view=view,text=text,raw=raw,trace=d.trace,cmd=d.cmd,error=d.error)
        if not d.error and d.cmd:
            try:
                state=evaluate(commands+[d.cmd])
                commands.append(d.cmd)
            except ValueError as exc:entry['error']=str(exc)
        entry['ms']=elapsed(t0)
        records.append(entry)
        print(i,len(commands),intent["raw"] if intent else "",raw,entry['error'],entry['ms'],flush=True)
        if entry['error']:fail.append(raw+' '+entry['error'])
        elif not d.cmd:break
        else:fail=[]
    return dict(budget=budget,ms=elapsed(t),peak=mx.get_peak_memory(),order=order,note=note,steps=records,commands=commands,state=state)
def run():
    global mx,vlm,target,serial,ARCHIVE
    ARCHIVE=OUT if PRUNE else OUT/("fifth" if FULL else "fourth" if BUDGET else "third" if BRIEF else "second")
    serial=0
    target=Path(sys.argv[1]) if len(sys.argv)>1 else OUT/"first"
    target.mkdir(exist_ok=True,parents=True)
    meta=verify()
    t=CLOCK()
    import mlx.core as mx,mlx_vlm as vlm
    mx.random.seed(18126)
    t0=CLOCK()
    model,proc=vlm.load(str(MODEL),trust_remote_code=False)
    model.eval()
    mx.eval(model.parameters())
    mx.synchronize()
    output=dict(device=mx.device_info()['device_name'],versions=[version('mlx'),version('mlx-vlm')],model=meta['name'],weights=meta['sha256']['model.safetensors'],
                image=None if LOOK else sha(IMAGE),site=sha(CFG),temperature=TEMP,seed=18126,load_ms=elapsed(t0),start_ms=elapsed(t),profiles=[])
    if '--wait' in sys.argv:save(target/'ready.json',dict(ready=True))
    ids=[int(sys.argv[sys.argv.index('--only')+1])] if '--only' in sys.argv else range(3)
    for i in ids:
        if '--wait' in sys.argv:wait_for(target/f'go{i}.json')
        r=ask(model,proc,i)
        print(i,r['ms'],r['state']['zones'],flush=True)
        output['profiles'].append(r)
        save(target/f'proposed{i}.json',r)
    if '--save' in sys.argv:save(ARCHIVE/'plans.json',output)
    save(target/'plans.json',output)
if __name__=='__main__':run()
