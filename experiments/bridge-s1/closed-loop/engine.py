from pathlib import Path
from contextlib import contextmanager
import os, subprocess, json, tempfile, shutil, select

HERE = Path(__file__).resolve().parent
SOURCE = HERE.parents[2]/'game'/'bridges'
GODOT = os.getenv("GODOT") or shutil.which('godot') or "/Applications/Godot.app/Contents/MacOS/Godot"

@contextmanager
def referee():
    with tempfile.TemporaryDirectory() as td:
        root=Path(td)
        (root/'bridges').mkdir()
        (root/'project.godot').write_text('config_version=5\n[application]\nconfig/name="S1 replay"\n')
        for name in ('field.gd','engagement.gd'):
            shutil.copyfile(SOURCE/name,root/'bridges'/name)
        shutil.copyfile(HERE/'exchange.gd',root/'exchange.gd')
        proc=subprocess.Popen([GODOT,'--headless','--path',td,'--script','res://exchange.gd'],
                              env={**os.environ,'HOME':td},stdin=subprocess.PIPE,stdout=subprocess.PIPE,
                              text=True,bufsize=1)
        def fire(units,targets,start,end):
            proc.stdin.write(json.dumps(dict(units=units,targets=targets,start=start,end=end))+'\n')
            proc.stdin.flush()
            while True:
                if not select.select([proc.stdout],[],[],8)[0]:
                    raise TimeoutError('Godot exchange')
                line=proc.stdout.readline()
                if not line:
                    raise RuntimeError('Godot stopped')
                if line.startswith('BATTLE '):
                    return json.loads(line[7:])
        try:
            yield fire
        finally:
            if proc.poll() is None:
                proc.stdin.write('END\n')
                proc.stdin.flush()
                try:
                    proc.wait(2)
                except subprocess.TimeoutExpired:
                    proc.kill()
                    proc.wait()
