"""One leased local lane, protocol 2. No autonomous work queue."""
import ctypes
import hashlib
import importlib.util
import json
import math
import os
from pathlib import Path
import platform
import resource
import select
import string
import sys
import threading
import time

os.environ.update(VECLIB_MAXIMUM_THREADS="1", RAYON_NUM_THREADS="1", MKL_NUM_THREADS="1",
                  OMP_NUM_THREADS="1", TOKENIZERS_PARALLELISM="false", HF_HUB_OFFLINE="1")
import psutil

HOME = Path(__file__).resolve().parent
AUX = HOME/"aux"
VERSION, LANE, GENERATION, LIMIT = sys.argv[1:]
LIMIT = int(LIMIT)
LOCK = threading.Lock()
IDENTITY = dict(release=VERSION, lane=LANE, generation=GENERATION, protocol=2)
SELF = psutil.Process()
CLOCK = lambda: time.monotonic_ns()//1000
observer = None


def emit(kind, request=None, **fields):
    response = dict(kind=kind,**IDENTITY,ended=CLOCK(),**fields)
    if request:
        if "_cpu" in request:
            response["cpu_used"]=(time.process_time_ns()-request["_cpu"]+999)//1000
        for k in ("run","lease","batch","preparation"):
            if k in request:
                response[k] = request[k]
    frame = json.dumps(response,separators=(",",":"),allow_nan=False).encode()+b"\n"
    with LOCK:
        sys.stdout.buffer.write(frame)
        sys.stdout.buffer.flush()


def file_hash(file):
    if file.is_symlink():
        raise ValueError("symlink")
    with file.open("rb") as stream:
        return hashlib.file_digest(stream,"sha256").hexdigest()


def resources():
    if file_hash(HOME/"installed.json") != VERSION:
        raise ValueError("profile")
    spec = json.loads((HOME/"installed.json").read_bytes())
    if sys.version_info[:2]!=(3,11) or platform.machine()!="arm64":
        raise ValueError("platform")
    if spec["protocol"]!=2 or file_hash(HOME/"channel.py")!=spec["channel"]:
        raise ValueError("channel")
    if file_hash(HOME/"worker.py")!=spec["worker"]:
        raise ValueError("adapter")
    module = importlib.util.spec_from_file_location("text",HOME/"worker.py")
    text = importlib.util.module_from_spec(module)
    module.loader.exec_module(text)
    import importlib.metadata as packages
    for package,version in spec["packages"].items():
        if packages.version(package)!=version:
            raise ValueError("runtime")
    for kind,model in spec["models"].items():
        if LANE=="ane" and kind!="choose":
            continue
        directory=HOME/kind
        if directory.is_symlink() or {p.name for p in directory.iterdir()}!=set(model["sha256"]):
            raise ValueError("files")
        for name,expected in model["sha256"].items():
            if file_hash(directory/name)!=expected:
                raise ValueError("asset")
    if LANE=="ane":
        ext=spec["auxiliary"]
        if platform.mac_ver()[0]!=ext["os"] or AUX.is_symlink():
            raise ValueError("system")
        import subprocess
        if subprocess.check_output(["/usr/sbin/sysctl","-n","machdep.cpu.brand_string"],text=True).strip()!=ext["silicon"]:
            raise ValueError("chip")
        assets={p.relative_to(AUX).as_posix():file_hash(p) for p in AUX.rglob("*") if p.is_file()}
        if assets!=ext["assets"] or any(p.is_symlink() for p in AUX.rglob("*")):
            raise ValueError("graph")
    return spec,text


def sample():
    # One observer, same interval for both processes, independent of model progress.
    while True:
        start=CLOCK()
        peer=observer
        if peer:
            try:
                cpu=[]
                rss=[]
                for process in (SELF,peer[1]):
                    stamp=process.cpu_times()
                    cpu.append(int((stamp.user+stamp.system)*1e6))
                    rss.append(process.memory_info().rss)
                emit("sample",peer=peer[0],at=start,wall=time.time_ns()//1000,cpu=cpu,rss=rss,
                     free=psutil.virtual_memory().available,cores=os.cpu_count(),span=CLOCK()-start)
            except (psutil.Error,OSError):
                pass
        time.sleep(.05)


