"""Apply exactly the same new questions to the remaining small comparators."""
import sys
from pathlib import Path
import json
import evaluate
from evaluate import source_hashes,chat_test,restricted
from arena import CONTEXT,ROOT,write
from local import Engine,Chat,digest

SMALL=("lfm","q2","m2")
def prior_sources():
    return dict(source_hashes(),**{"zero-hour-expansion/previous.py":digest(Path(__file__)),
                                   "zero-hour-context/snapshots.json":digest(CONTEXT/"snapshots.json")})

class Previous(Engine):
    choose=Chat.choose

if __name__=="__main__":
    key,path=sys.argv[1:]
    if key not in SMALL:raise ValueError(key)
    previous=json.loads((CONTEXT/"results"/key/"config.json").read_text())
    model=Previous(key,path)
    if any(model.info[k]!=previous[k] for k in ("sha256","backend","packages","bits")):
        raise ValueError("Previous configuration differs")
    model.info.update(key=key,sources=prior_sources(),training=False,bytes=model.info["weights_bytes"])
    model.info["warm_choice"]=model.choose(dict(state="自测",instructions="选一个字母。",
                                          criteria=dict(A="甲",B="乙",C="丙")))
    folder=ROOT/"results"/key
    folder.mkdir(exist_ok=False,parents=True)
    write(folder/"config.json",model.info)
    evaluate.BASELINES+=SMALL
    chat_test(model,key,folder)
    restricted(model,key,folder)
    print("complete",key,flush=True)
