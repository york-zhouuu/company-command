#!/bin/zsh
set -eu
cd -- "${0:A:h}"
mkdir -p .work/house views/house/{input,raw,play}
save=$(mktemp -d "$PWD/.work/house/archive.XXXXXXXX")
cp -R views/house "$save/results"
ok=no
function finish_house_run() {
    if [[ $ok == no ]]; then
        print '本轮未完成，恢复上次结果。'
        cp -R "$save/results/." views/house/
    fi
    if [[ "$save" == "$PWD"/.work/house/archive.* ]]; then rm -rf -- "$save"; fi
}
trap finish_house_run EXIT
.klein/bin/python -B fetch_klein.py
if [[ "${1-}" == --regenerate ]]; then
    .venv/bin/python -B fetch.py
    ./启动墙体实验.command --resolution 480x320 --audio-driver Dummy --disable-vsync --script res://house/guide.gd
    .klein/bin/python -B house_generate.py
    .venv/bin/python -B house_generate.py sdxs
fi
args=(--resolution 256x164 --disable-vsync --audio-driver Dummy --disable-render-loop --script res://house/offscreen.gd --)
./启动墙体实验.command "${args[@]}" --photos
./启动墙体实验.command --headless --script res://house/check.gd
./启动墙体实验.command "${args[@]}" --trial
.venv/bin/python -B house_check.py
if [[ -x "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome" ]] && command -v node >/dev/null; then
    node house_gallery.mjs
fi
ok=yes
print '已完成。打开 整栋民房.html 查看结果。'
