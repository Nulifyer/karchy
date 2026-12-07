#!/usr/bin/env python3
"""The fixture computers tests/task-manager-native.sh points the sampler at
(KARCHY_TASK_MANAGER_ROOT): calm, strain, no-gpu and gone, each a tree of the
/proc, /sys and /etc files the sampler reads.

    roots.py <folder> <uid>

uid is the person running the test: their units are under user@<uid>.service.
"""
import os
import shutil
import sys

OUT = sys.argv[1]
UID = sys.argv[2]
CID = "abcdef1234567890" * 4  # 64 hex
U = f"user.slice/user-{UID}.slice/user@{UID}.service"


def w(root, path, text):
    p = os.path.join(root, path)
    os.makedirs(os.path.dirname(p), exist_ok=True)
    with open(p, "w") as f:
        f.write(text)


def proc(root, pid, comm, utime=10, stime=5, state="S", flags=4194560, ppid=1, threads=1, start=1000,
         rss_anon=10000, rss_shmem=0, rb=0, wb=0, cmdline=None):
    w(root, f"proc/{pid}/stat",
      f"{pid} ({comm}) {state} {ppid} {pid} {pid} 0 -1 {flags} 100 0 0 0 {utime} {stime} 0 0 20 0 {threads} 0 {start} 1000000 100 0\n")
    w(root, f"proc/{pid}/status",
      f"Name:\t{comm}\nState:\t{state}\nRssAnon:\t{rss_anon} kB\nRssFile:\t500 kB\nRssShmem:\t{rss_shmem} kB\n")
    w(root, f"proc/{pid}/io", f"rchar: 0\nwchar: 0\nread_bytes: {rb}\nwrite_bytes: {wb}\ncancelled_write_bytes: 0\n")
    if cmdline:
        w(root, f"proc/{pid}/cmdline", "\0".join(cmdline) + "\0")


def unit(root, rel, pids, usage=1000000, current=50 << 20, file=10 << 20, shmem=1 << 20, io=None, sub=None):
    base = f"sys/fs/cgroup/{rel}"
    leaf = f"{base}/{sub}" if sub else base
    if sub:
        w(root, f"{base}/cgroup.procs", "")
    w(root, f"{leaf}/cgroup.procs", "".join(f"{p}\n" for p in pids))
    w(root, f"{base}/cgroup.events", "populated 1\nfrozen 0\n")
    w(root, f"{base}/cpu.stat", f"usage_usec {usage}\nuser_usec {usage // 2}\nsystem_usec {usage // 2}\n")
    w(root, f"{base}/memory.current", f"{current}\n")
    w(root, f"{base}/memory.stat", f"anon {current - file}\nfile {file}\nkernel 1000\nshmem {shmem}\nfile_mapped 0\n")
    w(root, f"{base}/cgroup.freeze", "0\n")
    w(root, f"{base}/cgroup.kill", "")
    if io is not None:
        w(root, f"{base}/io.stat", io)


def slice_(root, rel):
    w(root, f"sys/fs/cgroup/{rel}/cgroup.events", "populated 1\nfrozen 0\n")
    w(root, f"sys/fs/cgroup/{rel}/cgroup.procs", "")


