#!/bin/zsh
set -eu
cd -- "${0:A:h}"
mkdir -p .work/free views/free/{shots,feedback}
save=$(mktemp -d "$PWD/.work/free/retest.XXXXXXXX")
cp -R views/free "$save/evidence"
ok=no
function finish_comparison() {
    if [[ $ok == no ]]; then
        print '复测未完成，恢复已保存的这轮对照。'
        cp -R "$save/evidence/." views/free/
    fi
    if [[ "$save" == "$PWD"/.work/free/retest.* ]]; then rm -rf -- "$save"; fi
}
trap finish_comparison EXIT
opts=(--resolution 256x164 --disable-vsync --audio-driver Dummy --disable-render-loop --script res://free/offscreen.gd --)
if [[ ${1-} == --all ]]; then
    .mlx/bin/python -B free_plan.py
    for mode in --direct --brief --quota --retry; do
        ./启动墙体实验.command "${opts[@]}" --plan "$mode"
    done
fi
./启动墙体实验.command "${opts[@]}" --plan
./启动墙体实验.command "${opts[@]}" --photos
./启动墙体实验.command --headless --script res://free/check.gd
./启动墙体实验.command "${opts[@]}" --timing
./启动墙体实验.command "${opts[@]}" --timing --underfire
.venv/bin/python -B free_check.py
if [[ -x "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome" ]] && command -v node >/dev/null; then
    node free_gallery.mjs
fi
ok=yes
print '复测完成，请查看 自由布置.html'
