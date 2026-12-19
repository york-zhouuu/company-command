"""Use the project's Qwen 3.5 2B vision encoder to propose cosmetic material parameters."""
import os
import time
import json
import hashlib
from pathlib import Path

os.environ.update(HF_HUB_OFFLINE="1", HF_HUB_DISABLE_TELEMETRY="1", TOKENIZERS_PARALLELISM="false")
from surfaces import swatch, material_layer, compose

ROOT = Path(__file__).resolve().parent
MODEL = ROOT / '.models/q2'
SAMPLES = ROOT / 'samples'
STATES = {
    'burn': 'A short fire has just left dense black soot on the middle of the surface.',
    'rain': 'Rain has washed away most soot. A few thin vertical gray streaks remain.',
    'repair': 'The damaged coating was scraped off and the area was patched with fresh light gray cement on masonry, or cool blue primer on steel.'
}
TEMPLATE = """Examine this actual surface texture. Classify it as brick or metal from the pixels. A game event: %s
Design a localized surface layer describing what is deposited, using material-appropriate color.
Return only this JSON, with no extra text. Each number is an integer. rgb channels 0..255, opacity, grain and streak 0..100. streak means vertical runoff.
{"material":"brick or metal","rgb":[R,G,B],"opacity":integer,"grain":integer,"streak":integer}"""

LIMITS = {
    'burn': '新附着的是浓重、粗糙的黑色烟灰。rgb 各通道 12 到 45，opacity 85 到 100，grain 55 到 95，streak 0 到 20。',
    'rain': '雨后只残留少量灰黑色水痕。rgb 各通道 35 到 85，opacity 20 到 45，grain 10 到 40，streak 75 到 100。',
    'repair': '修补完成。砖墙补浅灰水泥，钢板涂浅蓝防锈漆。opacity 90 到 100，grain 10 到 60，streak 0 到 15。'
}
GUIDE = """图中是未变化的表面。先从图识别材质，再设计最新事件在表面额外覆盖的薄层。颜色指新增薄层，禁止照抄原图底色。返回单行 JSON，字段 material 是 brick 或 metal，rgb 是三个0到255之间整数的数组，opacity 是不透明度，grain 是颗粒强度，streak 是纵向流痕强度。后三项取0到100的整数。只返回以下事件的参数。%s"""

def check():
    refs=json.loads((ROOT.parent/'zero-hour-context/snapshots.json').read_text())['q2']
    for file, sha in refs['sha256'].items():
        with (MODEL/file).open('rb') as stream:
            if hashlib.file_digest(stream,'sha256').hexdigest()!=sha:
                raise ValueError(file)

def parse(raw):
    o=json.loads(raw.strip().removeprefix('```json').removesuffix('```').strip())
    if o['material'] not in ['brick','metal'] or len(o['rgb'])!=3:
        raise ValueError(o)
    for v in [*o['rgb'],o['opacity'],o['grain'],o['streak']]:
        if type(v)!=int or v<0 or v>255: raise ValueError(o)
    if max(o['opacity'],o['grain'],o['streak'])>100: raise ValueError(o)
    return o

def main(out, constrained=True):
    check()
    import mlx.core as mx
    import mlx_vlm as vlm
    start=time.perf_counter()
    model,proc=vlm.load(str(MODEL),trust_remote_code=False)
    model.eval()
    mx.synchronize()
    report=dict(device=mx.device_info()['device_name'],load_ms=round(1000*(time.perf_counter()-start),2),samples=[])
    out.mkdir(exist_ok=True, parents=True)
    for event in STATES:
        for kind in ['brick','metal']:
            path=out/f'{kind}.png'
            base=swatch(kind)
            base.save(path)
            mx.reset_peak_memory()
            start=time.perf_counter()
            text=GUIDE%LIMITS[event] if constrained else TEMPLATE%STATES[event]
            prompt=vlm.apply_chat_template(proc,model.config,text,num_images=1,enable_thinking=False)
            reply=vlm.generate(model,proc,prompt,image=[str(path)],temperature=0,max_tokens=110,verbose=False)
            mx.synchronize()
            row=dict(event=event,kind=kind,ms=round(1000*(time.perf_counter()-start),1),
                     peak_mb=round(mx.get_peak_memory()/1e6),tokens=reply.generation_tokens,raw=reply.text)
            try:
                recipe=parse(reply.text)
                row['identified']=recipe['material']==kind
                layer=material_layer(base,recipe,event)
                view,counts=compose(base,layer,event,recipe['opacity'])
                view.save(out/f'{kind}_{event}.png')
                row.update(counts)
            except (KeyError,TypeError,ValueError) as ex:
                row['error']=str(ex)
            report['samples'].append(row)
            print(row,flush=True)
            (out/'vlm.json').write_text(json.dumps(report,ensure_ascii=False,indent=2)+'\n')
if __name__=='__main__':
    import sys
    free='--free' in sys.argv
    main(ROOT/'.work'/'free' if free else SAMPLES, not free)
