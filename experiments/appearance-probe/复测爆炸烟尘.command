#!/bin/zsh
set -eu
cd -- "${0:A:h}"
mkdir -p .work/blast views/blast
if [[ -z "${FFMPEG-}" && ! -x .work/blast/encoder/imageio_ffmpeg/binaries/ffmpeg-macos-aarch64-v7.1 ]]; then
    if command -v ffmpeg >/dev/null; then
        export FFMPEG="$(command -v ffmpeg)"
    else
        print '请先准备带 drawtext 的 FFmpeg。可按《爆炸烟尘说明》安装本机编码器。'
        exit 1
    fi
fi
command -v node >/dev/null
backup=$(mktemp -d "$PWD/.work/blast/retest.XXXXXXXX")
cp -R views/blast "$backup/videos"
cp -R wall/data/blast "$backup/bank"
ok=no
function finish_blast() {
    if [[ $ok == no ]]; then
        print '复测中断，恢复原始素材与上次记录。'
        cp -R "$backup/videos/." views/blast/
        cp -R "$backup/bank/." wall/data/blast/
    fi
    if [[ "$backup" == "$PWD"/.work/blast/retest.* ]]; then
        .venv/bin/python -B -c 'import shutil,sys; shutil.rmtree(sys.argv[1])' "$backup"
    fi
}
trap finish_blast EXIT
if [[ "${1-}" == --regenerate ]]; then
    .klein/bin/python -B blast_materials.py
    .venv/bin/python -B blast_flow.py
fi
opts=(--resolution 256x164 --disable-vsync --audio-driver Dummy --disable-render-loop --script res://blast/offscreen.gd --)
./启动墙体实验.command "${opts[@]}" --bench
./启动墙体实验.command "${opts[@]}" --audit --cost
./启动墙体实验.command "${opts[@]}" --film
./启动墙体实验.command "${opts[@]}" --audit --checkplay
node blast_movie.mjs
.venv/bin/python -B blast_check.py
if [[ -x '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome' ]]; then
    node blast_gallery.mjs
fi
ok=yes
print '已导出 爆炸烟尘.html 和 views/blast/compare.mp4。'
