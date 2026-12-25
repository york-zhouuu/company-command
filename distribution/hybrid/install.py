"""Install protocol 2 offline from original assets or fetch the pinned base."""
from pathlib import Path
import argparse
import hashlib
import importlib.util
import importlib.metadata
import json
import os
import platform
import shutil
import subprocess
import sys
import tempfile
import venv

HERE=Path(__file__).resolve().parent
LOCK=HERE.parents[1]/"game/inference/mac-mlx-coreml-text-v2.json"
SPEC=json.loads(LOCK.read_bytes())
BASE=Path.home()/"Library/Application Support/Company Command/Inference"
ROOT=BASE/SPEC["id"]
OLD=BASE/"mac-mlx-text-v1"


def matches(source,expected):
    if source.is_symlink() or not source.is_file():
        return False
    with source.open("rb") as f:
        return hashlib.file_digest(f,"sha256").hexdigest()==expected


def install(root,args):
    source=importlib.util.spec_from_file_location("fetch",HERE.parent/"mlx/install.py")
    download=importlib.util.module_from_spec(source)
    source.loader.exec_module(download)
    site=OLD/"runtime/lib/python3.11/site-packages"
    versions={p.metadata["Name"].lower().replace("_","-"):p.version
              for p in importlib.metadata.distributions(path=[str(site)]) if p.metadata.get("Name")}
    if ((OLD/"runtime/bin/python3").exists() and
            all(versions.get(k)==v for k,v in SPEC["packages"].items())):
        subprocess.run(["/bin/cp","-cR",OLD/"runtime",root/"runtime"],check=True)
    else:
        venv.EnvBuilder(with_pip=True).create(root/"runtime")
        subprocess.run([root/"runtime/bin/python3","-I","-m","pip","install","--only-binary=:all:",
                        *[f"{k}=={v}" for k,v in SPEC["packages"].items()]],check=True)
    for key,model in SPEC["models"].items():
        target=root/key
        target.mkdir()
        for name,digest in model["sha256"].items():
            old=OLD/key/name
            if matches(old,digest):
                subprocess.run(["/bin/cp","-c",old,target/name],check=True)
        download.fetch(model,target)
    for file,key in ((HERE/"channel.py","channel"),(HERE.parent/"mlx/worker.py","worker")):
        if not matches(file,SPEC[key]):
            raise ValueError("executable_version")
        shutil.copyfile(file,root/file.name)
    shutil.copyfile(LOCK,root/"installed.json")


def optional(root,args):
    if args.aux:
        ext=SPEC["auxiliary"]
        chip=subprocess.check_output(["/usr/sbin/sysctl","-n","machdep.cpu.brand_string"],text=True).strip()
        if (platform.mac_ver()[0]==ext["os"] and chip==ext["silicon"] and
                all(matches(args.aux/name,d) for name,d in ext["assets"].items())):
            for name in ext["assets"]:
                target=root/"aux"/name
                target.parent.mkdir(exist_ok=True,parents=True)
                shutil.copyfile(args.aux/name,target)
        else:
            print("Optional component unavailable. Installing the complete GPU package.")


def main():
    parser=argparse.ArgumentParser()
    parser.add_argument("--aux",type=Path)
    parser.add_argument("--default",action="store_true")
    args=parser.parse_args()
    if sys.version_info[:2]!=(3,11) or sys.platform!="darwin" or platform.machine()!="arm64":
        raise SystemExit("Requires Python 3.11 on macOS arm64.")
    os.umask(0o077)
    BASE.mkdir(parents=True,exist_ok=True)
    if not ROOT.exists():
        with tempfile.TemporaryDirectory(dir=BASE) as pending:
            stage=Path(pending)/"release"
            stage.mkdir()
            install(stage,args)
            stage.rename(ROOT)
    elif (ROOT/"installed.json").read_bytes()!=LOCK.read_bytes():
        raise SystemExit("Installation differs. Preserve that version.")
    if args.aux and not (ROOT/"aux").exists():
        with tempfile.TemporaryDirectory(dir=BASE) as pending:
            staged=Path(pending)
            optional(staged,args)
            if (staged/"aux").exists():
                (staged/"aux").rename(ROOT/"aux")
    if args.default:
        pending=BASE/"default.new"
        pending.write_text(SPEC["id"])
        pending.replace(BASE/"default")


if __name__=="__main__":
    main()
