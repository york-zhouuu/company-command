"""Local, offline VLM planner. The game, not the planner, consumes work time."""
import os,sys,time,hashlib,json
from pathlib import Path
from importlib.metadata import version
os.environ.update(HF_HUB_OFFLINE="1",HF_HUB_DISABLE_TELEMETRY="1",TOKENIZERS_PARALLELISM="false")
ROOT=Path(__file__).resolve().parent
MODEL=ROOT/'.models/q2'
OUT=ROOT/'views/post'
CFG=ROOT/'wall/post/site.json'
SITE=json.loads(CFG.read_text())
IMAGE=OUT/'site.png'
NOW=time.perf_counter
def elapsed(t):return round((NOW()-t)*1000,2)
def sha(p):
    with p.open('rb') as f:return hashlib.file_digest(f,'sha256').hexdigest()
def save(p,doc):
    tmp=p.with_suffix('.tmp')
    tmp.write_text(json.dumps(doc,ensure_ascii=False,indent=2)+'\n')
    tmp.replace(p)
def verify():
    refs=json.loads((ROOT.parent/'zero-hour-context/snapshots.json').read_text())['q2']
    for file,hashcode in refs['sha256'].items():
        if sha(MODEL/file)!=hashcode:raise RuntimeError(file)
    return refs

def brief(index):
    c=SITE
    areas='；'.join(zone+'区'+''.join(n for n,d in c['slots'].items() if d[4]==i) for i,zone in enumerate(c['zones']))
    pieces='\n'.join(f'{key}={label}，库存{c["stock"][key]}组，防护{guard:+}，先手{tempo:+}' for key,(label,guard,tempo) in c['parts'].items())
    return f"""你是这款策略游戏里的班长，请看图自己决定工事的物资组合、位置和施工顺序。
{c['brief']}
你的作风：{c['profiles'][index][1]}
图中A到U是可布置的点，一个字母只能放一组物资，其他位置不可建。正面底层ABC，正面楼上DEFG，侧面窗HIJK，地面L到Q，街边RSTU。门口必须保持通行，已经排除。
区域按标记颜色分组：{areas}。每区防护可以抵销本区最初几次命中，先手决定本区守军首次开火时间。每区内分值累加。
{pieces}
袋、板、网可放在任意字母处。板在窗户变为封窗板，在地面变为木障。箱只能放在地面或街边L至U。
总工时{c['minutes']}分钟，每组{c['cost']}分钟，最多{c['minutes']//c['cost']}组；可以少用。库存不能超。依据自己的作风自由布置，不需要照字母排序。
"""

class Available:
    """Greedy constrained sampler: all affordable types, then every free compatible slot."""
    def __init__(self,tokenizer):
        self.id={}
        for c in list(SITE['stock'])+list(SITE['slots'])+['停','、']:
            ids=tokenizer.encode(c,add_special_tokens=False)
            assert len(ids)==1,(c,ids)
            self.id[c]=ids[0]
        self.eos=tokenizer.eos_token_id
        self.left=SITE['stock'].copy()
        self.free=list(SITE['slots'])
        self.plan=[]
        self.steps=[]
        self.phase='item'
        self.limit=SITE['minutes']//SITE['cost']
    def fits(self,k):
        return [slot for slot in self.free if k!='箱' or SITE['slots'][slot][3]>=2]
    def __call__(self,scores):
        if self.phase=='end':return mx.array([self.eos])
        if self.phase=='sep':
            self.phase='item'
            return mx.array([self.id['、']])
        legal=([k for k,n in self.left.items() if n>0 and self.fits(k)]+['停']) if self.phase=='item' else self.fits(self.kind)
        ids=mx.array([self.id[k] for k in legal])
        logits=mx.take(scores,ids,axis=-1).reshape(-1)
        choice=int(mx.argmax(logits).item())
        c=legal[choice]
        self.steps.append(dict(legal=''.join(legal),pick=c))
        if c=='停':self.phase='end'
        elif self.phase=='item':
            self.kind=c
            self.phase='slot'
        else:
            self.free.remove(c)
            self.left[self.kind]-=1
            self.plan.append(c+self.kind)
            self.phase='sep' if len(self.plan)<self.limit else 'end'
        return mx.array([self.id[c]])

