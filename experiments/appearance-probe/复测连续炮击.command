#!/bin/zsh
set -eu
cd -- "${0:A:h}"
.venv/bin/python -B fetch.py
mkdir -p .work/salvo views/salvo
saved=$(mktemp -d "$PWD/.work/salvo/snapshot.XXXXXXXX")
cp -R views/salvo "$saved/results"
ok=no
function finish_salvo_check() {
    if [[ $ok == no ]];then
        echo "复测中断，恢复上次的实测数据" >&2
        cp -R "$saved/results/." views/salvo/
    fi
    if [[ "$saved" == "$PWD"/.work/salvo/snapshot.* ]];then
        rm -rf -- "$saved"
    fi
}
trap finish_salvo_check EXIT
args=(--resolution 1280x820 --audio-driver Dummy --always-on-top --position 330,120 --disable-vsync res://salvo.tscn -- --salvo-trial)
./启动墙体实验.command "${args[@]}"
./启动墙体实验.command "${args[@]}" --gallery
./启动墙体实验.command --headless --script res://salvo_sheet.gd
.venv/bin/python -B measure_salvo.py
.venv/bin/python -B test_salvo.py
ok=yes
