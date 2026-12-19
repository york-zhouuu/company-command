"""Full object experiment. Rendered guide images go to local inference unchanged."""
import sys,time,hashlib,json
from pathlib import Path
ROOT=Path(__file__).resolve().parent
OUT=ROOT/'views/house'
REF=OUT/'input'
RAW=OUT/'raw'
SEED=18126
STYLE={
    'home':"A lived-in rural French family house in Normandy, 1939. Rich warm golden lime plaster with exposed rough flint and limestone along the base and corners, mossy small red terracotta roof tiles in rows, old handmade brick chimney, faded sage green timber shutters beside the windows, lace curtains behind reflective dark glass, small red geraniums under a few windows, deep forest green paneled wood front door. Everyday use, subtle rain streaks, irregular aged surfaces.",
    'empty':"The same rural French house in Normandy, vacant and reclaimed by nature for twenty years. Neglected, extensive darkened grey crumbling lime render revealing large patches of brown rubble stone and old brick underneath, thick green ivy clinging in large branching swathes to the gable and spreading along the corners and upper walls, moss covering dark grey tile roof, soot stained brick chimney, weathered splintered shutters and dusty dark windows, rough boards across several lower windows. Roof intact, windows stay in their frames.",
}
def digest(p):return hashlib.sha256(p.read_bytes()).hexdigest()
def ms(t):return round((time.perf_counter()-t)*1000,2)
# The diagnostic passes keep the early prompts, including the bad colour legend.
TASKS=[
    f'{style}_{side}_{condition}'
    for condition in ('all','clean','strict','brief','slate')
    for side in ('front','back')
    for style in ('home','empty') if condition!='slate' or style=='empty'
]+['home_front_color','home_front_clay','home_front_base','home_front_white']

def references(side,condition):
    if condition in ('clay','white'):
        return [REF/'white_large.png']
    channels=['color'] if condition in ('color','base') else ['color','white','depth','parts']
    return [REF/f'{side}_{k}.png' for k in channels]

def prompt(style,side,condition):
    strict=condition in ('strict','slate')
    legend=' (red roof, yellow wall, blue glass, green frame, purple door, orange chimney, cyan plinth)' if condition in ('all','color','clay') else ''
    roof='The roof is one uninterrupted expanse of flat tiles, from ridge to eaves. One brick chimney. Solid closed gables above upper windows. ' if strict else ''
    desc=STYLE[style]
    features='seven windows and one door on the long facade'
    if side=='back':
        features='two rows of four matching identical windows on the long wall with a continuous knee-high stone base' if strict else 'eight windows without a door on the long rear facade'
        desc=desc.replace(', deep forest green paneled wood front door','' if strict else ', a window where the door would be')
    if condition=='brief':
        state='has been continually occupied and well cared for by a family.' if style=='home' else 'has stood empty and neglected for twenty years.'
        desc='This rural family house in Normandy, France, in 1939 '+state
    if condition=='slate':
        desc=desc.replace('thick green ivy clinging in large branching swathes to the gable and spreading along the corners and upper walls, moss covering dark grey tile roof',
                          'a continuous dark grey tiled roof in long straight rows across its entire width, patches of thick green ivy climbing up along the stonework below the eaves only')
    return ('Turn the first reference into a high resolution color PHOTOGRAPH of the exact same building. Replace every flat surface with real world photographic materials. '+desc+
            ' Identical orthographic three-quarter camera, framing, roofline and scale. Keep '+features+' and four windows on the end wall. Preserve every opening at its precise pixel location. '+roof+
            'Soft overcast daylight, authentic fine texture, matte light grey studio background, building only. No ground, people, sky, vehicles or text. Auxiliary views when present are geometric guides only: white clay, grayscale depth (near is white), part labels'+legend+'. Never copy label colors.')

def record(name,paths,im,info):
    file=RAW/(name+'.png')
    im.save(file,format='PNG')
    info.update(files=[dict(name=p.name,hash=digest(p)) for p in paths],output=digest(file),resolution=im.size)
    (RAW/(name+'.json')).write_text(json.dumps(info,ensure_ascii=False,indent=2)+'\n')
    print(name,info['ms'],'ms',info['output'][:12],flush=True)
def klein(tasks,bench=False):
    t=time.perf_counter()
    from klein_worker import load,SPEC
    import mlx.core as mx
    model=load()
    load_ms=ms(t)
    if bench:
        (RAW/'ready').touch()
        stop=time.monotonic()+90
        while not (RAW/'go').exists():
            if time.monotonic()>stop:raise TimeoutError('No test signal')
            time.sleep(.005)
    for task in tasks:
        style,side,conditioning=task.split('_')
        paths=references(side,conditioning)
        text=prompt(style,side,conditioning)
        mx.reset_peak_memory()
        t=time.perf_counter()
        result=model.generate_image(seed=SEED,prompt=text,image_paths=paths,width=768,height=640,
                                    guidance=1.,num_inference_steps=4)
        mx.synchronize()
        info=dict(ms=ms(t),seed=SEED,model=SPEC['id'],rev=SPEC['sha'],prompt=text,steps=4,
          device=mx.device_info()['device_name'],bits=model.bits,load_ms=load_ms,peak=mx.get_peak_memory())
        record(task,paths,result.image,info)
def sdxs():
    t=time.perf_counter()
    from renderer import Renderer,Image,torch
    from fetch import SPEC
    model=Renderer()
    load_ms=ms(t)
    prompt_text='Documentary architectural photograph, isometric view of the same two-story lived-in 1939 French farmhouse, real ochre plaster, irregular exposed stone and weathered terracotta roof tiles, sage green shutters, old front door, lace curtains, geraniums, one brick chimney, keep the same windows, photorealistic, grey studio backdrop'
    ref=REF/'square_color.png'
    for guide in [.18,.55,.85]:
        with Image.open(ref) as scene:
            scene.load()
            t=time.perf_counter()
            im=model.draw(scene,prompt_text,SEED,guide)
            torch.mps.synchronize()
            info=dict(ms=ms(t),guide=guide,seed=SEED,model=SPEC['id'],rev=SPEC['sha'],prompt=prompt_text,
                      steps=1,device='MPS',load_ms=load_ms,driver=torch.mps.driver_allocated_memory())
            record('sdxs'+str(round(guide*100)),[ref],im,info)
if __name__=='__main__':
    RAW.mkdir(parents=True,exist_ok=True)
    if sys.argv[1:]==['sdxs']:sdxs()
    elif sys.argv[1:2]==['--trial']:
        RAW=Path(sys.argv[2])
        klein(['home_front_strict','home_back_strict'],bench=True)
    else:
        jobs=sys.argv[1:] or TASKS
        if not set(jobs)<=set(TASKS):raise ValueError('Unknown reference set')
        klein(jobs)
