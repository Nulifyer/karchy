#!/bin/bash
# karchy-camera-privacy, run for real against made-up cameras: video nodes
# that are plain files, a /sys/class/video4linux tree that says which are the
# laptop's own and which are plugged in, and Python's open and ioctl answered
# from the environment (a sitecustomize on PYTHONPATH). Stand-ins take the
# place of brightnessctl and karchy-osd and note what they were asked.
#
#   MOCK_PRIV_<node>=0|1         the camera is on / switched off
#   MOCK_PRIV_<node>=unsupported the node has no privacy control
#   MOCK_PRIV_<node>=busy        the node cannot be opened
#   MOCK_PRIV_<node>=query-error the node does not say what it is
#   MOCK_PRIV_<node>=metadata    a node that captures no picture
#
# Usage: tests/camera-privacy.sh [checkout]   (default: this checkout)
root=${1:-$(cd "$(dirname "$0")/.." && pwd)}
fails=0
ok() { echo "ok   $1"; }
bad() { echo "FAIL $1"; fails=1; }
check() {
  local name=$1 want=$2 got=$3
  if [[ $got == "$want" ]]; then ok "$name"; else bad "$name: got [$got], want [$want]"; fi
}

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir -p "$work"/{bin,py,dev,leds,noleds} "$work"/v4l/video{0,1,2,4,9}
mkdir -m 700 "$work/run"
calls=$work/calls
: >"$calls"

# video0 and video4 are two interfaces of the laptop's own camera; video1 is a
# webcam fixed inside a dock that is itself plugged in; video2 is a USB
# webcam; video9 is a virtual camera, with no device behind it.
mkdir -p "$work/usb/internal/1-1:1.0" "$work/usb/internal/1-1:1.2" \
  "$work/usb/dock/2-1.1/2-1.1:1.0" "$work/usb/webcam/3-1:1.0"
touch "$work"/dev/video{0,1,2,4,9}
echo fixed >"$work/usb/internal/removable"
echo removable >"$work/usb/dock/removable"
echo fixed >"$work/usb/dock/2-1.1/removable"
echo removable >"$work/usb/webcam/removable"
ln -s "$work/usb/internal/1-1:1.0" "$work/v4l/video0/device"
ln -s "$work/usb/internal/1-1:1.2" "$work/v4l/video4/device"
ln -s "$work/usb/dock/2-1.1/2-1.1:1.0" "$work/v4l/video1/device"
ln -s "$work/usb/webcam/3-1:1.0" "$work/v4l/video2/device"

cat >"$work/py/sitecustomize.py" <<'PY'
import errno, fcntl, os, struct

VIDIOC_QUERYCAP = 0x80685600
_open = os.open

def _mock_open(path, flags, *args, **kwargs):
  if os.environ.get(f"MOCK_PRIV_{os.path.basename(str(path))}") == "busy":
    raise OSError(errno.EBUSY, "Camera in use")
  return _open(path, flags, *args, **kwargs)

def _mock_ioctl(fd, request, buf):
  name = os.path.basename(os.readlink(f"/proc/self/fd/{fd}"))
  raw = os.environ.get(f"MOCK_PRIV_{name}", "0")
  if request == VIDIOC_QUERYCAP:
    if raw == "query-error":
      raise OSError(errno.EIO, "Cannot read capabilities")
    dev_caps = 0x00800000 if raw == "metadata" else 0x04200001
    struct.pack_into("II", buf, 84, 0x84A00001, dev_caps)
    return 0
  if raw == "unsupported":
    raise OSError(errno.EINVAL, "Invalid argument")
  cid, _ = struct.unpack("Ii", buf)
  buf[:] = struct.pack("Ii", cid, int(raw))
  return 0

os.open = _mock_open
fcntl.ioctl = _mock_ioctl
PY

cat >"$work/bin/brightnessctl" <<'STUB'
#!/bin/bash
printf 'led %s\n' "$*" >>"$CALLS"
if [[ -n ${FAIL_BRIGHTNESSCTL:-} ]]; then
  echo "permission denied" >&2
  exit 1
