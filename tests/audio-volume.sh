#!/bin/bash
# karchy-audio-output-volume, the volume keys' command (D-283): a step moves
# the loudest channel and keeps the balance, the OSD shows that channel's
# level, and the level stops at 100%, or at 150% with "Allow volume above
# 100%" (D-284). Also the shell's own key step (MediaModel.volumeKeyStep).
# Usage: tests/audio-volume.sh
#
# Changes nothing on the machine: a stand-in pactl that keeps one sink's
# channels in a file, and stand-ins for the sink lookup, the OSD and the
# shell's command.
set -u
root=$(cd "$(dirname "$0")/.." && pwd)

sandbox=$(mktemp -d)
trap 'rm -rf "$sandbox"' EXIT
mkdir -p "$sandbox/bin" "$sandbox/home" "$sandbox/run"
export HOME=$sandbox/home XDG_RUNTIME_DIR=$sandbox/run XDG_CONFIG_HOME=$sandbox/home/.config
export KARCHY_PATH=$root
export PATH=$sandbox/bin:$root/bin:$PATH
state=$sandbox/channels
osd=$sandbox/osd

# The sink's channels as "<name> <raw volume>" lines, and its mute.
cat >"$sandbox/bin/pactl" <<EOF
#!/bin/bash
state=$state
EOF
cat >>"$sandbox/bin/pactl" <<'EOF'
case "$1" in
  get-sink-volume)
    line="Volume:"
    while read -r name raw; do
      line+=" $name: $raw / $(((raw * 100 + 32768) / 65536))% / 0.00 dB,"
    done <"$state"
    echo "${line%,}"
    echo "        balance 0.00"
    ;;
  get-sink-mute) echo "Mute: $(cat "$state.mute" 2>/dev/null || echo no)" ;;
  set-sink-mute) [[ $3 == 0 ]] && echo no >"$state.mute" ;;
  set-sink-volume)
    [[ -z ${REFUSE_VOLUME:-} ]] || exit 1
    shift 2
    mapfile -t names < <(cut -d' ' -f1 "$state")
    # As pactl: one value for every channel, or one per channel, 31 at most.
    (($# <= 31)) || { echo "Invalid number of volume specifications." >&2; exit 1; }
    (($# == 1 || $# == ${#names[@]})) || { echo "wrong channel count" >&2; exit 1; }
    : >"$state.new"
    for name in "${names[@]}"; do echo "$name $1" >>"$state.new"; (($# > 1)) && shift; done
    mv "$state.new" "$state"
    ;;
esac
EOF
printf '#!/bin/bash\necho alsa_output.test\n' >"$sandbox/bin/karchy-audio-output-sink"
printf '#!/bin/bash\necho "$*" >%q\n' "$osd" >"$sandbox/bin/karchy-osd"
chmod +x "$sandbox/bin/"*

failed=0
check() { # check <what> <command>...
  local what=$1
  shift
  if "$@" >/dev/null 2>&1; then return; fi
  echo "FAIL: $what"
  failed=1
}
volume() { "$root/bin/karchy-audio-output-volume" "$@"; }
# Each channel as pactl's percentage (a raw unit of rounding apart is the same).
channels() { while read -r _ raw; do printf '%s ' $(((raw * 100 + 32768) / 65536)); done <"$state"; echo; }
pct() { echo $((($1 * 65536 + 50) / 100)); }

# Centred at 50%.
printf 'front-left %s\nfront-right %s\n' "$(pct 50)" "$(pct 50)" >"$state"
check "raise steps 5" volume raise
check "both channels at 55%" test "$(channels)" = "55 55 "
check "the OSD says 55" grep -q -- '-p 55' "$osd"
check "the OSD is told whose volume it is" grep -q -- '--audio-sink alsa_output.test$' "$osd"

# The right side at 60% of the left: Balance toward the left.
printf 'front-left %s\nfront-right %s\n' "$(pct 50)" "$(pct 30)" >"$state"
check "raise with the balance to the left" volume raise
check "the left is at 55%, the right keeps its share" test "$(channels)" = "55 33 "
check "the OSD reads the loudest channel" grep -q -- '-p 55' "$osd"
check "lower" volume -15
check "both come down together" test "$(channels)" = "40 24 "

# A surround sink: the centre and the LFE move with the rest.
printf 'front-left %s\nfront-right %s\nfront-center %s\nlfe %s\n' "$(pct 80)" "$(pct 40)" "$(pct 80)" "$(pct 80)" >"$state"
check "raise a surround sink" volume +10
check "every channel by its share" test "$(channels)" = "90 45 90 90 "

# The top.
printf 'front-left %s\nfront-right %s\n' "$(pct 98)" "$(pct 49)" >"$state"
check "raise near the top" volume raise
check "stops at 100%, the balance kept" test "$(channels)" = "100 50 "
check "the OSD says 100" grep -q -- '-p 100' "$osd"

# From silence the channels are set alike.
printf 'front-left 0\nfront-right 0\n' >"$state"
check "raise from 0" volume raise
check "both at 5%" test "$(channels)" = "5 5 "
check "the OSD's bar ends at 100" grep -q -- '-x 100' "$osd"

# A sink with more channels than pactl takes values for: one level on all.
for ((i = 0; i < 32; i++)); do echo "aux$i $(pct 40)"; done >"$state"
check "raise a 32-channel sink" volume raise
check "every channel at 45%" test "$(channels | tr ' ' '\n' | sort -u | tr -d '\n')" = "45"
check "the OSD says 45" grep -q -- '-p 45' "$osd"

# A level the sink refuses leaves a muted sink muted.
printf 'front-left %s\nfront-right %s\n' "$(pct 50)" "$(pct 50)" >"$state"
echo yes >"$state.mute"
check "a refused level fails" bash -c '! REFUSE_VOLUME=1 "$0" raise' "$root/bin/karchy-audio-output-volume"
check "and the sink stays muted" test "$(cat "$state.mute")" = "yes"
check "a level that is taken unmutes" volume raise
check "the sink is unmuted" test "$(cat "$state.mute")" = "no"

# Allow volume above 100% (D-284): the keys go to 150 and the OSD's bar with them.
mkdir -p "$HOME/.config/karchy"
printf '{"version": 1, "sound": {"overAmplification": true}}\n' >"$HOME/.config/karchy/shell.json"
printf 'front-left %s\nfront-right %s\n' "$(pct 98)" "$(pct 49)" >"$state"
check "raise past 100 with the setting on" volume raise
check "103%, the balance kept" test "$(channels)" = "103 52 "
check "the OSD's bar ends at 150" grep -q -- '-p 103 -x 150' "$osd"
printf 'front-left %s\nfront-right %s\n' "$(pct 148)" "$(pct 148)" >"$state"
check "raise near 150" volume raise
check "stops at 150%" test "$(channels)" = "150 150 "
# Off again: a level set louder elsewhere comes down to 100 with either key.
printf '{"version": 1, "sound": {"overAmplification": false}}\n' >"$HOME/.config/karchy/shell.json"
check "lower from 150 with the setting off" volume lower
check "at 100%" test "$(channels)" = "100 100 "
check "and the OSD's bar ends at 100 again" grep -q -- '-p 100 -x 100' "$osd"

# The shell's keys take the same steps.
if command -v bun >/dev/null; then
  check "the shell's key step agrees" bun -e '
    const M = require(process.argv[1] + "/tests/lib/qml-js.js").load(process.argv[1] + "/shell/plugins/services/media/MediaModel.js")
    const eq = (a, b) => { if (JSON.stringify(a) !== JSON.stringify(b)) throw new Error(JSON.stringify(a) + " is not " + JSON.stringify(b)) }
    eq(M.volumeKeyStep("raise", 98, true), { percent: 100, muted: false })
    eq(M.volumeKeyStep("raise", 98, false, 150), { percent: 103, muted: false })
    eq(M.volumeKeyStep("raise", 148, false, 150), { percent: 150, muted: false })
    eq(M.volumeKeyStep("lower", 150, false, 100), { percent: 100, muted: false })
    eq(M.volumeKeyStep("lower", 3, false, 100), { percent: 0, muted: false })
    eq(M.volumeKeyStep("mute-toggle", 120, false, 100), { percent: 120, muted: true })
  ' "$root"
fi

# Off brings the levels down by any route, not only Settings' switch: the
# shell's AudioControl caps when the setting it is bound to turns off.
check "the shell caps when the setting turns off, wherever it is changed" \
  grep -q 'onOverAmplificationChanged: if (!overAmplification) Qt.callLater(capLevels)' "$root/shell/Commons/AudioControl.qml"
check "Settings' switch leaves the capping to the shell" \
  bash -c '! grep -q capLevels "$1"' _ "$root/shell/plugins/settings/SoundSection.qml"

# karchy-osd hands the output's name on to the shell, which shows headphones
# for an output that plays through them (tests/audio-ports.js).
printf '#!/bin/bash\nprintf "%%s\\n" "$@" >%q\n' "$sandbox/shell-args" >"$sandbox/bin/karchy-shell"
chmod +x "$sandbox/bin/karchy-shell"
check "karchy-osd takes --audio-sink" "$root/bin/karchy-osd" -i volume-high -p 40 --audio-sink alsa_output.test
check "and the shell gets the output's name" \
  test "$(tail -n 1 "$sandbox/shell-args" 2>/dev/null | jq -r '.audioSink + " " + .icon + " " + .value')" = "alsa_output.test volume-high 40"
check "karchy-osd without it" "$root/bin/karchy-osd" -i brightness -p 50
check "names no output" test "$(tail -n 1 "$sandbox/shell-args" 2>/dev/null | jq -r '.audioSink')" = ""

((failed)) && exit 1
echo "audio-volume: ok"
