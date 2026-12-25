"""Publish a pinned release from a freshly exported Core ML distribution."""
from pathlib import Path
import json
import hashlib
import os
import sys

HERE=Path(__file__).resolve().parent
SOURCE=HERE.parents[1]/"game/inference"
COMPONENT=Path(sys.argv[1])


def sha(p):
    with p.open("rb") as s:
        return hashlib.file_digest(s,"sha256").hexdigest()


origin=json.loads((COMPONENT/"origin.json").read_bytes())
if len(origin["graphs"])!=25 or origin["exporter"]!=sha(HERE/"export.py"):
    raise ValueError("unknown_export")
profile=json.loads((SOURCE/"mac-mlx-text-v1.json").read_bytes())
if sha(HERE.parent/"mlx/worker.py")!=profile["worker"]:
    raise ValueError("adapter")
artifacts={str(p.relative_to(COMPONENT)):sha(p) for p in sorted(COMPONENT.rglob("*")) if p.is_file()}
mapped=sum((COMPONENT/k).stat().st_size for k in artifacts)
if mapped>1744830464 or "auxiliary.dylib" not in artifacts:
    raise ValueError("component_limit")
# Peak includes all mapped pages, tokenizer, operators and compilation workspace
# reserved by this release. The OS is still free to deny the allocation.
profile.update(id="mac-mlx-coreml-text-v2",protocol=2,channel=sha(HERE/"channel.py"),
    auxiliary=dict(os=origin["os"],silicon=origin["silicon"],exporter=origin["exporter"],
                   coremltools=origin["coremltools"],compile_reserve=4294967296,
                   assets=artifacts,source=sha(HERE/"auxiliary.mm"),mapped=mapped,
                   peak=mapped+1073741824,workspace=268435456,width=352,rows=1,
                   units="cpuAndNeuralEngine",precision="fp16",mode="onejev-linked-352/1"))
profile["limits"].update(parallel=2,prepare_us=250000,prepare_cost=25000,ane_row_us=150000,
    window_us=250000,sampling_us=50000,stale_us=100000,cpu_us=375000,cpu_resume_us=250000,
    cpu_prepare=35000,cpu_ane=200000,cpu_gpu=60000,engine_cores=2,min_cores=4,
    gap_us=50000,resume_gap_us=35000,step_us=12000,resume_step_us=8000,healthy=4,
    extra_transfer=16777216)
(SOURCE/(profile["id"]+".json")).write_text(json.dumps(profile,ensure_ascii=False,indent=2)+"\n")
