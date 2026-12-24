#!/bin/zsh
set -eu
cd -- "${0:A:h}"
mkdir -p .work/post views/post/{shots,onepass}
save=$(mktemp -d "$PWD/.work/post/retest.XXXXXXXX")
cp -R views/post "$save/evidence"
ok=no
function finish_comparison() {
    if [[ $ok == no ]]; then
        print '复测未完成，恢复已保存的这轮对照。'
        cp -R "$save/evidence/." views/post/
    fi
    if [[ "$save" == "$PWD"/.work/post/retest.* ]]; then rm -rf -- "$save"; fi
}
trap finish_comparison EXIT
opts=(--resolution 256x164 --disable-vsync --audio-driver Dummy --disable-render-loop --script res://post/offscreen.gd --)
./启动墙体实验.command "${opts[@]}" --map
.mlx/bin/python -B post_plan.py views/post/onepass --onepass
.mlx/bin/python -B post_plan.py
./启动墙体实验.command --headless --script res://post/check_orders.gd
./启动墙体实验.command "${opts[@]}" --photos
./启动墙体实验.command --headless --script res://post/check.gd
./启动墙体实验.command "${opts[@]}" --timing
./启动墙体实验.command "${opts[@]}" --timing --underfire
.venv/bin/python -B post_check.py
if [[ -x "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome" ]] && command -v node >/dev/null; then
    node post_gallery.mjs
fi
ok=yes
print '复测完成，请查看 三位班长.html'
