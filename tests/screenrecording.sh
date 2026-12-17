#!/bin/bash
# karchy-capture-screenrecording with stand-ins for Hyprland, the picker, the
# recorder and the shell: what gpu-screen-recorder is asked to record. A
# picture larger than 4K is capped, so the recorder stays on H.264: a region by
# its real pixels on the monitors it lies on, a monitor by its own size as it
# is turned, the picked monitor and not the focused one. A region within 4K
# is recorded at its own pixels. What a stopped recording is saved with: its
# index at the front (faststart). And the webcam list its overlay picks from.
# Usage: tests/screenrecording.sh [repo root]
set -uo pipefail
root=$(realpath "${1:-.}")
tmp=$(mktemp -d)
trap 'pkill -f "$tmp/bin/gpu-screen-recorder" 2>/dev/null; rm -rf "$tmp"' EXIT
pass=0 failures=0
check() { if [[ $2 == "$3" ]]; then pass=$((pass + 1)); else failures=$((failures + 1)); echo "FAIL: $1: got [$2] want [$3]"; fi; }

mkdir -p "$tmp/bin"
# A 1080p monitor with the focus, a 6K one at 2x beside it, and a 5K one
# turned upright.
cat >"$tmp/bin/hyprctl" <<'FAKE'
#!/bin/bash
[[ $1 == "monitors" ]] || exit 0
cat <<'JSON'
[
  {"id":1,"name":"DP-1","x":0,"y":0,"width":1920,"height":1080,"scale":1,"transform":0,"focused":true},
  {"id":2,"name":"DP-2","x":1920,"y":0,"width":6016,"height":3384,"scale":2,"transform":0,"focused":false},
  {"id":3,"name":"DP-3","x":4928,"y":0,"width":5120,"height":2880,"scale":2,"transform":1,"focused":false}
]
JSON
FAKE
cat >"$tmp/bin/karchy-capture-region" <<'FAKE'
#!/bin/bash
printf '%s\n' "$TEST_TARGET"
FAKE
# The recorder: its arguments, one a line, and the file a recording starts with.
cat >"$tmp/bin/gpu-screen-recorder" <<'FAKE'
#!/bin/bash
printf '%s\n' "$@" >"$TEST_ARGS"
while (($#)); do
  [[ $1 == "-o" ]] && : >"$2"
  shift
done
sleep 5
FAKE
# Nothing is recording, whatever else runs on this computer, and nothing of
# the desktop's is reached.
cat >"$tmp/bin/karchy-capture-screenrecording-process" <<'FAKE'
#!/bin/bash
exit 1
FAKE
for name in karchy-shell karchy-notification-send pkill pactl; do
  printf '#!/bin/bash\nexit 0\n' >"$tmp/bin/$name"
done
cat >"$tmp/bin/karchy-cmd-present" <<'FAKE'
#!/bin/bash
[[ $1 == "gpu-screen-recorder" ]]
FAKE
chmod +x "$tmp"/bin/*

# recorded NAME TARGET [ARGUMENT...]: the size the recorder was asked for
# ("own" for none), after a start with the picker answering TARGET.
recorded() {
  local run=$tmp/$1 target=$2
  shift 2
  mkdir -p "$run/videos" "$run/home" "$run/pci"
  env -u KARCHY_SCREENRECORD_USE_PORTAL -u KARCHY_SCREENRECORD_DEBUG \
    PATH="$tmp/bin:$root/bin:$PATH" KARCHY_PATH="$root" HOME="$run/home" XDG_RUNTIME_DIR="$run" \
    KARCHY_SCREENRECORD_DIR="$run/videos" KARCHY_PCI_DEVICES_PATH="$run/pci" \
    TEST_TARGET="$target" TEST_ARGS="$run/args" LANG=C LC_ALL=C \
    "$root/bin/karchy-capture-screenrecording" "$@" >/dev/null 2>&1
  "$(type -P pkill)" -f "$tmp/bin/gpu-screen-recorder" 2>/dev/null
  [[ -s $run/args ]] || { echo "not started"; return; }
  awk 'take { print; found = 1; exit } $0 == "-s" { take = 1 } END { if (!found) print "own" }' "$run/args"
}

check "a region larger than 4K in real pixels: 4K" "$(recorded large "2000,100 2560x1408")" "3840x2160"
check "a region within 4K: its own pixels" "$(recorded small "2000,100 800x600")" "own"
check "an upright region larger than 4K: 4K upright" "$(recorded upright "2000,100 1200x2000")" "2160x3840"
check "a region on the 1x monitor: its own pixels" "$(recorded plain "100,100 1800x1000")" "own"
check "--resolution wins over the cap" "$(recorded chosen "2000,100 2560x1408" --resolution=0x0)" "0x0"
check "a picked 6K monitor that hasn't the focus: 4K" "$(recorded picked "monitor:DP-2")" "3840x2160"
check "a picked 5K monitor turned upright: 4K upright" "$(recorded turned "monitor:DP-3")" "2160x3840"
check "the focused 1080p monitor: its own size" "$(recorded focused "" --fullscreen)" "0x0"

# Stopping a recording: the pass that trims and saves it. The recorder is a
# stand-in that counts as running until it is told to stop, ffprobe finds
# sound or none, and ffmpeg writes down what it is asked and makes its file.
cat >"$tmp/bin/ffmpeg" <<'FAKE'
#!/bin/bash
printf '%s\n' "$*" >>"$TEST_FFMPEG"
for arg in "$@"; do
  [[ $arg == *-processed.mp4 ]] && echo saved >"$arg"
done
exit 0
FAKE
cat >"$tmp/bin/ffprobe" <<'FAKE'
#!/bin/bash
[[ $* == *"-select_streams a "* && -n $TEST_SOUND ]] && echo audio
exit 0
FAKE
cat >"$tmp/stopping" <<'FAKE'
#!/bin/bash
[[ $* == *"--signal INT"* ]] && touch "$TEST_STOPPED"
[[ ! -e $TEST_STOPPED || $* == *"--signal INT"* ]]
FAKE
chmod +x "$tmp/bin/ffmpeg" "$tmp/bin/ffprobe" "$tmp/stopping"

# stopped NAME [SOUND]: what ffmpeg was asked to save the recording with.
stopped() {
  local run=$tmp/$1
  mkdir -p "$run/videos" "$run/home" "$run/bin"
  cp "$tmp/stopping" "$run/bin/karchy-capture-screenrecording-process"
  echo raw >"$run/videos/recording.mp4"
  echo "$run/videos/recording.mp4" >"$run/karchy-screenrecord-filename"
  echo $$ >"$run/karchy-screenrecord-pid"
  env -u KARCHY_SCREENRECORD_USE_PORTAL -u KARCHY_SCREENRECORD_DEBUG \
    PATH="$run/bin:$tmp/bin:$root/bin:$PATH" KARCHY_PATH="$root" HOME="$run/home" XDG_RUNTIME_DIR="$run" \
    KARCHY_SCREENRECORD_DIR="$run/videos" TEST_FFMPEG="$run/ffmpeg" TEST_STOPPED="$run/stopped" TEST_SOUND="${2:-}" \
    LANG=C LC_ALL=C "$root/bin/karchy-capture-screenrecording" --stop-recording >/dev/null 2>&1
  grep -- '-processed.mp4' "$run/ffmpeg" 2>/dev/null || echo "not saved"
}

saved=$(stopped silent)
check "a stopped recording is trimmed without being encoded again" "${saved%% -movflags*}" "-y -ss 0.1 -i $tmp/silent/videos/recording.mp4 -c:v copy"
check "its index is at the front, so it plays while it downloads" "${saved#*-c:v copy }" "-movflags +faststart $tmp/silent/videos/recording-processed.mp4 -loglevel quiet"
check "the saved file takes the recording's place" "$(cat "$tmp/silent/videos/recording.mp4") $(find "$tmp/silent/videos" -type f | wc -l)" "saved 1"
saved=$(stopped sound yes)
check "one with sound keeps the index at the front" "$(grep -c -- ' -movflags +faststart -ar 48000 -af ' <<<"$saved")" "1"

# The webcam list (karchy-capture-webcam-list), whose first line is the camera
# the overlay opens: one node for each camera, the one that captures; not an
# output-only node, and not the raw stages of a camera pipeline (a
# Snapdragon's, with the I/O MC capability), which show nothing.
cat >"$tmp/bin/v4l2-ctl" <<'FAKE'
#!/bin/bash
case $1 in
--list-devices)
  printf '%s\n\t%s\n\t%s\n\n' "Qualcomm Camera Subsystem (platform:acb7000.isp):" /dev/video20 /dev/video21
  printf '%s\n\t%s\n\t%s\n\n' "Dual Node Camera: ISP Wrapper" /dev/video7 /dev/video8
  printf '%s\n\t%s\n\t%s\n' "Built-in Webcam: Integrated Camera" /dev/video42 /dev/video43
  ;;
--device)
  caps="Video Capture"
  [[ $2 == /dev/video7 ]] && caps="Video Output"
  [[ $2 == /dev/video2? ]] && caps="Video Capture Multiplanar"
  printf '%s\n' "Driver Info:" $'\tCapabilities     : 0x84a00001' $'\t\tVideo Capture' \
    $'\tDevice Caps      : 0x04200001' $'\t\t'"$caps"
  [[ $2 == /dev/video2? ]] && printf '%s\n' $'\t\tI/O MC'
  ;;
esac
exit 0
FAKE
chmod +x "$tmp/bin/v4l2-ctl"
check "the webcam list: cameras an app can open, one node each" \
  "$(PATH="$tmp/bin:$PATH" "$root/bin/karchy-capture-webcam-list")" \
  "/dev/video8  Dual Node Camera: ISP Wrapper
/dev/video42  Built-in Webcam: Integrated Camera"

echo "screenrecording: $pass passed, $failures failed"
((failures == 0))