fi
# The first of two runs at once holds the light for a moment.
if [[ -n ${HOLD_LED_FIRST:-} && ! -e $HOLD_LED_FIRST ]]; then
  touch "$HOLD_LED_FIRST"
  sleep 0.3
fi
STUB
cat >"$work/bin/karchy-osd" <<'STUB'
#!/bin/bash
printf 'osd %s\n' "$*" >>"$CALLS"
STUB
# In python3's place where no camera may be read.
mkdir "$work/spy"
cat >"$work/spy/python3" <<'STUB'
#!/bin/bash
printf 'python\n' >>"$CALLS"
exit 1
STUB
chmod +x "$work/bin/brightnessctl" "$work/bin/karchy-osd" "$work/spy/python3"

export KARCHY_PATH=$root CALLS=$calls PYTHONPATH=$work/py XDG_RUNTIME_DIR=$work/run
export PATH="$work/bin:$root/bin:/usr/bin:/bin" LANG=C.UTF-8 LC_ALL=C.UTF-8 LANGUAGE=en
export KARCHY_V4L_CLASS_DIR=$work/v4l KARCHY_LEDS_DIR=$work/leds

# The command with the cameras named by $1 (a glob after "video").
privacy() {
  local nodes=$1
  shift
  KARCHY_VIDEO_GLOB="$work/dev/video$nodes" karchy-camera-privacy "$@"
}
said() { : >"$calls"; "$@" >"$work/out" 2>"$work/err"; echo "exit $? $(tr '\n' '|' <"$calls")"; }

# --- no privacy switch anywhere ---
check "no camera: status says unsupported" "unsupported" "$(privacy 'none*' status)"
check "no camera: the key shows nothing and exits 1" "exit 1 " "$(said privacy 'none*')"
check "no camera: …and says why" "This computer's camera has no privacy switch." "$(cat "$work/err")"
check "a camera without the control: the key shows nothing" "exit 1 " "$(MOCK_PRIV_video0=unsupported said privacy 0)"
check "no camera: the session start changes nothing" "exit 0 " "$(said privacy 'none*' sync)"
check "more than one argument is refused" "exit 2 " "$(said privacy 0 osd now)"
check "an unknown argument is refused" "exit 2 " "$(said privacy 0 toggle)"

# --- the light: only the camera key's own ---
mkdir -p "$work/leds/white:camera-indicator" "$work/leds/white:indicator"
touch "$work/leds/white:camera-indicator/brightness" "$work/leds/white:indicator/brightness"
check "a light that shows the camera in use is never set" "exit 0 osd -i camera-off -m Camera off|" \
  "$(MOCK_PRIV_video0=1 MOCK_PRIV_video4=1 said privacy '[04]')"
check "the session start opens no camera on a keyboard without the light" "exit 0 " \
  "$(MOCK_PRIV_video0=1 PATH="$work/spy:$PATH" said privacy 0 sync)"
mkdir -p "$work/leds/platform::camera"
touch "$work/leds/platform::camera/brightness"
check "the camera off: the light on and Camera off" "exit 0 led --device=platform::camera set 1|osd -i camera-off -m Camera off|" \
  "$(MOCK_PRIV_video0=1 MOCK_PRIV_video4=1 said privacy '[04]')"
check "the camera on: the light off and Camera on" "exit 0 led --device=platform::camera set 0|osd -i camera -m Camera on|" \
  "$(MOCK_PRIV_video0=0 MOCK_PRIV_video4=0 said privacy '[04]')"
mkdir -p "$work/leds/asus::camera"
touch "$work/leds/asus::camera/brightness"
check "an ASUS keyboard's light is the one set" "exit 0 led --device=asus::camera set 1|osd -i camera-off -m Camera off|" \
  "$(MOCK_PRIV_video0=1 said privacy 0)"
check "the session start sets the light and shows nothing" "exit 0 led --device=asus::camera set 1|" \
  "$(MOCK_PRIV_video0=1 said privacy 0 sync)"
check "the session start says when the light cannot be set" "exit 1 led --device=asus::camera set 1|" \
  "$(MOCK_PRIV_video0=1 FAIL_BRIGHTNESSCTL=1 said privacy 0 sync)"
