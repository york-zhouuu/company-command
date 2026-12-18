"""Offline consistency checks for inputs, eligibility, adjudication, and published results."""
import hashlib
import json
from pathlib import Path
import unittest
from run import ROOT,suite
from cycle import validate, run_cycle, reference, make_cases
from battle import grade, dump, parse, opening, rescue
from protocol import normalize, instruct
from choice import entries

def readlines(p):
    return [json.loads(l) for l in p.read_text().splitlines()]

class Checks(unittest.TestCase):
    def test_arbitration(self):
        c=opening()
        for actor in ["我方","对手"]:
            req=dict(actor=actor,epoch=2,op="CONTEST",turn="O0",expires_ms=2000)
            def check(now=1600,busy=False,**kw):
                return validate({**req,**kw}, actor,2,c,now,busy)
            self.assertEqual(check(),"受理")
            for value in [check(epoch=1),check(actor="别人"),check(now=2000),
                          check(busy=True),check(turn="H1"),check(op="UNKNOWN")]:
                self.assertNotEqual(value,"受理")
    def test_goldens(self):
        for letter in "AB":
            v=letter=="B"
            story=run_cycle(reference,variant=v)
            self.assertEqual(story,json.loads((ROOT/"fixtures"/f"golden-{letter}.json").read_text()))
            self.assertTrue(story["acceptance"])
            self.assertEqual(story["world"]["撤离伤员"],3 if v else 1)
            self.assertTrue(all(s["checked"]["joint"] for s in story["steps"]))
            self.assertGreater(story["player_receipt"]["delivered_at"],story["accepted_at"])
            self.assertIsNotNone(story["steps"][3]["after"]["在途救援"])
            self.assertEqual(story["steps"][3]["after"]["带回伤员"],0)
            for step in story["steps"]:
                self.assertLess(step["delivered_ms"],step["resolved_at"]*1000)
    def test_hidden_facts(self):
        a,b=[run_cycle(reference,variant=v)["steps"] for v in (False,True)]
        for i in [0,1]:
            self.assertEqual(a[i]["messages"],b[i]["messages"])
        self.assertNotEqual(a[2]["messages"],b[2]["messages"])
        self.assertNotIn("旧录音在循环",dump(a[3]["messages"]))
        self.assertIn("旧录音在循环",dump(a[4]["messages"]))
        def no_tool(msg,c):
            return dict(raw="",ms=100) if c.key=="V0" else reference(msg,c)
        missing=run_cycle(no_tool,variant=True)["steps"][2]["messages"]
        self.assertNotIn("最后一船已经离岸，船上还活着的都带走了",dump(missing))
    def test_wire(self):
        c=opening()
        raw=dump(c.sample())
        bracket=raw.replace('"C3"','"[C3]"')
        self.assertEqual(normalize(dict(raw=bracket))["raw"],raw)
        for invalid in (raw+raw, "["+raw+"]", raw+"ok", raw.replace('"C3"','"C8"'),
                        raw.replace('{"op":','{"op":"DEFER","op":')):
            self.assertIsNone(parse(normalize(dict(raw=invalid))["raw"],c)[0])
        self.assertEqual(len(rescue(tie=True).good),2)
        for card in make_cases():
            self.assertTrue(set(card.good)<=set(card.menu))
    def test_inputs(self):
        cases=list(suite())
        self.assertEqual(len(cases),40)
        for pre in ["","v2-"]:
            data=readlines(ROOT/"fixtures"/(pre+"inputs.jsonl"))
            self.assertEqual(data,[dict(id=i,messages=instruct(m) if pre else m) for i,c,m,g in cases])
            self.assertTrue(all(set(x)=={"id","messages"} for x in data))
    def test_model_scores_and_replays(self):
        for name in ["q","lfm"]:
            for ver in ["","-v2"]:
                folder=ROOT/"results"/(name+ver)
                scores=readlines(folder/"scores.jsonl")
                self.assertEqual(len(scores),40)
                meta=json.loads((folder/"configuration.json").read_text())
                for file,sha in meta["sources"].items():
                    self.assertEqual(hashlib.sha256((ROOT/file).read_bytes()).hexdigest(),sha)
                for (i,c,m,g),r in zip(suite(),scores):
                    self.assertEqual(r["id"],i)
                    wire=instruct(m) if ver else m
                    self.assertEqual(hashlib.sha256(dump(wire).encode()).hexdigest(),r["inputs_sha256"])
                    self.assertEqual(grade(c,r["result"]),r["score"])
                for letter in "AB":
                    rec=json.loads((folder/f"cycle-{letter}.json").read_text())
                    steps=iter(rec["steps"])
                    def replay(m,c):
                        step=next(steps)
                        self.assertEqual(m,step["messages"])
                        if ver: self.assertEqual(instruct(m),step["result"]["sent"])
                        return step["result"]
                    self.assertEqual(rec,run_cycle(replay,variant=letter=="B"))
                    self.assertEqual(rec["world"]["待救者死亡"]+rec["world"]["带回伤员"],6)
                    self.assertEqual(rec["world"]["渡口未救出"]+rec["world"]["渡口脱险"],7)
            restricted=readlines(ROOT/"results"/(name+"-choice")/"scores.jsonl")
            self.assertEqual(len(restricted),32)
            for (i,c,msg,labels),r in zip(entries(),restricted):
                sel=r["result"]
                self.assertEqual(sel["op"],labels[sel["choice"]])
                self.assertEqual(sel["op"] in c.good,r["right"])
            self.assertEqual(len(readlines(ROOT/"results"/name/"tools.jsonl")),2)

if __name__=="__main__":
    unittest.main(verbosity=2)
