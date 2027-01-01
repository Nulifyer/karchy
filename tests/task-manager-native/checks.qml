import QtQuick
import Karchy.TaskManager

// Karchy.TaskManager on a fixture computer (tests/task-manager-native.sh
// builds the trees with roots.py and runs this once per tree, with
// KARCHY_TASK_MANAGER_ROOT pointing at it). The scenario is the tree's
// name: calm (rows, groups, names, CPU from two readings, disk, sorting,
// the filter, flat and held order, processes, a process that can't be
// read, the actions' cgroup writes, devices and histories, Graph, per-app
// network), strain (pressure, stuck units), no-gpu (absent sources) and
// gone (units and processes ending between readings). Between readings the
// files are changed with XMLHttpRequest. Prints PASS or FAIL per check, and
// ALL PASS at the end.
Item {
  id: root
  readonly property var args: Qt.application.arguments
  readonly property string fixture: args[args.length - 2]
  readonly property string scenario: args[args.length - 1]
  property int fails: 0
  function check(name, ok, detail) {
    console.warn((ok ? "PASS " : "FAIL ") + scenario + ": " + name + (ok || detail === undefined ? "" : "  (" + JSON.stringify(detail) + ")"))
    if (!ok) fails++
  }
  function near(a, b) { return typeof a === "number" && Math.abs(a - b) < 0.01 }

  readonly property var units: Sampler.units
  readonly property var devices: Sampler.devices
  property int uid: 0
  readonly property string user: "user.slice/user-" + uid + ".slice/user@" + uid + ".service"
  readonly property string firefox: user + "/app.slice/app-Hyprland-firefox-1a2b3c4d.scope"
  readonly property string pipewire: user + "/session.slice/pipewire.service"
  readonly property string locked: user + "/session.slice/locked.service"

  // Steps run one after another; each calls next() when it is done.
  property var steps: []
  property int at: -1
  function next() {
    at++
    if (at >= steps.length) { console.warn(fails === 0 ? "ALL PASS" : fails + " FAILED"); Qt.quit(); return }
    steps[at]()
  }

  // A reading, then `then` once it has arrived.
  property var afterTick: null
  function step(ms, then) { afterTick = then; Sampler.step(ms) }
  Connections {
    target: Sampler
    function onTickChanged() { const f = root.afterTick; root.afterTick = null; if (f) f() }
    function onActionFailed(id, reason) { root.failures.push(id) }
  }
  property var failures: []
  property string before: ""
  property int cpuPoints: 0

  // Model signals: a reset after the first fill would recreate the view's
  // delegates.
  property int resets: 0
  property int layouts: 0
  property int inserted: 0
  property int removed: 0
  property int changed: 0
  Connections {
    target: Sampler.units
    function onModelReset() { root.resets++ }
    function onLayoutChanged() { root.layouts++ }
    function onRowsInserted() { root.inserted++ }
    function onRowsRemoved() { root.removed++ }
    function onDataChanged() { root.changed++ }
  }

  // Fixture files.
  function put(files, then) {
    const paths = Object.keys(files)
    let left = paths.length
    paths.forEach(function(p) {
      const x = new XMLHttpRequest()
      x.open("PUT", "file://" + fixture + "/" + p)
      x.onreadystatechange = function() { if (x.readyState === 4 && --left === 0) then() }
      x.send(files[p])
    })
  }
  function read(p) {
    const x = new XMLHttpRequest()
    x.open("GET", "file://" + fixture + "/" + p, false)
    x.send()
    return x.responseText
  }
  function later(ms, then) { delay.callback = then; delay.interval = ms; delay.restart() }
  Timer { id: delay; property var callback; onTriggered: callback() }

  // Rows, as maps, in order.
  function rows() {
    const out = []
    for (let i = 0; i < units.count; i++) out.push(units.get(units.data(units.index(i, 0), 258)))
    return out
  }
  function keys() { return rows().map(r => r.key) }
  function inGroup(kind) { return rows().filter(r => r.rowType === "unit" && r.kind === kind).map(r => r.name) }
  function device(id) { return devices.get(id) }
  function fact(d, key) { const f = (d.facts || []).find(f => f.key === key); return f === undefined ? undefined : f.value }
  function deviceIds() {
    const out = []
    for (let i = 0; i < devices.count; i++) out.push(devices.data(devices.index(i, 0), 257))
    return out
  }

  Component.onCompleted: {
    uid = parseInt(args[args.length - 3])
    Sampler.recordOnPressure = false
    if (scenario === "calm") steps = calm()
    else if (scenario === "strain") steps = strain()
    else if (scenario === "no-gpu") steps = noGpu()
    else if (scenario === "gone") steps = gone()
    next()
  }

  function calm() { return [
    function() {
      Sampler.windows = [{ pid: 200, address: "0x10", class: "firefox", title: "Mozilla Firefox" }]
      step(1000, next)
    },
    // One reading: rows, groups and names; memory at once, CPU not yet.
    function() {
      check("no error", Sampler.error === "", Sampler.error)
      check("groups in order", JSON.stringify(rows().filter(r => r.rowType === "group").map(r => r.key)) ===
        JSON.stringify(["group:app", "group:vm", "group:container", "group:background", "group:system"]), keys())
      const ff = units.get(firefox)
      check("an app by its window", ff.kind === "app" && ff.hasWindow && ff.mine && ff.depth === 1, ff)
      check("app named from its desktop entry", ff.name === "Firefox" && ff.icon === "firefox" && ff.appId === "firefox", ff)
      check("process count", ff.count === 2 && JSON.stringify(ff.pids) === "[200,201]" && ff.mainPid === 200, ff)
      check("memory without file cache", ff.memory === (900 - 300 + 50) * 1048576, ff.memory)
      check("CPU blank after one reading", ff.cpu === -1 && Sampler.totals.cpu === -1, [ff.cpu, Sampler.totals.cpu])
      const vm = units.get(units.keyFor("vm", "win11"))
      check("a VM by its unit", vm.kind === "vm" && vm.name === "win11" && vm.vmName === "win11" && vm.unit === "karchy-vm-win11.service", vm)
      const ct = units.get(units.keyFor("container", "abcdef123456"))
      check("a container by its scope", ct.kind === "container" && ct.containerId === "abcdef123456" && ct.name === "abcdef123456" && ct.count === 1, ct)
      check("conmon is no row", !keys().some(k => k.indexOf("libpod-conmon") >= 0))
      check("background units", JSON.stringify(inGroup("background").sort()) === JSON.stringify(["Editor", "Files", "Hyprland", "locked", "pipewire"]), inGroup("background"))
      const ed = rows().find(r => r.name === "Editor")
      check("app id from the scope name", ed && ed.appId === "org.example.Editor" && ed.icon === "org.example.Editor", ed)
      const hy = units.get(units.keyFor("background", "wayland-wm@hyprland.desktop.service"))
      check("Hyprland, with the shell inside, is critical", hy.name === "Hyprland" && hy.critical && hy.count === 2, hy)
      check("system rows", JSON.stringify(inGroup("system").sort()) === JSON.stringify(["Linux kernel", "guest", "sshd", "systemd"]), inGroup("system"))
      const k = units.get("kernel")
      check("kernel threads are one row", k.name === "Linux kernel" && k.count === 2 && k.kind === "system" && !k.mine, k)
      check("a system unit isn't mine", units.get("system.slice/sshd.service").mine === false)
      const g = units.get("group:background")
      check("a group counts its units", g.rowType === "group" && g.count === 5 && g.depth === 0, g)
      check("pressure", near(Sampler.pressure.cpuSome, 1.5) && near(Sampler.pressure.memorySome, 0.1) && near(Sampler.pressure.ioFull, 0.2) && near(Sampler.pressure.ioSome, 0.3), Sampler.pressure)
      check("memory totals", Sampler.totals.memoryTotal === 8000000 * 1024 && Sampler.totals.memoryUsed === 2000000 * 1024 && near(Sampler.totals.memoryPercent, 25), Sampler.totals)
      check("lookups: get of a gone key is empty", Object.keys(units.get("nothing")).length === 0)
      check("lookups: keyFor finds a unit by name", units.keyFor("system", "sshd.service") === "system.slice/sshd.service" && units.keyFor("vm", "nope") === "")
      put({
        "proc/stat": "cpu  1100 0 500 8100 100 0 0 0 0 0\ncpu0 550 0 250 4050 50 0 0 0 0 0\ncpu1 550 0 250 4050 50 0 0 0 0 0\n",
        ["sys/fs/cgroup/" + firefox + "/cpu.stat"]: "usage_usec 5500000\n",
        "proc/200/stat": "200 (firefox) S 1 200 200 0 -1 4194560 100 0 0 0 250 100 0 0 20 0 80 0 2000 1000000 100 0\n",
        "proc/200/io": "read_bytes: 11000\nwrite_bytes: 20000\n",
        "sys/fs/cgroup/system.slice/sshd.service/io.stat": "8:0 rbytes=104096 wbytes=200000\n253:0 rbytes=999999 wbytes=200000\n",
        "sys/class/net/eth0/statistics/rx_bytes": "102048\n",
        "sys/block/sda/stat": "100 0 1008 0 50 0 2000 0 0 600 0\n",
        "proc/200/fdinfo/5": "drm-driver:\tamdgpu\ndrm-pdev:\t0000:03:00.0\ndrm-client-id:\t7\ndrm-engine-gfx:\t1250000000 ns\ndrm-engine-compute:\t100000000 ns\n",
      }, function() { step(1000, next) })
    },
    // Two readings: CPU, disk and network figures.
    function() {
      const ff = units.get(firefox)
      check("computer CPU from two readings", near(Sampler.totals.cpu, 50), Sampler.totals.cpu)
      check("unit CPU from cpu.stat", near(ff.cpu, 25), ff.cpu)
      check("unit disk from its processes", near(ff.diskRead, 1000) && near(ff.diskWrite, 0), [ff.diskRead, ff.diskWrite])
      const sshd = units.get("system.slice/sshd.service")
      check("unit disk from io.stat, physical disks only", near(sshd.diskRead, 4096) && near(sshd.diskWrite, 0), [sshd.diskRead, sshd.diskWrite])
      check("disk totals", near(Sampler.totals.diskRead, 4096) && near(Sampler.totals.diskActive, 50), Sampler.totals)
      check("network totals, real adapters only", near(Sampler.totals.netDown, 2048) && near(Sampler.totals.netUp, 0), Sampler.totals)
      check("a group sums its rows", near(units.get("group:app").cpu, 25))
      check("GPU total", near(Sampler.totals.gpu, 37), Sampler.totals.gpu)
      check("GPU per app: the busiest engine, a client counted once", near(ff.gpu, 25) && near(units.get(pipewire).gpu, 0), [ff.gpu, units.get(pipewire).gpu])
      check("network per app unknown while nethogs is off", ff.netDown === -1, ff.netDown)
      check("values as dataChanged, no reset after the first fill", resets === 0 && changed > 0, [resets, changed])
      const a = Sampler.available
      check("available", a.gpu && a.gpuPerApp && a.network && a.networkPerApp && a.diskPerApp && a.fans, a)

      // Devices.
      check("devices in order", JSON.stringify(deviceIds()) === JSON.stringify(["cpu", "memory", "disk:sda", "net:eth0", "net:wlan0", "gpu:card0", "fans"]), deviceIds())
      const cpu = device("cpu")
      check("CPU device", cpu.name === "CPU" && cpu.product === "Test CPU 2000" && near(cpu.value, 50), cpu)
      check("CPU facts", near(fact(cpu, "speed"), 2.5e9) && near(fact(cpu, "temperature"), 55) && fact(cpu, "cores") === 2 &&
        fact(cpu, "logicalProcessors") === 2 && fact(cpu, "uptime") === 1234 && near(fact(cpu, "waiting"), 1.5) && fact(cpu, "processes") > 0, cpu.facts)
      const mem = device("memory")
      check("memory facts", fact(mem, "total") === 8192000000 && fact(mem, "swapTotal") === 2048000000 && fact(mem, "swapUsed") === 0 &&
        fact(mem, "compressed") === 20480000 && fact(mem, "cached") === 1024000000 && fact(mem, "memorySpeed") === undefined, mem.facts)
      const disk = device("disk:sda")
      check("disk device", disk.name === "Disk 0" && disk.product === "Test Disk 1TB" && fact(disk, "type") === "SSD" &&
        fact(disk, "capacity") === 2000000 * 512 && near(fact(disk, "temperature"), 41) && near(fact(disk, "activeTime"), 50) && near(fact(disk, "read"), 4096), disk)
      const eth = device("net:eth0"), wifi = device("net:wlan0")
      check("Ethernet", eth.name === "Ethernet" && eth.product === "eth0" && fact(eth, "linkSpeed") === 1e9 && near(fact(eth, "download"), 2048), eth)
      check("Wi-Fi", wifi.name === "Wi-Fi" && near(fact(wifi, "signal"), 80) && fact(wifi, "linkSpeed") === undefined, wifi)
      const gpu = device("gpu:card0")
      check("GPU", gpu.name === "GPU 0" && gpu.product === "AMD Radeon 840M / 860M Graphics" && near(gpu.value, 37) &&
        fact(gpu, "videoMemoryTotal") === 2048 * 1048576 && fact(gpu, "sharedMemory") === 128 * 1048576 && near(fact(gpu, "temperature"), 45) && fact(gpu, "driver") === "amdgpu", gpu)
      const fans = device("fans")
      check("fans and temperatures", fans.value === 1200 && fact(fans, "fan:CPU fan") === 1200 && fact(fans, "fan:Fan 2") === 800 &&
        near(fact(fans, "temp:k10temp Tctl"), 55) && near(fact(fans, "temp:nct6775 temp1"), 38), fans.facts)
      check("histories", JSON.stringify(Sampler.history("cpu")) === "[50]" && JSON.stringify(Sampler.history("cpu.1")) === "[50]" &&
        Sampler.history("memory").length === 2 && JSON.stringify(Sampler.history("disk:sda.read")) === "[4096]" &&
        JSON.stringify(Sampler.history("net:eth0.down")) === "[2048]" && JSON.stringify(Sampler.history("gpu:card0")) === "[37]" &&
        JSON.stringify(Sampler.history("fans.CPU fan")) === "[1200]" && Sampler.history("nothing").length === 0,
        [Sampler.history("cpu"), Sampler.history("memory"), Sampler.history("disk:sda.read")])
      check("headline series", cpu.series === "cpu" && disk.series === "disk:sda.active" && eth.series === "net:eth0.down" && gpu.series === "gpu:card0")
      next()
    },
    // Sorting, as layout changes.
    function() {
      const before = layouts
      units.sortKey = "memory"
      const bg = inGroup("background")
      check("sorted by memory, highest first", bg[0] === "Hyprland" && bg[1] === "Editor", bg)
      check("a sort is a layout change", layouts > before && resets === 0, [layouts, resets])
      units.sortKey = "name"
      units.descending = false
      check("sorted by name", JSON.stringify(inGroup("background")) === JSON.stringify(["Editor", "Files", "Hyprland", "locked", "pipewire"]), inGroup("background"))
      units.sortKey = "cpu"
      units.descending = true
      next()
    },
    // The filter.
    function() {
      units.filter = "pipe"
      check("filter by name", JSON.stringify(keys()) === JSON.stringify(["group:background", pipewire]), keys())
      units.filter = "qemu"
      const k = keys()
      check("filter by a process opens it", k.length === 3 && k[0] === "group:vm" && k[2] === "pid:400" && units.get(k[1]).expanded, k)
      units.filter = "mozilla"
      check("filter by window title", JSON.stringify(keys()) === JSON.stringify(["group:app", firefox]), keys())
      units.filter = "fire zebra"
      check("every word must match", units.count === 0, keys())
      units.filter = ""
      next()
    },
    // Flat.
    function() {
      units.flat = true
      const r = rows()
      check("flat: units only", r.length === 12 && r.every(x => x.rowType === "unit"), r.map(x => x.key))
      units.flat = false
      next()
    },
    // The View menu: no headings, a row per process, no containers.
    function() {
      units.toggle(firefox)
      units.grouped = false
      let r = rows(), k = keys()
      check("ungrouped: no headings, processes stay under their unit", r.every(x => x.rowType !== "group") &&
        k[k.indexOf(firefox) + 1].indexOf("pid:20") === 0 && k[k.indexOf(firefox) + 2].indexOf("pid:20") === 0, k)
      units.toggle(firefox)
      units.sortKey = "memory"
      const top = rows().map(x => x.memory)
      check("ungrouped: sorted as one list", top.every((v, i) => i === 0 || top[i - 1] >= v), top)
      units.sortKey = "cpu"

      units.grouped = true
      const sum = units.get("group:app").memory
      units.tree = false
      r = rows()
      check("list: a row per process, the kernel one row", r.every(x => x.rowType !== "unit" || x.key === "kernel") &&
        r.some(x => x.key === "pid:200") && r.some(x => x.key === "pid:201"), r.map(x => x.key))
      const p = r.find(x => x.key === "pid:201")
      check("list: a process has its app's icon and no indent", p.icon === "firefox" && p.depth === 1, p)
      check("list: a heading counts its rows and keeps its sum", units.get("group:app").count === 2 && units.get("group:app").memory === sum, units.get("group:app"))
      check("list: a unit's row is its main process", units.rowFor(firefox) === "pid:200" && units.rowFor("kernel") === "kernel", units.rowFor(firefox))
      units.grouped = false
      check("list, ungrouped: no headings", rows().every(x => x.rowType !== "group"), keys())
      units.filter = "isolated"
      check("list: the filter finds one process", JSON.stringify(keys()) === JSON.stringify(["pid:201"]), keys())
      units.filter = ""
      units.grouped = true
      units.tree = true
      check("tree: a process's row is its unit while it is closed", units.rowFor("pid:201") === firefox, units.rowFor("pid:201"))

      const ct = units.keyFor("container", "abcdef123456")
      const cpuTotal = Sampler.totals.cpu
      units.containers = false
      check("containers hidden, heading too", rows().every(x => x.kind !== "container") && units.rowFor(ct) === "", keys())
      check("a hidden container is still found and counted", units.keyFor("container", "abcdef123456") === ct && units.get(ct).name === "abcdef123456" && Sampler.totals.cpu === cpuTotal)
      units.filter = "abcdef"
      check("the filter tells of hidden matches", units.count === 0 && units.hiddenMatches === 1, [units.count, units.hiddenMatches])
      units.filter = "firefox"
      check("and of none", units.count > 0 && units.hiddenMatches === 0, units.hiddenMatches)
      units.filter = ""
      units.containers = true
      check("containers back", units.rowFor(ct) === ct && units.hiddenMatches === 0)

      // A change of what is listed sorts afresh, also while the order is held.
      units.holdOrder = true
      units.grouped = false
      const held = rows().map(x => x.cpu)
      check("ungrouped while held: sorted", held.every((v, i) => i === 0 || held[i - 1] >= v), held)
      units.holdOrder = false
      units.grouped = true
      next()
    },
    // A unit's processes.
    function() {
      units.toggle(firefox)
      step(1000, next)
    },
    function() {
      const k = keys()
      const at = k.indexOf(firefox)
      check("processes under their unit", k[at + 1] === "pid:200" && k[at + 2] === "pid:201" && units.get(firefox).expanded, k)
      const p = units.get("pid:200")
      check("process row", p.rowType === "process" && p.depth === 2 && p.kind === "app" && p.count === 1 && p.unit === "app-Hyprland-firefox-1a2b3c4d.scope", p)
      check("main process named after the app", p.name === "Firefox" && units.get("pid:201").name === "Isolated Web Co", [p.name, units.get("pid:201").name])
      check("process memory from status", p.memory === (400000 + 20000) * 1024, p.memory)
      check("process CPU from stat", near(p.cpu, 0), p.cpu)
      units.toggle(firefox)
      check("closing hides them", keys().indexOf("pid:200") < 0)
      // A process this person can't read.
      units.toggle(locked)
      step(1000, next)
    },
    function() {
      const p = units.get("pid:650"), u = units.get(locked)
      check("an unreadable process gives -1", p.memory === -1 && p.diskRead === -1 && u.diskRead === -1, [p, u.diskRead])
      units.toggle(locked)
      next()
    },
    // Order held while the pointer is over the rows.
    function() {
      units.holdOrder = true
      put({ ["sys/fs/cgroup/" + pipewire + "/cpu.stat"]: "usage_usec 2000000\n" }, function() { step(1000, next) })
    },
    function() {
      check("held: figures change, order stays", inGroup("background")[0] !== "pipewire" && near(units.get(pipewire).cpu, 50), [inGroup("background"), units.get(pipewire).cpu])
      units.holdOrder = false
      check("let go: sorted again", inGroup("background")[0] === "pipewire", inGroup("background"))
      check("top CPU", units.top("cpu").key === pipewire, units.top("cpu"))
      check("top memory", units.top("memory").name === "win11", units.top("memory"))
      check("top gives a unit row", units.top("disk").rowType === "unit", units.top("disk"))
      next()
    },
    // Actions write the cgroup's files.
    function() {
      Sampler.forceStop(firefox)
      Sampler.suspend(pipewire, true)
      Sampler.forceStop("kernel")
      Sampler.suspend("not/a/unit.service", true)
      later(300, next)
    },
    function() {
      check("forceStop writes cgroup.kill", read("sys/fs/cgroup/" + firefox + "/cgroup.kill") === "1", read("sys/fs/cgroup/" + firefox + "/cgroup.kill"))
      check("suspend writes cgroup.freeze", read("sys/fs/cgroup/" + pipewire + "/cgroup.freeze") === "1")
      check("the kernel can't be stopped", failures.indexOf("kernel") >= 0, failures)
      check("an unknown unit fails", failures.indexOf("not/a/unit.service") >= 0, failures)
      step(1000, next)
    },
    function() {
      check("frozen", units.get(pipewire).frozen === true)
      Sampler.suspend(pipewire, false)
      later(300, next)
    },
    function() {
      check("resume writes 0", read("sys/fs/cgroup/" + pipewire + "/cgroup.freeze") === "0")
      next()
    },
    // Graph.
    function() {
      let g = null, error = ""
      try {
        g = Qt.createQmlObject('import Karchy.TaskManager; Graph { width: 120; height: 60; series: "cpu"; series2: "cpu.0"; gridLines: 3; gridColor: "#40808080"; fillOpacity: 0.18; lineWidth: 2 }', root)
      } catch (e) { error = String(e) }
      check("Graph is created", g !== null && error === "", error)
      check("Graph's auto ceiling", g && g.axisTop === 50, g ? g.axisTop : null)
      if (g) { g.ceiling = 100; check("Graph's set ceiling", g.axisTop === 100) }
      const empty = Qt.createQmlObject('import Karchy.TaskManager; Graph { width: 50; height: 20; series: "nothing" }', root)
      check("Graph with no history", empty !== null && empty.axisTop === 1)
      const still = Qt.createQmlObject('import Karchy.TaskManager; Graph { width: 50; height: 20; series: "cpu"; slide: false }', root)
      check("Graph without sliding", still !== null && still.slide === false)
      next()
    },
    // Per-app network from nethogs (a stand-in in the fixture) while the
    // window is open.
    function() {
      Sampler.networkPerApp = true
      Sampler.active = true
      let tries = 0
      const wait = function() {
        const ff = units.get(firefox)
        if (near(ff.netDown, 2048) || ++tries > 40) {
          check("network per app from nethogs", near(ff.netDown, 2048) && near(ff.netUp, 1024), [ff.netDown, ff.netUp])
          check("a unit nethogs doesn't list reads 0", units.get(pipewire).netDown === 0, units.get(pipewire).netDown)
          const ct = units.get(units.keyFor("container", "abcdef123456"))
          check("a container's network from its own namespace", ct.netDown === 0 && ct.netUp === 0, [ct.netDown, ct.netUp])
          Sampler.active = false
          Sampler.networkPerApp = false
          check("still no reset", resets === 0, resets)
          next()
        } else later(200, wait)
      }
      later(200, wait)
    },
    // The summary view: the devices alone. The units stay as they were, no
    // process is read, and the first figures after it start afresh.
    function() {
      root.before = JSON.stringify(keys())
      root.cpuPoints = Sampler.history("cpu").length
      Sampler.devicesOnly = true
      put({ "proc/stat": "cpu  1400 0 500 8800 100 0 0 0 0 0\ncpu0 700 0 250 4400 50 0 0 0 0 0\ncpu1 700 0 250 4400 50 0 0 0 0 0\n" },
        function() { step(1000, next) })
    },
    function() {
      check("devices alone: a graph goes on", near(device("cpu").value, 30) && Sampler.history("cpu").length === root.cpuPoints + 1, device("cpu").value)
      check("devices alone: every device is there", deviceIds().length === 7, deviceIds())
      check("devices alone: processes aren't counted", fact(device("cpu"), "processes") === undefined && fact(device("cpu"), "threads") === undefined)
      check("devices alone: the units stay", JSON.stringify(keys()) === root.before && root.before !== "[]", keys())
      check("devices alone: the columns stay", Sampler.available.diskPerApp && Sampler.available.gpuPerApp, Sampler.available)
      put({ ["sys/fs/cgroup/" + firefox + "/cpu.stat"]: "usage_usec 95500000\n" }, function() { Sampler.devicesOnly = false; step(1000, next) })
    },
    function() {
      check("units again: no figure from before", units.get(firefox).cpu === -1, units.get(firefox).cpu)
      put({ ["sys/fs/cgroup/" + firefox + "/cpu.stat"]: "usage_usec 96000000\n" }, function() { step(1000, next) })
    },
    function() {
      check("units again: figures from the second reading", near(units.get(firefox).cpu, 25), units.get(firefox).cpu)
      next()
    },
  ] }

  function strain() { return [
    function() { step(1000, next) },
    function() { step(1000, next) },
    function() {
      const p = Sampler.pressure
      check("pressure under strain", near(p.memorySome, 45) && near(p.memoryFull, 30) && near(p.ioSome, 20) && near(p.ioFull, 12) && near(p.cpuSome, 12), p)
      check("memory nearly full", near(Sampler.totals.memoryPercent, 97.5), Sampler.totals.memoryPercent)
      const stuck = units.get(user + "/session.slice/stuck.service")
      check("a unit waiting on the disk is stuck", stuck.stuck === true, stuck)
      check("a unit with one process waiting isn't", units.get(firefox).stuck === false)
      check("swap in use", fact(device("memory"), "swapUsed") === 1500000 * 1024, device("memory").facts)
      check("memory waiting", near(fact(device("memory"), "waiting"), 45))
      check("top memory", units.top("memory").name === "win11", units.top("memory"))
      next()
    },
  ] }

  function noGpu() { return [
    function() { step(1000, next) },
    function() { step(1000, next) },
    function() {
      const a = Sampler.available
      check("nothing claimed that isn't there", !a.gpu && !a.gpuPerApp && !a.fans && !a.network && !a.networkPerApp, a)
      check("no GPU, fans or adapters as devices", JSON.stringify(deviceIds()) === JSON.stringify(["cpu", "memory", "disk:sda"]), deviceIds())
      check("GPU total absent, not 0", Sampler.totals.gpu === -1 && Sampler.totals.netDown === -1, Sampler.totals)
      const ff = units.get(firefox)
      check("GPU and network per app absent", ff.gpu === -1 && ff.netDown === -1, [ff.gpu, ff.netDown])
      Sampler.networkPerApp = true
      Sampler.active = true
      later(500, next)
    },
    function() {
      check("no nethogs: network per app stays absent", units.get(firefox).netDown === -1)
      Sampler.active = false
      next()
    },
  ] }

  function gone() {
    const s = user + "/session.slice/"
    return [
      function() { step(1000, next) },
      function() {
        const racing = units.get(s + "racing.service")
        check("a process that ended is left out", racing.count === 1 && JSON.stringify(racing.pids) === "[778]", racing)
        check("a unit whose processes all ended is no row", units.keyFor("background", "ghost.service") === "")
        check("an empty cgroup is no row", units.keyFor("background", "empty.service") === "")
        check("a unit with no cpu.stat still shows", units.get(s + "partial.service").name === "partial")
        check("doomed is there", units.get(s + "doomed.service").name === "doomed")
        put({
          ["sys/fs/cgroup/" + s + "doomed.service/cgroup.procs"]: "",
          ["sys/fs/cgroup/" + s + "doomed.service/cgroup.events"]: "populated 0\nfrozen 0\n",
          "proc/778/stat": "",
        }, function() { step(1000, next) })
      },
      function() {
        check("a unit that ended between readings goes", Object.keys(units.get(s + "doomed.service")).length === 0, keys())
        check("its last process ending takes the unit", Object.keys(units.get(s + "racing.service")).length === 0, keys())
        check("removed as rows, never a reset", removed > 0 && resets === 0, [removed, resets])
        check("no CPU figure without cpu.stat", units.get(s + "partial.service").cpu === -1)
        check("others stay", units.get("system.slice/cron.service").name === "crond" && units.get("kernel").count === 1)
        check("no error", Sampler.error === "", Sampler.error)
        next()
      },
    ]
  }
}