check "the key shows the result where the light cannot be set" "exit 0 led --device=asus::camera set 1|osd -i camera-off -m Camera off|" \
  "$(MOCK_PRIV_video0=1 FAIL_BRIGHTNESSCTL=1 said privacy 0)"

# --- which cameras decide ---
check "a webcam's closed shutter does not turn the laptop's camera off" \
  "exit 0 led --device=asus::camera set 0|osd -i camera -m Camera on|" \
  "$(MOCK_PRIV_video0=0 MOCK_PRIV_video4=0 MOCK_PRIV_video1=1 MOCK_PRIV_video2=1 said privacy '[0124]')"
check "one interface of the camera still on: on" "on" "$(MOCK_PRIV_video0=1 MOCK_PRIV_video4=0 privacy '[04]' status)"
for failure in unsupported busy query-error; do
  check "an interface that cannot be read ($failure) is not off" "on" \
    "$(MOCK_PRIV_video0=1 MOCK_PRIV_video4=$failure privacy '[04]' status)"
  check "…and no webcam answers for the laptop's camera ($failure)" "unsupported" \
    "$(MOCK_PRIV_video1=1 MOCK_PRIV_video4=$failure privacy '[14]' status)"
done
check "a node that captures no picture is left out" "off" "$(MOCK_PRIV_video0=1 MOCK_PRIV_video4=metadata privacy '[04]' status)"
check "a virtual camera does not hide a webcam's switch" "off" \
  "$(MOCK_PRIV_video1=1 MOCK_PRIV_video9=unsupported privacy '[19]' status)"
check "a webcam alone: Camera off, and the keyboard's light left as it is" "exit 0 osd -i camera-off -m Camera off|" \
  "$(MOCK_PRIV_video1=1 said privacy 1)"
check "two webcams, one still on: on" "on" "$(MOCK_PRIV_video1=1 MOCK_PRIV_video2=0 privacy '[12]' status)"

# --- two presses at once: the later reading is the last one shown ---
: >"$calls"
MOCK_PRIV_video0=1 HOLD_LED_FIRST=$work/first privacy 0 &
first=$!
for _ in $(seq 1 100); do
  [[ -e $work/first ]] && break
  sleep 0.02
done
MOCK_PRIV_video0=0 privacy 0
wait "$first"
check "two presses at once end on the later reading" \
  "led --device=asus::camera set 1|osd -i camera-off -m Camera off|led --device=asus::camera set 0|osd -i camera -m Camera on|" \
  "$(tr '\n' '|' <"$calls")"
check "the lock file is in the person's own runtime folder" "karchy-camera-privacy.lock" "$(ls "$work/run")"

# --- the keys, the session start and the on-screen icons ---
bindings=$root/default/hypr/bindings/media.lua
for key in XF86WebCam XF86CameraAccessToggle; do
  if grep -q "^o.bind(\"$key\", \"Camera privacy switch\", \"karchy-camera-privacy\", { locked = true, non_consuming = true })" "$bindings"; then
    ok "$key runs karchy-camera-privacy, also while locked, and stays the apps' too"
  else
    bad "$key is not bound to karchy-camera-privacy"
  fi
done
if grep -q 'hl.exec_cmd("karchy-camera-privacy sync")' "$root/karchy/hypr/autostart.lua"; then
  ok "the session start sets the light"
else
  bad "the session start does not run karchy-camera-privacy sync"
fi
js=$(command -v node || command -v bun || true)
if [[ -n $js ]]; then
  icons=$(cd "$root" && "$js" -e '
    const O = require("./tests/lib/qml-js.js").load("shell/plugins/osd/OsdModel.js")
    const map = require("./default/karchy/icons.json")
    console.log(["camera", "webcam", "camera-off"].map(n => O.iconFor(n, -1) + "=" + (map[O.iconFor(n, -1)] || {}).nf).join(" "))
  ' 2>&1)
  check "the on-screen icons are the icon map's webcam and webcam off" \
    "audio.camera=md-webcam audio.camera=md-webcam audio.camera.off=md-webcam_off" "$icons"
else
  echo "skip the on-screen icons: neither node nor bun is installed"
fi

if (( fails )); then
  echo "camera-privacy: FAILED"
  exit 1
fi
echo "camera-privacy: ALL PASS"