class Accelerator:
    def __init__(self,spec,text):
        from transformers import AutoTokenizer
        import numpy as np
        self.np=np
        self.spec=spec
        self.text=text
        self.slot=None
        self.extra=0
        self.encoder=AutoTokenizer.from_pretrained(HOME/"choose",local_files_only=True,trust_remote_code=False)
        self.encoder.chat_template=(HOME/"choose/chat_template.jinja").read_text()
        self.emb=np.memmap(AUX/"embedding.bf16",dtype=np.uint16,mode="r").reshape(248320,1024)
        self.pars=np.fromfile(AUX/"operators.f32",dtype=np.float32)
        if self.pars.size!=18*24736+6*512+1024:
            raise ValueError("operators")
        labels=[]
        for char in string.ascii_uppercase:
            code,=self.encoder.encode(char,add_special_tokens=False)
            if self.encoder.decode([code])!=char:
                raise ValueError("label")
            labels.append(code)
        self.head=self.lookup(labels)
        self.native=ctypes.CDLL(str(AUX/"auxiliary.dylib"))
        self.native.open_graphs.argtypes=(ctypes.c_char_p,ctypes.c_longlong)
        self.native.read_hidden.argtypes=(ctypes.c_int,ctypes.c_void_p,ctypes.c_void_p,ctypes.c_void_p)
        if self.native.open_graphs(os.fsencode(AUX),LIMIT):
            raise RuntimeError("graph_load")

    def lookup(self,ids):
        return (self.emb[ids].astype(self.np.uint32)<<16).view(self.np.float32)

    def account(self,retained=None):
        peak=resource.getrusage(resource.RUSAGE_SELF).ru_maxrss
        usage=max(SELF.memory_info().rss,self.spec["auxiliary"]["mapped"])
        if max(usage,peak)>LIMIT:
            raise self.text.Unavailable("auxiliary_peak")
        return dict(used=usage,active=usage,peak=peak,capacity=LIMIT,retained=LIMIT-usage,spare=0)

    def expire(self):
        if self.slot and CLOCK()>=self.slot[0]:
            self.clear()

    def clear(self):
        if self.slot:
            command=self.slot[1]
            self.slot=None
            emit("discarded",command)

    def prepare(self,req):
        start=CLOCK()
        if self.slot:
            raise ValueError("slot_taken")
        document=req.pop("input")
        prompt=self.encoder.apply_chat_template(self.text.format_prompt("choose",document),
            tokenize=False,add_generation_prompt=True,enable_thinking=False)
        ids=self.encoder.encode(prompt,add_special_tokens=False)
        n=len(ids)
        response="prepared" if 0<n<=352 else ("gpu_only" if 352<n<=2047 else "context_limit")
        if response=="prepared":
            self.slot=(CLOCK()+250000,req,ids,len(document["options"]),len(document["context"]["items"]))
        emit(response,req,elapsed=CLOCK()-start,length=n,binding=req["binding"],memory=self.account())

    def infer(self,req):
        start=CLOCK()
        if len(req["rows"])!=1 or req["model"]!="choose":
            raise ValueError("wrong_lane")
        row=req["rows"][0]
        cached,self.slot=self.slot,None
        if not cached or start>=cached[0] or any(cached[1][k]!=req[k] for k in ("run","lease","preparation","binding")):
            row.update(status="failed",reason="missing_preparation",consumed=[])
        else:
            _,_,ids,m,items=cached
            np=self.np
            n=len(ids)
            padded=np.zeros((1024,352),dtype=np.float16)
            padded[:,:n]=self.lookup(ids).T
            hidden=np.empty(1024,dtype=np.float32)
            if self.native.read_hidden(n,padded.ctypes.data,self.pars.ctypes.data,hidden.ctypes.data):
                raise self.text.Unavailable("auxiliary_execution")
            norm=hidden/np.sqrt(np.mean(hidden*hidden)+np.float32(1e-6))
            logits=self.head[:m]@(norm*self.pars[-1024:])
            row.update(consumed=ids,offset=0,full=True,covered=list(range(items)),length=n)
            if np.isfinite(logits).all():
                row.update(status="complete",raw=[dict(slot=i,score=float(s)) for i,s in enumerate(logits)])
            else:
                row.update(status="failed",reason="nonfinite_score")
        emit("inferred",req,model="choose",rows=[row],graph=352,precision="fp16",
             elapsed=CLOCK()-start,memory=self.account())


