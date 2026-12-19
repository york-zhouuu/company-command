#!/bin/zsh
set -eu
cd -- "${0:A:h}"
.venv/bin/python -B fetch.py
mkdir -p .work/street views/street
save=$(mktemp -d "$PWD/.work/street/backup.XXXXXXXX")
cp -R views/street "$save/evidence"
ok=no
function finish_street_run() {
    if [[ $ok == no ]]; then
        print "本次没有取得完整结果，恢复上一轮实测。"
        cp -R "$save/evidence/." views/street/
    fi
    if [[ "$save" == "$PWD"/.work/street/backup.* ]];then rm -rf -- "$save";fi
}
trap finish_street_run EXIT
.venv/bin/python -B street_model.py prepare
./启动墙体实验.command --headless --script res://street/check_lane.gd
args=(--resolution 1280x820 --audio-driver Dummy --disable-vsync --always-on-top --position 220,110 res://street/home.tscn --)
./启动墙体实验.command "${args[@]}" --bench
./启动墙体实验.command "${args[@]}" --bench --uncapped
./启动墙体实验.command "${args[@]}" --photos
./启动墙体实验.command --headless --script res://street/check_view.gd
.venv/bin/python -B measure_street.py
ok=yes
print "完成。请重新打开 临街民房.html 查看实测。"