def common(root, *, pressure, memavail, swapfree, gpu=True, fans=True, net=True, nethogs=True):
    w(root, "proc/stat",
      "cpu  1000 0 500 8000 100 0 0 0 0 0\n"
      "cpu0 500 0 250 4000 50 0 0 0 0 0\n"
      "cpu1 500 0 250 4000 50 0 0 0 0 0\n"
      "intr 0\nctxt 0\n")
    w(root, "proc/meminfo",
      f"MemTotal:        8000000 kB\nMemFree:         1000000 kB\nMemAvailable:    {memavail} kB\n"
      "Buffers:           10000 kB\nCached:          1000000 kB\nSwapCached:            0 kB\n"
      f"SwapTotal:       2000000 kB\nSwapFree:        {swapfree} kB\nZswap:             20000 kB\n")
    for name, text in pressure.items():
        w(root, f"proc/pressure/{name}", text)
    w(root, "proc/cpuinfo",
      "processor\t: 0\nmodel name\t: Test CPU 2000\nphysical id\t: 0\ncore id\t\t: 0\n\n"
      "processor\t: 1\nmodel name\t: Test CPU 2000\nphysical id\t: 0\ncore id\t\t: 1\n\n")
    w(root, "proc/uptime", "1234.56 2000.00\n")
    w(root, "sys/devices/system/cpu/cpu0/cpufreq/scaling_cur_freq", "2000000\n")
    w(root, "sys/devices/system/cpu/cpu1/cpufreq/scaling_cur_freq", "3000000\n")
    w(root, "etc/passwd", "root:x:0:0::/root:/bin/bash\nguest:x:65000:65000::/home/guest:/bin/bash\n")
    # Disks: one physical, a dm volume and a loop device that are left out.
    w(root, "sys/block/sda/dev", "8:0\n")
    w(root, "sys/block/sda/size", "2000000\n")
    w(root, "sys/block/sda/device/model", "Test Disk 1TB   \n")
    w(root, "sys/block/sda/queue/rotational", "0\n")
    w(root, "sys/block/sda/stat", "100 0 1000 0 50 0 2000 0 0 100 0 0 0 0 0 0 0\n")
    w(root, "sys/block/sda/device/hwmon/hwmon9/temp1_input", "41000\n")
    w(root, "sys/block/dm-0/dev", "253:0\n")
    w(root, "sys/block/dm-0/size", "1000000\n")
    w(root, "sys/block/loop0/dev", "7:0\n")
    w(root, "sys/block/loop0/size", "1000\n")
    os.makedirs(f"{root}/sys/class/net/lo/statistics", exist_ok=True)
    w(root, "sys/class/net/lo/operstate", "unknown\n")
    w(root, "sys/class/net/lo/statistics/rx_bytes", "999999\n")
    w(root, "sys/class/net/lo/statistics/tx_bytes", "999999\n")
    if net:
        w(root, "sys/class/net/eth0/device/uevent", "DRIVER=r8169\n")
        w(root, "sys/class/net/eth0/operstate", "up\n")
        w(root, "sys/class/net/eth0/speed", "1000\n")
        w(root, "sys/class/net/eth0/statistics/rx_bytes", "100000\n")
        w(root, "sys/class/net/eth0/statistics/tx_bytes", "50000\n")
        w(root, "sys/class/net/wlan0/wireless/.keep", "")
        w(root, "sys/class/net/wlan0/device/uevent", "DRIVER=iwlwifi\n")
        w(root, "sys/class/net/wlan0/operstate", "up\n")
        w(root, "sys/class/net/wlan0/statistics/rx_bytes", "0\n")
        w(root, "sys/class/net/wlan0/statistics/tx_bytes", "0\n")
        w(root, "sys/class/net/enp9s0/device/uevent", "DRIVER=igc\n")
        w(root, "sys/class/net/enp9s0/operstate", "down\n")
        w(root, "sys/class/net/enp9s0/statistics/rx_bytes", "0\n")
        w(root, "sys/class/net/enp9s0/statistics/tx_bytes", "0\n")
        w(root, "proc/net/wireless",
          "Inter-| sta-|   Quality        |   Discarded packets               | Missed | WE\n"
          " face | tus | link level noise |  nwid  crypt   frag  retry   misc | beacon | 22\n"
          " wlan0: 0000   56.  -54.  -256        0      0      0      0      0        0\n")
    if gpu:
        d = "sys/class/drm/card0/device"
        w(root, f"{d}/uevent", "DRIVER=amdgpu\nPCI_CLASS=30000\nPCI_ID=1002:1114\nPCI_SLOT_NAME=0000:03:00.0\n")
        w(root, f"{d}/vendor", "0x1002\n")
        w(root, f"{d}/device", "0x1114\n")
        w(root, f"{d}/gpu_busy_percent", "37\n")
        w(root, f"{d}/mem_info_vram_used", f"{512 << 20}\n")
        w(root, f"{d}/mem_info_vram_total", f"{2048 << 20}\n")
        w(root, f"{d}/mem_info_gtt_used", f"{128 << 20}\n")
        w(root, f"{d}/hwmon/hwmon5/temp1_input", "45000\n")
        w(root, "sys/class/drm/card0-eDP-1/status", "connected\n")
        w(root, "usr/share/hwdata/pci.ids",
          "# test pci.ids\n1002  Advanced Micro Devices, Inc. [AMD/ATI]\n"
          "\t1114  Krackan [Radeon 840M / 860M Graphics]\n\t1304  Kaveri\n"
          "10de  NVIDIA Corporation\n\t2c02  GB203 [GeForce RTX 5080]\n")
    w(root, "sys/class/hwmon/hwmon0/name", "k10temp\n")
    w(root, "sys/class/hwmon/hwmon0/temp1_input", "55000\n")
    w(root, "sys/class/hwmon/hwmon0/temp1_label", "Tctl\n")
    if fans:
        w(root, "sys/class/hwmon/hwmon1/name", "nct6775\n")
        w(root, "sys/class/hwmon/hwmon1/fan1_input", "1200\n")
        w(root, "sys/class/hwmon/hwmon1/fan1_label", "CPU fan\n")
        w(root, "sys/class/hwmon/hwmon1/fan2_input", "800\n")
        w(root, "sys/class/hwmon/hwmon1/temp1_input", "38000\n")
    if nethogs:
        # A stand-in nethogs: firefox's process sends 1 KB/s and receives 2.
        w(root, "usr/bin/nethogs",
          "#!/bin/bash\n# A stand-in for nethogs -t: firefox's main process sends 1 KB/s, receives 2.\n"
          "while true; do\n  printf 'Refreshing:\\n/usr/lib/firefox/firefox/200/1000\\t1\\t2\\nunknown TCP/0/0\\t0\\t0\\n\\n'\n  sleep 0.2\ndone\n")
        os.chmod(f"{root}/usr/bin/nethogs", 0o755)
    # Desktop entries (the test points XDG_DATA_DIRS here).
    w(root, "usr/share/applications/firefox.desktop",
      "[Desktop Entry]\nName=Firefox\nIcon=firefox\nExec=firefox\nStartupWMClass=firefox\n[Desktop Action new]\nName=New window\n")
    w(root, "usr/share/applications/org.example.Editor.desktop",
      "[Desktop Entry]\nName=Editor\nIcon=org.example.Editor\nExec=editor\n")


