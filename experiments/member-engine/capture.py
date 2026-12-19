"""Export a fresh comparison file without touching the working game."""
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile

HERE = Path(__file__).resolve().parent

def capture(dest):
    with tempfile.TemporaryDirectory() as tmp:
        game = Path(tmp)/"game"
        shutil.copytree(HERE.parents[1]/"game", game, ignore=shutil.ignore_patterns(".godot",".git"))
        files = {str(f.relative_to(game)):hashlib.sha256(f.read_bytes()).hexdigest()
                 for f in sorted(game.rglob("*.gd")) if "checks" not in f.parts and "ui" not in f.parts}
        shutil.copyfile(HERE/"export.gd",game/"export.gd")
        cmd = [os.environ.get("GODOT","/Applications/Godot.app/Contents/MacOS/Godot"),
               "--headless","--path",str(game),"--script","res://export.gd",
               "--quit-after","200","--log-file",tmp+"/export.log"]
        log = subprocess.check_output(cmd, env=dict(os.environ,HOME=tmp),
                                      stderr=subprocess.STDOUT,text=True,timeout=30)
        if "SCRIPT ERROR" in log or "EXPORT " not in log:
            raise RuntimeError(log[:2000])
        payload = json.loads(next(l[7:] for l in log.splitlines() if l.startswith("EXPORT ")))
        payload["source"] = dict(godot=log.splitlines()[0],sha256=files)
        dest.write_text(json.dumps(payload,ensure_ascii=False,sort_keys=True,indent=2)+"\n")

if __name__ == "__main__":
    capture(Path(sys.argv[1]))
