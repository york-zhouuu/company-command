"""Resumable download of data only. Every local file must match the pinned revision."""
from concurrent.futures import ThreadPoolExecutor, as_completed
from pathlib import Path
import json, time, subprocess, argparse, shutil
from fetch import verify

ROOT = Path(__file__).resolve().parent
MODEL = ROOT / '.models/klein'
SPEC = json.loads((ROOT / 'klein_weights.json').read_text())
CHUNK = 16 << 20


def part(name, start):
    return (MODEL / '.parts' / name / str(start))


def download(job):
    name, offset, size = job
    file = part(name, offset)
    file.parent.mkdir(exist_ok=True, parents=True)
    total = SPEC['files'][name]['size']
    for attempt in range(10):
        have = file.stat().st_size if file.exists() else 0
        if have == size: return
        host = 'hf-mirror.com' if attempt % 3 == 1 else 'huggingface.co'
        url = f"https://{host}/{SPEC['id']}/resolve/{SPEC['sha']}/{name}"
        tmp = file.with_suffix('.more')
        cmd = ['curl','--proto','=https','-fsSL','--connect-timeout','18','--max-time','150',
               '--speed-time','32','--speed-limit','16000','--max-filesize',str(max(size-have,1048576)),
               '-o',str(tmp),'-w','%{http_code}']
        if total!=size or have: cmd += ['--range',f'{offset+have}-{offset+size-1}']
        r = subprocess.run(cmd+[url],capture_output=True)
        if (r.stdout==b'206' or (r.stdout==b'200' and total==size and not have)) and tmp.exists() and 0<tmp.stat().st_size<=size-have:
            with tmp.open('rb') as a,file.open('ab') as b: shutil.copyfileobj(a,b)
            tmp.unlink()
            if file.stat().st_size==size:return
        print('retry',name,offset,attempt+1,r.stdout.decode(),flush=True)
        time.sleep(min(10,attempt+1))
    raise RuntimeError((name,offset))


def ensure(jobs):
    pending = [(n,r) for n,r in SPEC['files'].items() if not verify(MODEL/n,r)]
    if not jobs and pending:raise ValueError('Missing/invalid: '+', '.join(n for n,_ in pending))
    if not pending: return
    pieces = [(n,i,min(CHUNK,r['size']-i)) for n,r in pending for i in range(0,r['size'],CHUNK)]
    pieces.sort(key=lambda p:(p[1],p[2]))
    start=time.monotonic()
    done=0
    with ThreadPoolExecutor(jobs) as pool:
        futures={pool.submit(download,p):p for p in pieces}
        for k,future in enumerate(as_completed(futures),1):
            future.result()
            done+=futures[future][2]
            if k%5==0 or k==len(pieces):
                print(f'{k}/{len(pieces)} {done/1e6:.0f} MB {time.monotonic()-start:.1f}s',flush=True)
    for name,row in pending:
        output=MODEL/name
        output.parent.mkdir(exist_ok=True,parents=True)
        tmp=output.with_suffix('.verified.tmp')
        with tmp.open('wb') as out:
            for i in range(0,row['size'],CHUNK):
                with part(name,i).open('rb') as source:shutil.copyfileobj(source,out)
        if not verify(tmp,row):raise RuntimeError('Invalid digest: '+name)
        tmp.replace(output)
        for i in range(0,row['size'],CHUNK): part(name,i).unlink()
        print('Verified',name,flush=True)


if __name__=='__main__':
    p=argparse.ArgumentParser()
    p.add_argument('--download',action='store_true')
    p.add_argument('--jobs',type=int,default=8)
    args=p.parse_args()
    ensure(args.jobs if args.download else 0)
    print('PASS',SPEC['id'],len(SPEC['files']),'files')