def launch():
    global observer
    spec,text=resources()
    limits=spec["limits"]
    gpu=LANE=="gpu"
    if gpu:
        limits["bytes"]=min(limits["bytes"],LIMIT)
        class SharedPool(text.Pool):
            reserved=0
            floor=None

            def admit(self, extra):
                # Before loading, no planned KV pages exist. At segment boundaries
                # the only live MLX tensors above the two models are retained plans.
                active=self.mx.get_active_memory()
                realized=0 if self.floor is None else min(limits["held_plan"],max(0,active-self.floor))
                self.remaining=extra-realized
                current=max(self.process.memory_info().rss,active+self.mx.get_cache_memory()+self.host)
                peer=observer
                occupied=0
                if peer and self.reserved:
                    try:
                        occupied=min(self.reserved-limits["extra_transfer"],peer[1].memory_info().rss)
                    except psutil.Error:
                        pass
                free=self.machine().available-limits["reserve_free"]-(self.reserved-occupied)
                self.spare=min(self.capacity-current,free)-self.remaining
                if self.spare<0:
                    raise text.Unavailable("memory_shortfall/"+str(-self.spare))
                return current

            def account(self,retained=None):
                self.mx.synchronize()
                used=self.admit(self.minimum+self.extra if retained is None else retained)
                peak=max(used,self.host+self.mx.get_peak_memory())
                if self.floor is None:
                    peak=max(peak,resource.getrusage(resource.RUSAGE_SELF).ru_maxrss)
                if peak>self.capacity:
                    raise text.Unavailable("peak_exceeded/"+str(peak-self.capacity))
                self.mx.reset_peak_memory()
                return dict(active=self.mx.get_active_memory(),peak=peak,capacity=self.capacity,
                            used=used,retained=self.remaining,spare=self.spare)

            def resize(self, ceiling, reserve):
                old=self.reserved,self.capacity
                self.reserved,self.capacity=reserve,ceiling-reserve
                try:
                    if reserve<0 or self.capacity<=self.host:
                        raise text.Unavailable("budget")
                    memory=self.account()
                except text.Unavailable:
                    self.reserved,self.capacity=old
                    return None
                self.mx.set_memory_limit(self.capacity-self.host)
                return memory

        pool=SharedPool(spec)
        sizes=pool.load()
        pool.floor=pool.mx.get_active_memory()
        capacity=pool.capacity
        class Execution(text.Execution):
            def encode(self,kind,request,ends=None):
                ids=super().encode(kind,request,ends)
                self.lengths.append(len(ids))
                return ids
        worker=Execution(pool)
        threading.Thread(target=sample,daemon=True).start()
    else:
        worker=pool=Accelerator(spec,text)
        sizes=dict(choose=spec["auxiliary"]["mapped"])
    emit("ready",allocations=sizes,memory=pool.account())
    leases={}
    reader=sys.stdin.buffer
    while True:
        if not gpu and worker.slot:
            worker.expire()
            if worker.slot and not select.select([sys.stdin.buffer],[],[],.01)[0]:
                continue
        frame=reader.readline(limits["frame_bytes"]+1)
        if not frame:
            return
        if len(frame)>limits["frame_bytes"] or not frame.endswith(b"\n"):
            raise ValueError("frame_limit")
        if frame.endswith(b"\x18\n"):
            del frame
            continue
        req=json.loads(frame)
        del frame
        if any(req[k]!=v for k,v in IDENTITY.items()):
            raise ValueError("generation")
        run,token,operation=req["run"],req["lease"],req["op"]
        if operation in ("prepare","infer"): req["_cpu"]=time.process_time_ns()
        if operation=="acquire":
            if run in leases:
                raise ValueError("duplicate")
            try:
                memory=pool.account(pool.minimum+pool.extra+limits["lease"]) if gpu else pool.account()
                if gpu:
                    pool.extra+=limits["lease"]
                leases[run]=token
                emit("acquired",req,memory=memory)
            except text.Unavailable as failure:
                emit("refused",req,reason=str(failure))
        elif operation=="release" and run not in leases:
            emit("released",req)
        elif leases.get(run)!=token:
            raise ValueError("unleased")
        elif operation=="release":
            if gpu:
                pool.extra-=limits["lease"]
                for key in list(worker.plans):
                    if key[0]==run:
                        del worker.plans[key]
            elif worker.slot and worker.slot[1]["run"]==run:
                worker.clear()
            del leases[run]
            try:
                memory=pool.account()
            except text.Unavailable:
                emit("released",req)
            else:
                emit("released",req,memory=memory)
        elif operation=="budget" and gpu:
            memory=pool.resize(capacity,int(req["reserve"]))
            if memory is None:
                emit("refused",req,reason="auxiliary_budget")
            else:
                emit("budgeted",req,memory=memory)
        elif operation=="observe" and gpu:
            try:
                observer=(req["peer"],psutil.Process(req["pid"])) if req["pid"] else None
            except psutil.Error:
                observer=None
            emit("observing",req)
        elif operation=="forget" and gpu:
            worker.plans.pop((run,req["attempt"]),None)
            emit("forgotten",req)
        elif operation=="prepare" and not gpu:
            worker.prepare(req)
        elif operation=="discard" and not gpu:
            if worker.slot and worker.slot[1]["preparation"]==req["preparation"]:
                worker.slot=None
            emit("discarded",req)
        elif operation=="infer" and gpu:
            worker.lengths=[]
            def reply(kind,**body):
                sizes=iter(worker.lengths)
                for row in body["rows"]:
                    if row["segment"]==0 and row.get("reason") not in ("context_limit","unmapped_input"):
                        row["length"]=next(sizes,0)
                emit(kind,req,**body)
            text.publish=reply
            worker.infer(req)
        elif operation=="infer":
            worker.infer(req)
        else:
            raise ValueError("operation")
        del req


if __name__=="__main__":
    try:
        launch()
    except Exception as exc:
        reason=str(exc)
        if reason.partition("/")[0] not in {"memory_shortfall","peak_exceeded","platform","runtime",
                "channel","adapter","profile","files","asset","auxiliary_peak","metal_required","system",
                "chip","graph","graph_load","auxiliary_execution","operators","choose_precision","plan_precision"}:
            reason="worker_failed"
        emit("failed",reason=reason)
