#!/bin/bash
# regressions.sh <game folder> <out folder>: game runs for the faults players reported on 0.4.0, hidden, muted, on a
# scratch save, each killed after its time. Output (logs) goes to <out folder> only: it describes the game.
#   movie_end       the opening plays to its end, unskipped: both decoders stop and the game goes on to its first 3D
#                   scene. 0.3.0-0.4.0 held a movie's last frame for good (the first stage's car scene); the stage tour
#                   skips the opening, so it never saw a movie end by itself.
#   cache_reload    a start loads the whole pipeline cache on disk. 0.4.0 read one over 2 GiB as nothing on Windows and
#                   then saved a small one over it: every start after that built its pipelines during play.
#   no_device_lost  none of these runs lost the GPU.
#   WORK=<folder> the runs' folder (its cache/ is the one loaded; default ../work/kfl), EXE=<runtime> (default
#   $WORK/build/ForgottenLandRecomp.exe), LARECOMP_GAME_LIB (default build/lasgame.dll, relative to WORK)
set -u
GAME=$(cd "${1:?usage: regressions.sh <game folder> <out folder>}" && pwd)
OUT=${2:?usage: regressions.sh <game folder> <out folder>}
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
WORK=$(cd "${WORK:-$ROOT/../work/kfl}" && pwd)
EXE=${EXE:-$WORK/build/ForgottenLandRecomp.exe}
mkdir -p "$OUT" && OUT=$(cd "$OUT" && pwd)
win() { cygpath -m "$1" 2>/dev/null || echo "$1"; }
[ -x "$EXE" ] || { echo "no $EXE (set WORK or EXE)"; exit 2; }
failed=0

run() {  # run <name> <seconds> <input>: one game run, log in $OUT/<name>.log
    rm -rf "$OUT/save-$1" && mkdir -p "$OUT/save-$1"
    (
        cd "$WORK" || exit 2
        export PATH="/c/msys64/ucrt64/bin:$PATH"
        export LARECOMP_NO_LAUNCHER=1 LARECOMP_GAME_LIB=${LARECOMP_GAME_LIB:-build/lasgame.dll} LARECOMP_HIDDEN=1
        export LARECOMP_NO_AUDIO=1 LARECOMP_NO_USER_INPUT=1 LARECOMP_SAVE_DIR="$(win "$OUT/save-$1")" LARECOMP_INPUT="$3"
        timeout "$2" "$EXE" "$GAME" --play > "$OUT/$1.log" 2>&1
    )
}
verdict() {  # verdict <name> <ok 0/1> <what>
    if [ "$2" = 1 ]; then echo "PASS     $1: $3"; else echo "FAIL     $1: $3"; failed=$((failed + 1)); fi
}

# (online prompt and difficulty only: the opening then plays, 76.5 s, nothing presses a button during it)
run movie_end 240 "880:LEFT:8,950:A:8,1400:A:8,1800:A:8"
r=$(awk '/\[movie\] open .*EventMovie\/Opening/ { o = 1 }
         o && /\[movie\] decoder video stopped/ { s = 1 }
         s && /^\[vk\] t=/ && match($0, /\([0-9]+ draws/) { if (substr($0, RSTART + 1, RLENGTH - 7) + 0 >= 10000) d = 1 }
         END { print (o && s && d) ? 1 : 0, o + 0, s + 0, d + 0 }' "$OUT/movie_end.log")
verdict movie_end "${r%% *}" "opened, stopped, 3D after: ${r#* }"

f="$WORK/cache/vk_pipelines.bin"
[ -f "$f" ] || run cache_seed 90 "880:LEFT:8,950:A:8,1400:A:8,1800:A:8,2600:A:8,2700:PLUS:8,2800:B:8,3400:A:8"
size=$(stat -c %s "$f" 2>/dev/null || echo 0)
run cache_reload 40 ""
loaded=$(sed -n 's/^\[vk\] pipeline cache: loaded \([0-9]*\) bytes.*/\1/p' "$OUT/cache_reload.log" | head -1)
verdict cache_reload "$([ "$size" -gt 0 ] && [ "${loaded:-0}" = "$size" ] && echo 1 || echo 0)" \
    "$size bytes on disk, ${loaded:-none} loaded"

lost=$(grep -l -a -E '^FATAL|^\[crash\]|device lost' "$OUT"/*.log 2>/dev/null | wc -l)
verdict no_device_lost "$([ "$lost" = 0 ] && echo 1 || echo 0)" "$lost run(s) with a FATAL line"
[ "$failed" = 0 ]
