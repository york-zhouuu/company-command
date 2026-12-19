#!/bin/zsh
set -eu
cd -- "${0:A:h}"
export WALL_PROBE_DIR="$PWD"
godot_bin="/Applications/Godot.app/Contents/MacOS/Godot"
if [[ ! -x "$godot_bin" ]];then godot_bin=godot;fi
.klein/bin/python -B fetch_klein.py
mkdir -p .work
backup=$(mktemp -d "$PWD/.work/last-complete.XXXXXXXX")
cp -R views/klein "$backup/views"
cp wall/data/klein/*_4b.png "$backup/"
complete=no
function finish_wall_trial() {
    if [[ $complete == no ]];then
        echo "复测未完成，恢复上次完整的记录。" >&2
        cp -R "$backup/views/." views/klein/
        cp "$backup"/*_4b.png wall/data/klein/
    fi
    if [[ "$backup" == "$PWD"/.work/last-complete.* ]];then
        rm -rf -- "$backup"
    fi
}
trap finish_wall_trial EXIT
args=(--audio-driver Dummy --disable-vsync --always-on-top --position 930,480)
./启动墙体实验.command --resolution 1200x730 "${args[@]}" -- --trial
"$godot_bin" --path "$PWD/../../game" --script "$PWD/bridge_trial.gd" --resolution 1152x720 "${args[@]}"
.klein/bin/python -B analyse_klein.py
for key in tank rifle bomb;do
    record=$key
    if [[ "$key" == tank ]];then record=warm1;fi
    cp "views/klein/${record}_raw.png" "wall/data/klein/${key}_4b.png"
done
.klein/bin/python -B test_klein.py
./启动墙体实验.command --headless --script res://overview.gd -- --4b
complete=yes