CALM = {
    "cpu": "some avg10=1.50 avg60=1.00 avg300=0.50 total=1000\nfull avg10=0.00 avg60=0.00 avg300=0.00 total=0\n",
    "memory": "some avg10=0.10 avg60=0.05 avg300=0.01 total=2000\nfull avg10=0.00 avg60=0.00 avg300=0.00 total=1000\n",
    "io": "some avg10=0.30 avg60=0.20 avg300=0.10 total=3000\nfull avg10=0.20 avg60=0.10 avg300=0.05 total=2500\n",
}
STRAIN = {
    "cpu": "some avg10=12.00 avg60=8.00 avg300=4.00 total=900000\nfull avg10=0.00 avg60=0.00 avg300=0.00 total=0\n",
    "memory": "some avg10=45.00 avg60=30.00 avg300=10.00 total=8000000\nfull avg10=30.00 avg60=20.00 avg300=5.00 total=6000000\n",
    "io": "some avg10=20.00 avg60=15.00 avg300=5.00 total=4000000\nfull avg10=12.00 avg60=8.00 avg300=2.00 total=3000000\n",
}


def units(root, strain=False):
    for s in ["system.slice", "user.slice", f"user.slice/user-{UID}.slice", f"{U}/app.slice", f"{U}/app.slice/app-graphical.slice",
              f"{U}/session.slice", f"{U}/user.slice", "user.slice/user-65000.slice"]:
        slice_(root, s)
    w(root, "sys/fs/cgroup/cgroup.procs", "2\n3\n")
    # Kernel threads.
    proc(root, 2, "kthreadd", flags=0x00208040, ppid=0, start=1, utime=0, stime=100)
    proc(root, 3, "kworker/0:0-events", flags=0x04208060, ppid=2, start=2, utime=0, stime=50)
    # Hyprland, with the shell in its unit.
    unit(root, f"{U}/session.slice/wayland-wm@hyprland.desktop.service", [100, 101], current=300 << 20)
    proc(root, 100, "Hyprland", start=500, cmdline=["Hyprland"])
    proc(root, 101, "quickshell", start=600, cmdline=["quickshell", "-n", "-p", "/usr/share/karchy/shell"])
    unit(root, f"{U}/session.slice/karchy-files.service", [110], current=40 << 20)
    proc(root, 110, "quickshell", start=610, cmdline=["quickshell", "-n", "-p", "/usr/share/karchy/shell/files.qml"])
    unit(root, f"{U}/session.slice/pipewire.service", [120], current=8 << 20)
    proc(root, 120, "pipewire", start=620)
    # Firefox: an app (the test gives it a window).
    unit(root, f"{U}/app.slice/app-Hyprland-firefox-1a2b3c4d.scope", [200, 201],
         usage=5000000, current=900 << 20, file=300 << 20, shmem=50 << 20)
    proc(root, 200, "firefox", start=2000, utime=200, stime=100, rss_anon=400000, rss_shmem=20000, rb=10000, wb=20000,
         threads=80)
    proc(root, 201, "Isolated Web Co", start=2100, utime=100, stime=50, rss_anon=200000, rss_shmem=10000,
         rb=0, wb=0, threads=30, state="D" if strain else "S")
    # Firefox's GPU client (DRM fdinfo), reached from both its processes:
    # counted once.
    for pid, fd in ((200, 5), (201, 3)):
        os.makedirs(f"{root}/proc/{pid}/fd", exist_ok=True)
        os.symlink("/dev/dri/renderD128", f"{root}/proc/{pid}/fd/{fd}")
        w(root, f"proc/{pid}/fdinfo/{fd}", "pos:\t0\nflags:\t02100002\ndrm-driver:\tamdgpu\ndrm-pdev:\t0000:03:00.0\n"
          "drm-client-id:\t7\ndrm-engine-gfx:\t1000000000 ns\ndrm-engine-compute:\t0 ns\ndrm-engine-capacity-gfx:\t1\n")
    # Editor: named from its desktop entry by the app id in the scope.
    unit(root, f"{U}/app.slice/app-graphical.slice/app-Hyprland-org.example.Editor-0badc0de.scope", [300],
         current=120 << 20, file=20 << 20, shmem=0)
    proc(root, 300, "editor", start=3000)
    # A VM, a container and its conmon.
    unit(root, f"{U}/app.slice/karchy-vm-win11.service", [400, 401], current=4096 << 20, file=0, shmem=0, usage=9000000)
    proc(root, 400, "qemu-system-x86", start=4000, rss_anon=4000000, threads=12)
    proc(root, 401, "swtpm", start=4010)
    unit(root, f"{U}/user.slice/libpod-{CID}.scope", [500], sub="container", current=64 << 20)
    proc(root, 500, "postgres", start=5000)
    w(root, "proc/500/net/dev",
      "Inter-|   Receive                                                |  Transmit\n"
      " face |bytes    packets errs drop fifo frame compressed multicast|bytes    packets errs drop fifo colls carrier compressed\n"
      "    lo:  900000     10    0    0    0     0          0         0   900000     10    0    0    0     0       0          0\n"
      "  eth0:   10000     10    0    0    0     0          0         0     5000     10    0    0    0     0       0          0\n")
    unit(root, f"{U}/user.slice/libpod-conmon-{CID}.scope", [501])
    proc(root, 501, "conmon", start=4990)
    # A process this person can't read (the test takes its files away).
    unit(root, f"{U}/session.slice/locked.service", [650], current=2 << 20)
    proc(root, 650, "locked", start=6500)
    # Another person's session, and the system.
    unit(root, "user.slice/user-65000.slice", [700], current=30 << 20)
    proc(root, 700, "bash", start=7000)
    unit(root, "system.slice/sshd.service", [800], current=6 << 20,
         io="8:0 rbytes=100000 wbytes=200000 rios=10 wios=10 dbytes=0 dios=0\n"
            "253:0 rbytes=100000 wbytes=200000 rios=10 wios=10 dbytes=0 dios=0\n")
    proc(root, 800, "sshd", start=8000)
    unit(root, "init.scope", [1], current=20 << 20)
    proc(root, 1, "systemd", start=3, ppid=0)


