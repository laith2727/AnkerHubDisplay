#!/bin/sh
# Run FFmpeg and show its progress on the hub.
#   examples/ffmpeg-progress.sh input.mov output.mp4 [ffmpeg output options...]
[ $# -ge 2 ] || { echo "usage: $0 input output [ffmpeg options]" >&2; exit 2; }
in=$1 out=$2
shift 2
anker=${ANKER_DISPLAY:-$HOME/.local/bin/anker-display}
name=$(basename "$out" | cut -c1-24)
total=$(ffprobe -v error -show_entries format=duration -of csv=p=0 "$in" | awk '{printf "%d", $1 * 1000000}')
[ "${total:-0}" -gt 0 ] || { echo "cannot read duration of $in" >&2; exit 1; }
status=$(mktemp)
last=-1
{ ffmpeg -v error -nostdin -nostats -progress pipe:1 -i "$in" "$@" "$out"; echo $? > "$status"; } |
while IFS='=' read -r key value; do
    [ "$key" = out_time_us ] && [ "$value" != N/A ] || continue
    step=$((value * 10 / total)) # one card per 10 %, to spare the hub's storage
    [ "$step" -gt "$last" ] && [ "$step" -lt 10 ] || continue
    last=$step
    "$anker" send "Export" "$name: $((step * 10)) %" --progress "0.$step" --seconds 600 >/dev/null 2>&1 &
done
code=$(cat "$status")
rm -f "$status"
if [ "$code" = 0 ]; then
    "$anker" send "Export" "$name ist fertig" --progress 1 --color 7FB069 >/dev/null 2>&1
else
    "$anker" send "Export" "$name ist fehlgeschlagen" --color E06C75 >/dev/null 2>&1
fi
exit "$code"
