"""Release-only exporter. No model is run during graph construction."""
import hashlib
import json
import os
from pathlib import Path
import platform
import shutil
import subprocess
import sys
import tempfile
import numpy as np
import coremltools as ct
from coremltools.converters.mil.mil import Builder as op, types

ROOT = Path(__file__).resolve().parents[2]
BUNDLE = ROOT / "game/inference/mac-mlx-text-v1.json"
WIDTH = 352
LAYERS = 24
PREFIX = "model.language_model."


def digest(path):
    with path.open("rb") as f:
        return hashlib.file_digest(f, "sha256").hexdigest()


class TextWeights:
    def __init__(self, source):
        spec = json.loads(BUNDLE.read_bytes())["models"]["choose"]
        for filename, expected in spec["sha256"].items():
            if digest(source / filename) != expected:
                raise ValueError(filename)
        path = source / "model.safetensors"
        with path.open('rb') as f:
            header = json.loads(f.read(int.from_bytes(f.read(8), "little")))
            self.index = {k.removeprefix(PREFIX): v for k,v in header.items() if k.startswith(PREFIX)}
            self.data = np.memmap(path, "uint16", mode="r", offset=f.tell())

    def get(self, key, layer=None):
        descriptor = self.index[key if layer is None else f"layers.{layer}.{key}"]
        if descriptor["dtype"] != "BF16":
            raise ValueError("non_bf16")
        a,b = descriptor["data_offsets"]
        words = self.data[a//2:b//2].reshape(descriptor["shape"])
        if key == "embed_tokens.weight":
            return words
        return np.left_shift(words.astype("uint32"),16).view("float32")

    def tables(self, output):
        # Preserve original BF16 bits for tied FP32 readout. Only rows used
        # by a particular question are expanded by the auxiliary process.
        self.get("embed_tokens.weight").tofile(output/"embedding.bf16")
        with (output/"operators.f32").open("wb") as f:
            for layer in range(LAYERS):
                if layer % 4 == 3:
                    for side in ("q","k"):
                        (1+self.get(f"self_attn.{side}_norm.weight",layer)).tofile(f)
                else:
                    for name in ("conv1d.weight","norm.weight","A_log","dt_bias"):
                        self.get("linear_attn."+name,layer).tofile(f)
            (1+self.get("norm.weight")).tofile(f)


def graph(weights, index, root):
    def affine(tensor, layer, *names, label=None):
        rows = [weights.get(n+".weight",layer) for n in names]
        matrix = np.concatenate(rows).astype(np.float16)
        return op.conv(x=tensor, weight=matrix[:,:,None,None], **({"name":label} if label else {}))

    def norm(tensor, layer, key):
        gains = (1+weights.get(key+"_layernorm.weight",layer)).astype(np.float16)
        variance = op.reduce_mean(x=op.square(x=tensor), axes=[1], keep_dims=True)
        inverse = op.rsqrt(x=op.add(x=variance, y=np.float16(1.e-6)))
        return op.mul(x=op.mul(x=tensor,y=inverse),y=gains.reshape(1,-1,1,1))

    def spec(channels):
        return op.TensorSpec(shape=(1,channels,1,WIDTH),dtype=types.fp16)

    specs = [spec(1024),spec(2048)]
    @op.program(input_specs=specs,opset_version=ct.target.macOS15)
    def projection(hidden, context):
        residual = hidden
        if index > 0:
            previous = index-1
            join = "linear_attn.out_proj" if index%4 else "self_attn.o_proj"
            updated = op.add(x=hidden,y=affine(context,previous,join))
            feed = norm(updated,previous,"post_attention")
            gate = op.silu(x=affine(feed,previous,"mlp.gate_proj"))
            product = op.mul(x=gate,y=affine(feed,previous,"mlp.up_proj"))
            residual = op.add(x=updated,y=affine(product,previous,"mlp.down_proj"),name="residual")
        if index == LAYERS:
            return residual
        h = norm(residual,index,"input")
        if index%4 == 3:
            features = affine(h,index,"self_attn.q_proj","self_attn.k_proj","self_attn.v_proj",label="features")
        else:
            qkv = affine(h,index,"linear_attn.in_proj_qkv")
            gates = affine(h,index,"linear_attn.in_proj_z","linear_attn.in_proj_a","linear_attn.in_proj_b")
            features = op.concat(values=[qkv,gates],axis=1,name="features")
        return (residual,features) if index else features

    product = ct.convert(projection,source="milinternal",convert_to="mlprogram",
                         minimum_deployment_target=ct.target.macOS15,skip_model_load=True,
                         compute_precision=ct.precision.FLOAT16,compute_units=ct.ComputeUnit.CPU_AND_NE)
    with tempfile.TemporaryDirectory(dir=root) as d:
        source = Path(d)/"block.mlpackage"
        product.save(str(source))
        # Hash the model specification and the actual weights. Core ML's
        # package manifest also contains random item UUIDs.
        files = {str(p.relative_to(source)):digest(p) for p in (source/"Data").rglob("*") if p.is_file()}
        compiled = ct.models.utils.compile_model(str(source))
        shutil.move(compiled, root/f"block{index}.mlmodelc")
        return files


def main():
    if platform.machine()!="arm64" or ct.__version__!="9.0" or np.__version__!="1.26.4":
        raise RuntimeError("unsupported exporter")
    output = Path(sys.argv[2])
    output.mkdir(parents=True,exist_ok=True)
    weights = TextWeights(Path(sys.argv[1]))
    weights.tables(output)
    manifest = dict(exporter=digest(Path(__file__)), coremltools=ct.__version__,
                    silicon=subprocess.check_output(["/usr/sbin/sysctl","-n","machdep.cpu.brand_string"],text=True).strip(),
                    os=platform.mac_ver()[0],width=WIDTH,graphs=[])
    for i in range(LAYERS+1):
        path = output/f"block{i}.mlmodelc"
        if path.exists():
            shutil.rmtree(path)
        manifest["graphs"].append(graph(weights,i,output))
        print("Compiled",i,flush=True)
    (output/"origin.json").write_text(json.dumps(manifest,sort_keys=True))


if __name__ == "__main__":
    main()