def make(name, **kw):
    root = os.path.join(OUT, name)
    shutil.rmtree(root, ignore_errors=True)
    return root


root = make("calm")
common(root, pressure=CALM, memavail=6000000, swapfree=2000000)
units(root)

root = make("strain")
common(root, pressure=STRAIN, memavail=200000, swapfree=500000)
units(root, strain=True)
# The stuck unit: every process waits on the disk.
unit(root, f"{U}/session.slice/stuck.service", [660], current=3 << 20)
proc(root, 660, "dd", start=6600, state="D")

root = make("no-gpu")
common(root, pressure=CALM, memavail=6000000, swapfree=2000000, gpu=False, fans=False, net=False, nethogs=False)
units(root)

root = make("gone")
common(root, pressure=CALM, memavail=6000000, swapfree=2000000, gpu=False, fans=False, nethogs=False)
for s in ["system.slice", "user.slice", f"user.slice/user-{UID}.slice", f"{U}/session.slice"]:
    slice_(root, s)
w(root, "sys/fs/cgroup/cgroup.procs", "2\n")
proc(root, 2, "kthreadd", flags=0x00208040, ppid=0, start=1)
# Ends between the two readings (the test empties it).
unit(root, f"{U}/session.slice/doomed.service", [900], current=10 << 20)
proc(root, 900, "doomed", start=9000)
# One process listed has already ended; the other ends between readings.
unit(root, f"{U}/session.slice/racing.service", [777, 778], current=10 << 20)
proc(root, 778, "racer", start=7780)
# Every process listed has ended: no row.
unit(root, f"{U}/session.slice/ghost.service", [779], current=1 << 20)
# A cgroup that is empty says so in cgroup.events.
w(root, f"sys/fs/cgroup/{U}/session.slice/empty.service/cgroup.events", "populated 0\nfrozen 0\n")
w(root, f"sys/fs/cgroup/{U}/session.slice/empty.service/cgroup.procs", "")
# A unit whose cpu.stat is missing still shows, with no CPU figure.
unit(root, f"{U}/session.slice/partial.service", [901], current=5 << 20)
os.remove(f"{root}/sys/fs/cgroup/{U}/session.slice/partial.service/cpu.stat")
proc(root, 901, "partial", start=9010)
unit(root, "system.slice/cron.service", [910], current=4 << 20)
proc(root, 910, "crond", start=9100)
