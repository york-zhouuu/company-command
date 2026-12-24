"""Install the pinned, offline X3 runtime outside the Godot resource tree."""
from pathlib import Path
import hashlib
import json
import os
import platform
import shutil
import subprocess
import sys
import venv

SOURCE = Path(__file__).resolve().parent
LOCK = SOURCE.parents[1] / 'game/inference/mac-mlx-text-v1.json'
PROFILE = json.loads(LOCK.read_bytes())
HOME = Path.home() / 'Library/Application Support/Company Command/Inference' / PROFILE['id']


def fetch(model, destination):
    destination.mkdir(exist_ok=True)
    for name, expected in model['sha256'].items():
        path = destination / name
        partial = path.with_suffix(path.suffix + '.partial')
        if not path.exists():
            url = f"https://huggingface.co/{model['repo']}/resolve/{model['revision']}/{name}"
            print('Installing', model['repo'], name, flush=True)
            subprocess.run(['/usr/bin/curl', '--fail', '--silent', '--show-error', '--location',
                            '--proto', '=https', '--proto-redir', '=https', '--retry', '4',
                            '--continue-at', '-', '--output', str(partial), url], check=True)
        with (path if path.exists() else partial).open('rb') as stream:
            if hashlib.file_digest(stream, 'sha256').hexdigest() != expected:
                if not path.exists():
                    partial.unlink()
                raise ValueError(f'Unapproved asset: {path}')
        if not path.exists():
            partial.replace(path)


def install():
    if sys.platform != 'darwin' or platform.machine() != PROFILE['platform'] or sys.version_info[:2] != (3, 11):
        raise SystemExit('X3 requires macOS arm64 and Python 3.11')
    os.umask(0o077)
    HOME.mkdir(parents=True, exist_ok=True)
    marker = HOME / 'installed.json'
    if marker.exists() and marker.read_bytes() != LOCK.read_bytes():
        raise SystemExit('Existing release differs. Install a new version separately.')
    env = HOME / 'runtime'
    if not (env / 'bin/python3').exists():
        venv.EnvBuilder(with_pip=True).create(env)
    subprocess.run([str(env / 'bin/python3'), '-I', '-m', 'pip', 'install', '--only-binary=:all:',
                    '--disable-pip-version-check', *[f'{k}=={v}' for k, v in PROFILE['packages'].items()]], check=True)
    for name, model in PROFILE['models'].items():
        fetch(model, HOME / name)
    for name in ('worker.py',):
        if hashlib.sha256((SOURCE / name).read_bytes()).hexdigest() != PROFILE["worker"]:
            raise ValueError("worker_release_mismatch")
        work = HOME / (name + '.new')
        shutil.copyfile(SOURCE / name, work)
        work.replace(HOME / name)
    pending = HOME / 'installed.new'
    pending.write_bytes(LOCK.read_bytes())
    pending.replace(marker)


if __name__ == '__main__':
    install()
