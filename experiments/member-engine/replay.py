"""Use the real game clock, progress, memory and assignment in a disposable snapshot."""
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
from scenarios import HERE, STATION

def run(keys):
    batch = []
    refs = []
    for key in keys:
        path = HERE/"results"/(key+".jsonl")
        for row in map(json.loads,path.read_text().splitlines()[1:]):
            if row["group"]=="C3-station":
                batch.append([row["id"],row["pick"],round(row["ms"]*1000)])
                refs.append([key,row["id"],row["n"]])
    assert len(batch)==52*len(keys)
    with tempfile.TemporaryDirectory() as tmp:
        game = Path(tmp)/"game"
        shutil.copytree(HERE.parents[1]/"game",game,ignore=shutil.ignore_patterns(".godot",".git"))
        for f,sha in STATION["source"]["sha256"].items():
            if hashlib.sha256((game/f).read_bytes()).hexdigest()!=sha:
                raise RuntimeError("Snapshot changed: "+f)
        shutil.copyfile(HERE/"delayed.gd",game/"delayed.gd")
        (game/"choices.json").write_text(json.dumps(batch))
        def check(script, token):
            cmd = [os.environ.get("GODOT","/Applications/Godot.app/Contents/MacOS/Godot"),
                   "--headless","--path",str(game),"--script","res://"+script,
                   "--quit-after","200","--log-file",tmp+"/run.log"]
            log = subprocess.check_output(cmd,env=dict(os.environ,HOME=tmp),
                                          stderr=subprocess.STDOUT,text=True,timeout=90)
            if "SCRIPT ERROR" in log or token not in log:
                raise RuntimeError(log[:1200])
            return next(l for l in log.splitlines() if l.startswith(token))
        pause = check("checks/pause.gd","PASS ")
        answer = json.loads(check("delayed.gd","RESULT ")[7:])
        assert len(answer["rows"])==len(refs)
        answer["pause"] = pause
        answer["rows"] = [dict(model=k,id=i,n=n,**r) for (k,i,n),r in zip(refs,answer["rows"])]
        return answer

if __name__=="__main__":
    answer = run(["kev","zh","nano","g2","g4"])
    (HERE/"results"/"replay.json").write_text(json.dumps(answer,ensure_ascii=False,indent=1)+"\n")
    print(answer["pause"],len(answer["rows"]),answer["stale"])
