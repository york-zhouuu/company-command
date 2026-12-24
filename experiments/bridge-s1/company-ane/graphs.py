"""Core ML programs for the dense part of the 24 text blocks. Fixed right padding."""
from pathlib import Path
import os, json, numpy as np, hashlib, shutil

S=352
P=Path(os.environ['ONE_MODEL'])
cache=Path(os.environ['ANE_CACHE'])
W=P/'model.safetensors'
with W.open('rb') as f:
    index=json.loads(f.read(int.from_bytes(f.read(8),'little')))
    raw=np.memmap(W,mode='r',dtype=np.uint16,offset=f.tell())
def get(k,i=None,idx=None):
    name='model.language_model.'+('' if i is None else f'layers.{i}.')+k
    d=index[name]
    assert d['dtype']=='BF16'
    a,b=d['data_offsets']
    r=raw[a//2:b//2].reshape(d['shape'])
    if idx is not None:r=r[idx]
    return (r.astype(np.uint32)<<16).view('f')
def verify():
    spec=json.loads(Path('../compact/weights.json').read_text())['one']
    for n,h in spec['sha256'].items():
        with (P/n).open('rb') as f:
            assert hashlib.file_digest(f,'sha256').hexdigest()==h,n
    return spec
def layerpath(i):
    h=hashlib.sha256(Path(__file__).read_bytes()).hexdigest()[:10]
    return cache/f'L{i}_{h}.mlmodelc'
def build(i):
    import coremltools as ct
    from coremltools.converters.mil.mil import Builder as mb, types
    from coremltools.models.compute_plan import MLComputePlan
    units=ct.ComputeUnit.CPU_AND_NE
    path=layerpath(i)
    if not path.exists():
        def linear(x,j,*keys):
            weight=np.concatenate([get(n+'.weight',j) for n in keys],axis=0)
            return mb.conv(x=x,weight=weight.astype('e')[:,:,None,None])
        def rms(x,j,which):
            g=(1+get(which+'_layernorm.weight',j)).astype('e')[None,:,None,None]
            sq=mb.mul(x=x,y=x)
            m=mb.reduce_mean(x=sq,axes=[1],keep_dims=True)
            inv=mb.rsqrt(x=mb.add(x=m,y=np.float16(1e-6)))
            return mb.mul(x=mb.mul(x=x,y=inv),y=g)
        def inp(c):return mb.TensorSpec(shape=(1,c,1,S),dtype=types.fp16)
        @mb.program(input_specs=[inp(1024),inp(2048)],opset_version=ct.target.macOS15)
        def model(res,att):
            x=res
            if i:
                j=i-1
                out=linear(att,j,'self_attn.o_proj' if j%4==3 else 'linear_attn.out_proj')
                x=mb.add(x=x,y=out)
                h=rms(x,j,'post_attention')
                g=linear(h,j,'mlp.gate_proj')
                u=linear(h,j,'mlp.up_proj')
                d=linear(mb.mul(x=mb.silu(x=g),y=u),j,'mlp.down_proj')
                x=mb.add(x=x,y=d,name='skip')
            if i==24:return x
            h=rms(x,i,'input')
            if i%4==3:
                data=linear(h,i,'self_attn.q_proj','self_attn.k_proj','self_attn.v_proj')
            else:
                qkv=linear(h,i,'linear_attn.in_proj_qkv')
                zab=linear(h,i,'linear_attn.in_proj_z','linear_attn.in_proj_a','linear_attn.in_proj_b')
                data=mb.concat(values=[qkv,zab],axis=1)
            if i:return x,data
            return data
        obj=ct.convert(model,source='milinternal',convert_to='mlprogram',compute_units=units,
                minimum_deployment_target=ct.target.macOS15,compute_precision=ct.precision.FLOAT16,skip_model_load=True)
        pkg=path.with_suffix('.mlpackage')
        obj.save(str(pkg))
        compiled=ct.models.utils.compile_model(str(pkg))
        shutil.move(compiled,path)
        shutil.rmtree(pkg)
    plan=MLComputePlan.load_from_path(str(path),compute_units=units)
    ops=[]
    for op in plan.model_structure.program.functions['main'].block.operations:
        if op.operator_name=='const':continue
        usage=plan.get_compute_device_usage_for_mlprogram_operation(op)
        cost=plan.get_estimated_cost_for_mlprogram_operation(op)
        ops.append(dict(op=op.operator_name,target=type(usage.preferred_compute_device).__name__ if usage else None,
                        weight=cost.weight if cost else None))
    print(i,[(o['op'],o['target']) for o in ops if o['op'].endswith('.conv')],flush=True)
    return ops
if __name__=='__main__':
    import sys
    print(verify()['repo'],flush=True)
    rec={i:build(i) for i in (list(map(int,sys.argv[1:])) or range(25))}
    if len(rec)==25:
        Path('raw/compute-plan.json').write_text(json.dumps(rec,indent=1))