def ask(model,processor,idx):
    mx.reset_peak_memory()
    start=NOW()
    def generate(text,n,**kwargs):
        prompt=vlm.apply_chat_template(processor,model.config,text,num_images=1,enable_thinking=False)
        return vlm.generate(model,processor,prompt,image=[str(IMAGE)],temperature=0,max_tokens=n,verbose=False,**kwargs)
    base=brief(idx)
    instruction=base+'请向本班下达一句不超过55字的具体施工口令，明确你的侧重点、优先选择的材料和区域。不输出表格、代码或解释。'
    a=generate(instruction,100)
    mx.synchronize()
    order_ms=elapsed(start)
    sampler=Available(processor.tokenizer)
    rounds=[]
    while len(sampler.plan)<sampler.limit:
        old=len(sampler.plan)
        sampler.phase='item'
        if '--onepass' in sys.argv:
            text=base+'你刚才下达的口令：'+a.text+'\n依照你自己的口令，依施工先后输出操作。每项先写一个物资字，再写一个位置字母，用顿号分隔。想保留时间就输出停。只输出操作。'
            cap=3*sampler.limit+1
        else:
            zones=[]
            for i,zone in enumerate(SITE['zones']):
                used=[SITE['parts'][m] for slot,m in sampler.plan if SITE['slots'][slot][4]==i]
                pts=[sum(p[k] for p in used) for k in (1,2)]
                vacant=''.join(l for l in sampler.free if SITE['slots'][l][4]==i)
                zones.append(f'{zone}区 防护{pts[0]} 先手{pts[1]} 空位{vacant or "无"}')
            stock=' '.join(k+str(v) for k,v in sampler.left.items())
            text=base+f"""
你的口令：{a.text}
当前施工清单 {' '.join(sampler.plan) or '空'}
剩余物资 {stock}，剩余工时{SITE['minutes']-old*SITE['cost']}分钟。
{' / '.join(zones)}
作风：{SITE['profiles'][idx][1]}
请结合当前三区的分值、你自己的作风与口令，选择此刻你最想加的一项。先给物资字（袋、板、网或箱），再给空位字母；可以选停。只写本次行动。"""
            cap=2
        t=NOW()
        reply=generate(text,cap,sampler=sampler)
        mx.synchronize()
        rounds.append(dict(text=text,raw=reply.text,ms=elapsed(t),tokens=reply.generation_tokens))
        if len(sampler.plan)==old or '--onepass' in sys.argv:break
    r=dict(ms=elapsed(start),order_ms=order_ms,tokens=[a.generation_tokens]+[j['tokens'] for j in rounds],
           peak=mx.get_peak_memory(),raw='、'.join(j['raw'] for j in rounds),instruction=instruction,rounds=rounds,
           plan=sampler.plan,note=a.text,choices=sampler.steps)
    print(idx,r['ms'],r['note'],r['raw'],r['plan'],flush=True)
    return r

def wait_for(path):
    stop=NOW()+90
    while not path.exists():
        if NOW()>stop:raise TimeoutError(path)
        time.sleep(.005)
    return json.loads(path.read_text())

def run():
    global mx,vlm
    target=Path(sys.argv[1]) if len(sys.argv)>1 else OUT
    target.mkdir(exist_ok=True,parents=True)
    meta=verify()
    t=NOW()
    import mlx.core as mx,mlx_vlm as vlm
    mx.random.seed(18126)
    start=NOW()
    model,proc=vlm.load(str(MODEL),trust_remote_code=False)
    model.eval()
    mx.eval(model.parameters())
    mx.synchronize()
    result=dict(load_ms=elapsed(start),start_ms=elapsed(t),model=meta['name'],weights=meta['sha256']['model.safetensors'],
        site=sha(CFG),image=sha(IMAGE),device=mx.device_info()['device_name'],versions={p:version(p) for p in ('mlx','mlx-vlm')},
        temperature=0,seed=18126,profiles=[])
    if '--wait' in sys.argv:
        save(target/'ready.json',{'ready':True})

    ids=[int(sys.argv[sys.argv.index('--only')+1])] if '--only' in sys.argv else range(3)
    for i in ids:
        if '--wait' in sys.argv:wait_for(target/f'go{i}.json')
        r=ask(model,proc,i)
        result['profiles'].append([r])
        save(target/f'proposed{i}.json',r)
    save(target/'plans.json',result)
if __name__=='__main__':run()
