// The shell's windows are karchy's, not the app "Quickshell": with
// Quickshell's own app id every one of them is claimed by Quickshell's
// desktop entry, and a floating window's titlebar, which shows the name of
// the app a window's class belongs to, read "Quickshell" on Settings, Quick
// install, Updates, Virtual machines and Containers alike (D-178). No desktop
// entry has this id, and none may be given this file name, so the titlebar
// shows each window's own title. Hyprland's rules match it as the class
// (default/hypr/apps). Not org.karchy.<name>: that is the class of karchy's
// terminal windows, which the rules treat as terminals.
//@ pragma AppId karchy-shell
// Without GTK_USE_PORTAL=1, which is for apps (default/hypr/envs.lua): in the
// shell it makes GTK, which Qt's theme starts, wait for the desktop portal,
// and that starts only after the session, so the bar came later at sign-in.
// Quickshell sets this for itself alone; what the shell opens gets the
// desktop's environment.
//@ pragma Env GTK_USE_PORTAL = 0
import QtQuick
import QtQml.Models
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io

import qs.Commons
import qs.Commons as Commons

import "plugins/bar"
import "services"
import "Commons/ShellConfigModel.js" as ShellConfigModel

ShellRoot {
  id: shell

  // Shared service instances. Plugins receive these via property injection
  // rather than re-importing them as singletons — relative-path imports do
  // not share singleton state, which silently leaves consumers with their
  // own empty copies.
  property PluginRegistry pluginRegistry: PluginRegistry { }
  property BarWidgetRegistry barWidgetRegistry: BarWidgetRegistry { }
  property AppLibrary appLibrary: AppLibrary { }
  property BrightnessKeys brightnessKeys: BrightnessKeys { host: shell }
  property LockKeys lockKeys: LockKeys { host: shell }
  property BackgroundIntro bootIntro: BackgroundIntro { host: shell }

  property string home: Quickshell.env("HOME")

  // The karchy-shell host is the long-running entry point. Plugins live in
  // sibling directories under plugins/. KARCHY_PATH is provided by the uwsm
  // session environment and is the single source of truth for this checkout.
  property string karchyPath: Quickshell.env("KARCHY_PATH")
  readonly property string shellPath: karchyPath + "/shell"
  readonly property string firstPartyPluginsDir: shellPath + "/plugins"
  readonly property string defaultsPath: karchyPath + "/karchy/shell.json"
  readonly property string userConfigPath: home + "/.config/karchy/shell.json"

  // Bundled fallback so the shell can start even when the default shell.json is
  // missing or unreadable. The bar config here mirrors the on-disk defaults
  // closely enough to render a usable bar; not authoritative.
  readonly property var builtinShellConfig: ({
    version: 1,
    idle: {
      screensaver: 150,
      lock: 300,
      suspend: 900,
      suspendOnAC: false
    },
    bar: {
      position: "top",
      background: "opaque",
      layout: {
        left: [{ id: "karchy.menu" }, { id: "karchy.workspaces" }],
        centerBegin: [],
        center: [{ id: "karchy.clock", format: "dddd HH:mm" }],
        centerEnd: [],
        right: [{ id: "karchy.audio" }]
      }
    },
    plugins: []
  })

  property var defaultsConfig: builtinShellConfig
  property var shellConfig: builtinShellConfig
  // shell.json has text the shell could not use; persisting would replace it with defaults.
  property bool userConfigUnreadable: false
  property bool pluginReloading: false
  property bool pluginReloadPending: false

  // An add-on package was installed, upgraded or removed. Scanning again is
  // enough: the panel, widget and service syncs add what is new and drop what
  // is gone, while everything else, Quick install's window doing the install
  // among it, stays up. Code an upgrade replaced runs from the next shell
  // start, as karchy's own does.
  Timer {
    id: addonRescanTimer
    interval: 150
    onTriggered: {
      if (shell.pluginReloading || shell.pluginRegistry.scanning) {
        restart()
        return
      }
      console.log("Add-ons changed, scanning plugins again")
      shell.pluginRegistry.rescan()
    }
  }

  onShellConfigChanged: {
    pluginRegistry.registryRevision++
    pluginRegistry.pluginsChanged()
  }

  // The defaults a user shell.json is laid over, and saved against.
  function shellDefaults() {
    return Util.isPlainObject(defaultsConfig) ? defaultsConfig : builtinShellConfig
  }

  function applyShellConfig() {
    // A valid user shell.json is laid over the defaults, so a file holding
    // one changed value keeps following every other default (D-56). A full
    // copy works the same, each of its keys winning. See ShellConfigModel.js.
    var defaults = shellDefaults()
    var user = null
    var userText = userConfigFile.text() || ""
    if (userText.trim()) {
      try {
        var parsed = JSON.parse(userText)
        if (Util.isPlainObject(parsed) && parsed.version === 1) user = parsed
        else if (Util.isPlainObject(parsed)) console.warn("shell.json missing version: 1, using defaults")
      } catch (e) {
        console.warn("shell.json parse failed, using defaults:", e)
      }
    }
    userConfigUnreadable = !!userText.trim() && !user
    shellConfig = user ? ShellConfigModel.merge(defaults, user) : defaults
  }

  function loadDefaults(raw) {
    var text = String(raw || "").trim()
    if (!text) {
      defaultsConfig = builtinShellConfig
      applyShellConfig()
      return
    }
    try {
      var parsed = JSON.parse(text)
      if (Util.isPlainObject(parsed) && parsed.version === 1) defaultsConfig = parsed
      else defaultsConfig = builtinShellConfig
    } catch (e) {
      console.warn("default shell.json parse failed, using builtin:", e)
      defaultsConfig = builtinShellConfig
    }
    applyShellConfig()
  }

  // Every write of the user's shell.json comes through here. The shell runs
  // with the whole config; the file gets only what differs from the defaults,
  // so the rest keeps following them. A full copy from before this shrinks to
  // its differences here, on the first save.
  function persistShellConfig(nextConfig) {
    var payload = JSON.parse(JSON.stringify(nextConfig))
    payload.version = 1
    shellConfig = payload
    if (userConfigUnreadable) {
      console.warn("shell.json is unreadable, not overwriting it; fix it to save bar changes")
      return
    }
    var saved = ShellConfigModel.userFileFor(shellDefaults(), payload)
    userConfigFile.setText(JSON.stringify(saved, null, 2) + "\n")
  }

  readonly property var barConfig: shellConfig && Util.isPlainObject(shellConfig.bar) ? shellConfig.bar : builtinShellConfig.bar
  // The bar's size (bar.size, Settings › Appearance) sizes everything drawn on
  // the bar, through Style.bar.
  Binding {
    target: Style
    property: "barLarge"
    value: shell.barConfig && shell.barConfig.size === "large"
  }
  // Settings › Sound › "Allow volume above 100%" (sound.overAmplification):
  // how far every volume control in the shell goes (D-284).
  Binding {
    target: AudioControl
    property: "overAmplification"
    value: !!(shell.shellConfig && shell.shellConfig.sound && shell.shellConfig.sound.overAmplification === true)
  }
  FileView {
    id: defaultsFile
    path: shell.defaultsPath
    watchChanges: true
    printErrors: false
    onLoaded: shell.loadDefaults(text())
    onLoadFailed: function(error) {
      console.warn("default shell.json load failed: " + error + " path=" + shell.defaultsPath)
      shell.loadDefaults("")
    }
    onFileChanged: reload()
  }

  FileView {
    id: userConfigFile
    path: shell.userConfigPath
    watchChanges: true
    atomicWrites: true
    printErrors: false
    onLoaded: shell.applyShellConfig()
    onLoadFailed: function(error) { shell.applyShellConfig() }
    onFileChanged: reload()
  }

  Component.onCompleted: {
    console.log("karchy-shell paths",
      "karchyPath=" + shell.karchyPath,
      "shellDir=" + Quickshell.shellDir,
      "firstPartyPluginsDir=" + shell.firstPartyPluginsDir,
      "defaultsPath=" + shell.defaultsPath,
      "userConfigPath=" + shell.userConfigPath)
    pluginRegistry.firstPartyDir = shell.firstPartyPluginsDir
    pluginRegistry.shellConfigProvider = function() { return shell.shellConfig }
    pluginRegistry.shellConfigMutator = function(mutate) { shell.mutateShellConfig(mutate) }
    pluginRegistry.rescan()
    shell._syncServices()
  }

  function mutateShellConfig(mutator) {
    var copy = JSON.parse(JSON.stringify(shellConfig || builtinShellConfig))
    mutator(copy)
    persistShellConfig(copy)
  }

  // Exposed as a property so child plugins (notifications, future panels)
  // can read barSize/barHidden/position to anchor relative to the bar.
  property var bar: null

  Component {
    id: barComponent
    Bar { }
  }

  Loader {
    id: barLoader

    sourceComponent: barComponent
    onLoaded: {
      item.karchyPath = shell.karchyPath
      item.shell = shell
      item.barWidgetRegistry = shell.barWidgetRegistry
      item.barConfig = Qt.binding(function() { return shell.barConfig })
      shell.bar = item
    }
  }

  // ------------------------------------------------------------- services
  //
  // Generic loader for any enabled plugin that declares kind "service".
  // Services load by default; disabledPlugins[] in shell.json switches one off.
  Item {
    id: serviceHost
    visible: false
  }

  property var _services: ({})

  // Reassigned as each service registers, so a binding that reads this before
  // looking a service up by id re-evaluates once that service exists.
  readonly property var services: _services

  function serviceFor(pluginId) {
    return _services[String(pluginId)] || null
  }

  // What every plugin is handed: the shell itself, its manifest, and the
  // registries. The properties a plugin does not declare are skipped.
  function injectPluginProperties(target, manifest) {
    if ("karchyPath" in target) target.karchyPath = shell.karchyPath
    if ("shell" in target) target.shell = shell
    if ("manifest" in target) target.manifest = manifest
    if ("barWidgetRegistry" in target) target.barWidgetRegistry = shell.barWidgetRegistry
    if ("pluginRegistry" in target) target.pluginRegistry = shell.pluginRegistry
  }

  function hasServiceEntry(manifest) {
    return !!manifest && Array.isArray(manifest.kinds) && manifest.kinds.indexOf("service") !== -1
      && !!manifest.entryPoints && !!manifest.entryPoints.service
  }

  function ensureService(pluginId) {
    var key = String(pluginId)
    if (_services[key]) return _services[key]
    var manifest = pluginRegistry && pluginRegistry.installedPlugins
      ? pluginRegistry.installedPlugins[key] : null
    if (!shell.hasServiceEntry(manifest)) return null
    var url = pluginRegistry.entryPointUrl(manifest, "service")
    if (!url) return null

    var comp = Qt.createComponent(url, Component.PreferSynchronous)
    function finalize() {
      if (comp.status !== Component.Ready) {
        console.warn("service plugin load failed for " + key + ": " + comp.errorString())
        return
      }
      var inst = comp.createObject(serviceHost)
      if (!inst) {
        console.warn("service plugin createObject returned null for", key)
        return
      }
      shell.injectPluginProperties(inst, manifest)
      var snext = ({})
      for (var sk in _services) snext[sk] = _services[sk]
      snext[key] = inst
      _services = snext
    }
    if (comp.status === Component.Loading) {
      comp.statusChanged.connect(finalize)
      return null
    }
    finalize()
    return _services[key] || null
  }

  function _syncServices() {
    if (!pluginRegistry || !pluginRegistry.installedPlugins) return
    var plugins = pluginRegistry.installedPlugins
    for (var id in plugins) {
      var m = plugins[id]
      if (!shell.hasServiceEntry(m) || !pluginRegistry.isEnabled(id)) continue
      if (_services[id]) {
        // A kept instance outlives the rescan; hand it the fresh manifest.
        if ("manifest" in _services[id]) _services[id].manifest = m
        continue
      }
      ensureService(id)
    }
    // Drop services for plugins that have been disabled or removed, or that
    // no longer declare a service entry point.
    for (var existingId in _services) {
      var stillThere = plugins[existingId]
      if (shell.hasServiceEntry(stillThere) && pluginRegistry.isEnabled(existingId)) continue
      var inst = _services[existingId]
      if (inst && typeof inst.destroy === "function") inst.destroy()
      var next = ({})
      for (var k in _services) if (k !== existingId) next[k] = _services[k]
      _services = next
    }
  }

  function serviceKeepLoaded(pluginId) {
    var plugins = pluginRegistry && pluginRegistry.installedPlugins
    var manifest = plugins ? plugins[pluginId] : null
    return !!(manifest && manifest.keepLoaded === true)
  }

  // keepLoaded services (lock, idle, polkit) must survive plugin hot-reload.
  // Destroying karchy.lock drops the ext-session-lock client while Hyprland
  // still holds the lock, which surfaces the crashed-lockscreen fallback.
  function unloadPluginServices() {
    var next = ({})
    for (var existingId in _services) {
      if (serviceKeepLoaded(existingId)) {
        next[existingId] = _services[existingId]
        continue
      }
      var inst = _services[existingId]
      if (inst && typeof inst.destroy === "function") inst.destroy()
    }
    _services = next
  }

  Connections {
    target: shell.pluginRegistry
    function onPluginsChanged() {
      if (!shell.pluginReloading) shell._syncServices()
    }
  }

  // Writes inline settings to a bar layout entry or top-level plugin entry in
  // shell.json. moduleName is the entry id; settings is the merged plugin
  // state. Returns true if anything actually changed. Compute the proposed
  // new shellConfig in a local clone, and only persist if anything actually
  // changed so reactive bindings do not dirty shell.json unnecessarily.
  function updateEntryInline(moduleName, settings) {
    var stripped = Util.canonicalWidgetId(moduleName)
    var copy = JSON.parse(JSON.stringify(shellConfig || builtinShellConfig))
    if (!Util.isPlainObject(copy.bar)) copy.bar = { layout: {} }
    if (!Util.isPlainObject(copy.bar.layout)) copy.bar.layout = {}
    if (!Array.isArray(copy.plugins)) copy.plugins = []

    var sections = Util.barSections
    var foundInLayout = false
    var dirty = false
    for (var s = 0; s < sections.length; s++) {
      var arr = copy.bar.layout[sections[s]] || []
      for (var i = 0; i < arr.length; i++) {
        if (arr[i] && Util.canonicalWidgetId(arr[i].id) === stripped) {
          var next = { id: stripped }
          for (var k in settings) if (k !== "id") next[k] = settings[k]
          if (JSON.stringify(arr[i]) !== JSON.stringify(next)) {
            arr[i] = next
            dirty = true
          }
          foundInLayout = true
        }
      }
    }
    if (!foundInLayout) {
      for (var j = 0; j < copy.plugins.length; j++) {
        if (copy.plugins[j] && copy.plugins[j].id === stripped) {
          var pnext = { id: stripped }
          for (var pk in settings) if (pk !== "id") pnext[pk] = settings[pk]
          if (JSON.stringify(copy.plugins[j]) !== JSON.stringify(pnext)) {
            copy.plugins[j] = pnext
            dirty = true
          }
        }
      }
    }
    if (!dirty) return false
    persistShellConfig(copy)
    return true
  }

  // ---------------------------------------------------------- on-demand panels

  // openPanelIds is a plain object treated as a set. A plugin id maps to
  // `true` while the panel is summoned; deleting the key (well, building a new
  // object without it) hides it. Reassigning the whole object is required for
  // QML to notice the change.
  property var openPanelIds: ({})

  // Pending payloads to deliver to a plugin's open() once its loader resolves.
  // Keyed by plugin id; the value is an array so two summon() calls before
  // the Loader resolves both reach the plugin in arrival order rather than
  // the second clobbering the first.
  property var pendingPayloads: ({})

  // Bar-widget panels (audio, bluetooth, network, power, monitor, etc.)
  // are mounted inside the bar, not via the panel loader below. Route
  // summon/hide/toggle to the live bar instance so panel hotkeys survive
  // plugin/bar reloads: the bar re-creates the widget, while a fixed IPC
  // target only ever routes to one of the per-monitor instances.
  function isBarWidgetPanelPlugin(pluginId) {
    var plugins = shell.pluginRegistry.installedPlugins
    var m = plugins[String(pluginId || "")]
    if (!m || !Array.isArray(m.kinds)) return false
    if (m.kinds.indexOf("bar-widget") === -1) return false
    // Plugins that are also panel/overlay/menu kinds are owned by the
    // panel loader (e.g. karchy.menu); let that path handle them.
    var loaderKinds = ["panel", "overlay", "menu"]
    for (var i = 0; i < loaderKinds.length; i++) {
      if (m.kinds.indexOf(loaderKinds[i]) !== -1) return false
    }
    return true
  }

  function summon(pluginId, payloadJson) {
    var id = String(pluginId || "")
    if (!id) return false
    var plugins = shell.pluginRegistry.installedPlugins
    if (!plugins[id]) {
      console.warn("summon: unknown plugin", id)
      return false
    }
    // A disabled plugin has no Loader, so setting openPanelIds would only
    // produce an invisible "open" state that toggle() then has to unwind.
    // Tell the caller plainly instead of silently no-op'ing.
    if (!shell.pluginRegistry.isEnabled(id)) {
      console.warn("summon: plugin not enabled, not summoning:", id)
      return false
    }
    // Bar widgets take no payload; payloadJson is dropped on this path.
    if (shell.isBarWidgetPanelPlugin(id)) {
      var summoned = shell.bar && typeof shell.bar.summonBarWidget === "function"
        && shell.bar.summonBarWidget(id)
      if (!summoned) console.warn("summon: no live bar widget for:", id)
      return summoned === true
    }
    // The power key opens the power menu even while the screen is locked
    // (its binding is locked = true, so Settings › Power's Sleep or Shut down
    // work there). The menu would open behind the lock, so the lock says
    // what to do instead.
    if (id === "karchy.menu" && shell.powerMenuBehindLock(payloadJson)) return false
    var wasOpen = isPluginOpen(id)
    var next = ({})
    for (var k in openPanelIds) next[k] = openPanelIds[k]
    next[id] = true
    openPanelIds = next

    // Stash payload so the Loader.onLoaded handler can hand it to open().
    var pending = ({})
    for (var p in pendingPayloads) pending[p] = pendingPayloads[p].slice()
    var queue = pending[id] || []
    queue.push(payloadJson || "")
    pending[id] = queue
    pendingPayloads = pending

    // If the plugin is keepLoaded and already mounted, deliver immediately.
    deliverIfLoaded(id)
    // A window asked for while it is open comes to the front where it is, as
    // on Windows: it can be on another workspace or behind other windows.
    if (wasOpen) focusPluginWindow(id)
    return true
  }

  function powerMenuBehindLock(payloadJson) {
    var lock = shell.serviceFor("karchy.lock")
    if (!lock || !lock.currentlyLocked()) return false
    var payload = null
    try { payload = JSON.parse(payloadJson || "{}") } catch (e) { return false }
    if (!payload || payload.menu !== "system") return false
    lock.showPowerMenuNotice()
    return true
  }

  // Hyprland goes to the window's workspace and gives it the keyboard, and a
  // floating window that gets the keyboard is raised (default/hypr/stacking.lua,
  // o.focus_window in default/hypr/activation.lua). The window is found by the shell's class and
  // its title together: a title alone ("Settings") can be another app's window.
  function focusPluginWindow(pluginId) {
    var loader = panelLoaders[pluginId]
    var title = loader && loader.item ? loader.item.windowTitle : ""
    if (!title) return
    var toplevels = Hyprland.toplevels.values
    for (var i = 0; i < toplevels.length; i++) {
      var toplevel = toplevels[i]
      if (toplevel.title !== title || !toplevel.wayland || toplevel.wayland.appId !== Quickshell.appId) continue
      Hyprland.dispatch('o.focus_window("address:0x' + toplevel.address + '")')
      return
    }
  }

  function hide(pluginId) {
    var id = String(pluginId || "")
    if (!id) return false
    if (shell.isBarWidgetPanelPlugin(id)) {
      var hidden = shell.bar && typeof shell.bar.hideBarWidget === "function"
        && shell.bar.hideBarWidget(id)
      if (!hidden) console.warn("hide: no live bar widget for:", id)
      return hidden === true
    }
    invokeIfLoaded(id, "close", null)
    if (!openPanelIds[id]) return true
    var next = ({})
    for (var k in openPanelIds) if (k !== id) next[k] = openPanelIds[k]
    openPanelIds = next
    return true
  }

  function isPluginOpen(pluginId) {
    var id = String(pluginId || "")
    if (shell.isBarWidgetPanelPlugin(id)) {
      return shell.bar && typeof shell.bar.isBarWidgetOpen === "function"
        ? shell.bar.isBarWidgetOpen(id)
        : false
    }
    var loader = panelLoaders[id]
    if (loader && loader.item && loader.item.opened !== undefined)
      return loader.item.opened === true
    return openPanelIds[id] === true
  }

  function toggle(pluginId, payloadJson) {
    var id = String(pluginId || "")
    return isPluginOpen(id) ? hide(id) : summon(id, payloadJson)
  }

  // Map of pluginId -> Loader, populated by the Instantiator delegate below.
  property var panelLoaders: ({})

  function registerPanelLoader(pluginId, loader) {
    var next = ({})
    for (var k in panelLoaders) next[k] = panelLoaders[k]
    next[pluginId] = loader
    panelLoaders = next
    deliverIfLoaded(pluginId)
  }

  function unregisterPanelLoader(pluginId) {
    if (!panelLoaders[pluginId]) return
    var next = ({})
    for (var k in panelLoaders) if (k !== pluginId) next[k] = panelLoaders[k]
    panelLoaders = next
  }

  function unloadPanels() {
    for (var id in panelLoaders) hide(id)
    panelEntryModel.clear()
    panelLoaders = ({})
    pendingPayloads = ({})
    openPanelIds = ({})
  }

  function deliverIfLoaded(pluginId) {
    var loader = panelLoaders[pluginId]
    if (!loader || !loader.item) return
    var queue = pendingPayloads[pluginId]
    if (!Array.isArray(queue) || queue.length === 0) return
    if (typeof loader.item.open === "function") {
      for (var i = 0; i < queue.length; i++) {
        try { loader.item.open(queue[i]) } catch (e) {
          console.warn("plugin " + pluginId + " open() threw:", e)
        }
      }
    }
    var next = ({})
    for (var k in pendingPayloads) if (k !== pluginId) next[k] = pendingPayloads[k].slice()
    pendingPayloads = next
  }

  function invokeIfLoaded(pluginId, method, arg) {
    var loader = panelLoaders[pluginId]
    if (!loader || !loader.item) return
    if (typeof loader.item[method] !== "function") return
    try { loader.item[method](arg) } catch (e) {
      console.warn("plugin " + pluginId + " " + method + "() threw:", e)
    }
  }

  function callIfLoaded(pluginId, method, arg) {
    var id = String(pluginId || "")
    var loader = panelLoaders[id]
    if (!loader || !loader.item) return "unknown"
    if (typeof loader.item[method] !== "function") return "unknown"
    try {
      var result = loader.item[method](arg)
      return result === undefined || result === null ? "ok" : String(result)
    } catch (e) {
      console.warn("plugin " + id + " " + method + "() threw:", e)
      return "error"
    }
  }

  // One Loader per discoverable panel/overlay/menu plugin. Active when the
  // host marks it open. The Loader holds onto the instance while active so the
  // plugin's FloatingWindow + state survive between summons within a session.
  //
  // The entries live in a ListModel synced in place. Handing the Instantiator
  // a fresh array instead rebuilt every panel on every plugin change, four
  // times over during startup: each rebuild started a new asynchronous load of
  // every keepLoaded panel while the last was in flight, so two OSDs could run
  // at once, each registering its IPC handler. A full plugin reload clears
  // the model in unloadPanels, so panels still rebuild from fresh code then.
  ListModel { id: panelEntryModel }

  function syncPanelEntries() {
    var wanted = ({})
    var order = []
    var entries = computePanelEntries()
    for (var i = 0; i < entries.length; i++) {
      var entry = entries[i]
      entry.sourceUrl = String(shell.pluginRegistry.entryPointUrl(entry.manifest, entry.kind) || "")
      wanted[entry.id] = entry
      order.push(entry.id)
    }

    // Keep an entry whose plugin still loads the same way; drop the rest.
    for (var j = panelEntryModel.count - 1; j >= 0; j--) {
      var row = panelEntryModel.get(j)
      var next = wanted[row.pluginId]
      if (next && next.kind === row.entryKind && next.keepLoaded === row.keepLoaded && next.sourceUrl === row.sourceUrl) {
        delete wanted[row.pluginId]
      } else {
        panelEntryModel.remove(j)
      }
    }

    for (var k = 0; k < order.length; k++) {
      var added = wanted[order[k]]
      if (!added) continue
      panelEntryModel.append({ pluginId: added.id, entryKind: added.kind, keepLoaded: added.keepLoaded, sourceUrl: added.sourceUrl })
    }
  }

  function computePanelEntries() {
    var out = []
    var plugins = shell.pluginRegistry.installedPlugins
    var panelKinds = ["panel", "overlay", "menu"]
    for (var id in plugins) {
      var m = plugins[id]
      if (!m || !Array.isArray(m.kinds)) continue
      var matched = false
      for (var i = 0; i < panelKinds.length; i++)
        if (m.kinds.indexOf(panelKinds[i]) !== -1) { matched = true; break }
      if (!matched) continue
      if (!shell.pluginRegistry.isEnabled(id)) continue
      var kind = m.kinds.indexOf("panel") !== -1 ? "panel"
        : (m.kinds.indexOf("overlay") !== -1 ? "overlay" : "menu")
      out.push({ id: id, manifest: m, kind: kind, keepLoaded: m.keepLoaded === true })
    }
    return out
  }

  Connections {
    target: shell.pluginRegistry
    function onPluginsChanged() { if (!shell.pluginReloading) shell.syncPanelEntries() }
  }

  Instantiator {
    model: panelEntryModel
    active: true

    delegate: QtObject {
      id: panelEntry
      required property string pluginId
      required property string entryKind
      required property bool keepLoaded
      required property string sourceUrl
      // The manifest can be replaced on a rescan without the entry changing.
      readonly property var manifest: shell.pluginRegistry.installedPlugins[pluginId]

      // A window that started an action (an install, a container's stop)
      // says so with `actionRunning`, and stays loaded, hidden, until the
      // action ends: closing the window doesn't kill the command or lose
      // what it does when it finishes, and opening it again shows the same
      // run (D-192), as closing the Store on Windows doesn't cancel a
      // download. It is unloaded a moment after the action ends, so what
      // runs on from the action's end (the last output, a follow-up that
      // starts on the next turn) runs on a live plugin.
      readonly property bool actionRunning: panelLoader.item !== null && panelLoader.item.actionRunning === true
      property bool actionHold: false
      onActionRunningChanged: {
        if (actionRunning) { actionRelease.stop(); actionHold = true }
        else actionRelease.restart()
      }
      property Timer actionRelease: Timer {
        interval: 2000
        onTriggered: panelEntry.actionHold = false
      }

      property Loader panelLoader: Loader {
        source: panelEntry.sourceUrl
        active: panelEntry.sourceUrl !== "" && (panelEntry.keepLoaded || shell.openPanelIds[panelEntry.pluginId] === true
          || panelEntry.actionHold)
        asynchronous: true
        onLoaded: {
          if (!item) return
          shell.injectPluginProperties(item, panelEntry.manifest)
          // Plugins that pair a panel UI with a service entry read shared
          // state off `service`. Hand them the matching singleton if one was
          // loaded.
          if ("service" in item) item.service = shell.serviceFor(panelEntry.pluginId)
          shell.registerPanelLoader(panelEntry.pluginId, this)
        }
        onStatusChanged: {
          if (status === Loader.Error) {
            // Loader.errorString() reflects the source-load failure even when
            // sourceComponent is null. Surface both so the user sees something
            // actionable instead of a panel that silently refuses to open.
            var detail = errorString && errorString() ? errorString() : ""
            if (!detail && sourceComponent) detail = sourceComponent.errorString()
            console.warn("panel plugin " + panelEntry.pluginId + " failed to load:", detail)
            shell.hide(panelEntry.pluginId)
          }
        }
        Component.onDestruction: shell.unregisterPanelLoader(panelEntry.pluginId)
      }
    }
  }

  // ---------------------------------------------------------- plugin loader

  // Mirror plugin registry state into BarWidgetRegistry whenever it changes.
  // Each enabled plugin with kind "bar-widget" gets a Component created from
  // its manifest entry point and registered under its manifest id, the
  // shell's own widgets and add-on widgets alike.
  Connections {
    target: shell.pluginRegistry
    function onPluginsChanged() { if (!shell.pluginReloading) shell.syncPluginWidgets() }
  }

  property var pluginWidgetComponents: ({})

  function syncPluginWidgets() {
    var plugins = shell.pluginRegistry.installedPlugins
    var seen = ({})

    for (var pluginId in plugins) {
      var manifest = plugins[pluginId]
      if (!manifest || !manifest.kinds || manifest.kinds.indexOf("bar-widget") === -1) continue
      if (!shell.pluginRegistry.isEnabled(pluginId)) continue

      var registryKey = String(manifest.id)
      seen[registryKey] = true

      // Already loaded with matching source — leave it alone.
      var existing = pluginWidgetComponents[registryKey]
      var url = shell.pluginRegistry.entryPointUrl(manifest, "barWidget")
      if (!url) {
        console.warn("Plugin " + manifest.id + " has no barWidget entry point")
        continue
      }
      var meta = manifest.barWidget || {}
      meta = {
        displayName: meta.displayName || manifest.name,
        description: meta.description || manifest.description,
        category: meta.category || "Plugin",
        allowMultiple: meta.allowMultiple === true,
        defaults: meta.defaults || {},
        settingsForm: meta.settingsForm || "",
        schema: meta.schema || [],
        pluginId: manifest.id,
        sourceDir: manifest.__sourceDir || "",
        source: "plugin"
      }

      // A load already in flight for this URL registers itself when it
      // finishes. Starting a second one produces a second Component for the
      // same widget, and swapping a slot's component rebuilds its item —
      // briefly running two of the widget, each registering its IPC handler.
      if (existing && existing.url === url && !existing.component) continue

      // If the component URL is unchanged, just refresh the metadata in
      // place. We can't skip this even when the URL matches: manifests can
      // change schema, defaults, or sourceDir between rescans, and the
      // settings panel reads metadata from the registry.
      if (existing && existing.url === url && shell.barWidgetRegistry.has(registryKey)) {
        shell.barWidgetRegistry.register(registryKey, existing.component, meta)
        continue
      }

      loadPluginWidget(registryKey, url, meta)
    }

    // Drop registrations for plugins that are no longer present or enabled,
    // and the claims of loads still in flight for them: such a load finds its
    // claim gone when it finishes, and registers nothing.
    var trackedIds = Object.keys(pluginWidgetComponents)
    var next = null
    for (var i = 0; i < trackedIds.length; i++) {
      var id = trackedIds[i]
      if (seen[id]) continue
      if (shell.barWidgetRegistry.has(id)) shell.barWidgetRegistry.unregister(id)
      if (!next) {
        next = ({})
        for (var k in pluginWidgetComponents) next[k] = pluginWidgetComponents[k]
      }
      delete next[id]
    }
    if (next) pluginWidgetComponents = next
  }

  function unloadPluginWidgets() {
    for (var id in pluginWidgetComponents) shell.barWidgetRegistry.unregister(id)
    pluginWidgetComponents = ({})
  }

  function reloadPlugins() {
    if (shell.pluginReloading || shell.pluginRegistry.scanning) {
      shell.pluginReloadPending = true
      return
    }
    shell.pluginReloading = true
    shell.unloadPanels()
    shell.unloadPluginServices()
    shell.unloadPluginWidgets()
    Qt.callLater(shell.finishPluginReload)
  }

  function finishPluginReload() {
    if (!shell.pluginReloading) return
    if (shell.pluginRegistry.scanning) {
      shell.pluginReloadPending = true
      return
    }
    if (typeof Qt.clearComponentCache === "function") Qt.clearComponentCache()
    shell.pluginRegistry.rescan()
  }

  Connections {
    target: shell.pluginRegistry
    function onAddonChanged(pluginId) {
      addonRescanTimer.restart()
    }
    function onScanFinished() {
      if (shell.pluginReloadPending) {
        shell.pluginReloadPending = false
        shell.pluginReloading = false
        Qt.callLater(shell.reloadPlugins)
        return
      }
      shell.pluginReloading = false
      shell._syncServices()
      shell.syncPanelEntries()
      shell.syncPluginWidgets()
    }
  }

  function setPluginWidgetComponent(registryKey, entry) {
    var next = ({})
    for (var k in pluginWidgetComponents) if (k !== registryKey) next[k] = pluginWidgetComponents[k]
    if (entry) next[registryKey] = entry
    pluginWidgetComponents = next
  }

  function loadPluginWidget(registryKey, url, meta) {
    // Claim the key before the component exists. Qt.createComponent is
    // asynchronous and syncPluginWidgets runs several times while the shell
    // starts, so without a marker the later passes cannot tell a load in
    // flight from one that never happened.
    var claim = { url: url, component: null }
    setPluginWidgetComponent(registryKey, claim)

    var comp = Qt.createComponent(url, Component.Asynchronous)
    function finalize() {
      if (comp.status === Component.Loading) return
      // The load can finish after its widget was switched off or removed, or
      // after the plugins began to reload. Registering it then would bring
      // the widget back, and after a reload as the code from before it.
      var current = shell.pluginRegistry.installedPlugins[registryKey]
      var wanted = shell.pluginRegistry.hasKind(current, "bar-widget")
        && shell.pluginRegistry.isEnabled(registryKey)
        && shell.pluginRegistry.entryPointUrl(current, "barWidget") === url
      if (pluginWidgetComponents[registryKey] !== claim || !wanted || shell.pluginReloading) {
        if (pluginWidgetComponents[registryKey] === claim) shell.setPluginWidgetComponent(registryKey, null)
        comp.destroy()
        return
      }
      if (comp.status === Component.Ready) {
        shell.barWidgetRegistry.register(registryKey, comp, meta)
        shell.setPluginWidgetComponent(registryKey, { url: url, component: comp })
      } else if (comp.status === Component.Error) {
        console.warn("Plugin widget " + registryKey + " failed: " + comp.errorString())
        // Drop the claim so a later rescan can retry.
        shell.setPluginWidgetComponent(registryKey, null)
        shell.pluginRegistry.pluginLoadFailed(registryKey, comp.errorString())
        comp.destroy()
      }
    }
    if (comp.status === Component.Loading) {
      comp.statusChanged.connect(finalize)
    } else {
      finalize()
    }
  }

  // ------------------------------------------------------ global shortcuts
  //
  // Bindings that open a menu route or panel, or step the volume, dispatch
  // these through Hyprland, so a keypress reaches the shell without spawning
  // an IPC client or script. The list is shared with default/hypr/helpers.lua, which binds a
  // route or panel missing from it through the command instead.

  function parseShortcuts(raw) {
    var entries = []
    var lines = String(raw || "").split("\n")
    for (var i = 0; i < lines.length; i++) {
      var match = /^([A-Za-z]+)\s+(\S+)\s*$/.exec(lines[i])
      if (match && ["menu", "panel", "audio", "brightness", "ipc"].indexOf(match[1]) !== -1)
        entries.push({ kind: match[1], target: match[2], name: match[1] + "." + match[2] })
    }
    return entries
  }

  // The IPC targets an ipc shortcut may name, and the service that owns each.
  readonly property var ipcShortcutServices: ({ media: "karchy.media", notifications: "karchy.notifications" })

  function runShortcut(entry) {
    if (entry.kind === "menu") {
      shell.toggle("karchy.menu", JSON.stringify({ menu: entry.target }))
    } else if (entry.kind === "ipc") {
      // "media.next" runs the media service's own IPC handler for next.
      var dot = entry.target.indexOf(".")
      var target = entry.target.slice(0, dot)
      var method = entry.target.slice(dot + 1)
      var service = shell.serviceFor(shell.ipcShortcutServices[target] || "")
      if (!service || !service.runShortcut(method))
        Util.execArgv(["karchy-shell", target, method])
    } else if (entry.kind === "brightness") {
      if (!shell.brightnessKeys.handle(entry.target))
        Util.execArgv(["karchy-brightness-display", entry.target === "raise" ? "+5%" : "5%-"])
    } else if (entry.kind === "audio") {
      var media = shell.serviceFor("karchy.media")
      if (!media || !media.handleVolumeKey(entry.target))
        Util.execArgv(["karchy-audio-output-volume", entry.target])
    } else {
      shell.toggle(entry.target, "{}")
    }
  }

  FileView {
    id: shortcutsFile
    path: shell.karchyPath + "/default/karchy/shortcuts"
    watchChanges: true
    onFileChanged: reload()
  }

  Variants {
    model: shell.parseShortcuts(shortcutsFile.text())

    GlobalShortcut {
      required property var modelData

      appid: "karchy"
      name: modelData.name
      description: modelData.kind === "audio" || modelData.kind === "brightness" ? (modelData.kind === "audio" ? Commons.I18n.t("shortcuts.volume") : Commons.I18n.t("shortcuts.brightness")).arg(modelData.target) : (modelData.kind === "ipc" ? Commons.I18n.t("shortcuts.run").arg(modelData.target) : Commons.I18n.t("shortcuts.toggle").arg(modelData.target).arg(modelData.kind))
      onPressed: shell.runShortcut(modelData)
    }
  }

  // ------------------------------------------------------------ IPC socket
  //
  // karchy-shell reaches the shell here first: a qs ipc client costs ~45ms
  // to start per call, socat ~5ms. A request is target, method and arguments
  // separated by unit separators and ended by a record separator. The reply is
  // "OK" and the output, or "SKIP" when nothing ran (no such target or
  // function, or the wrong number of arguments), which karchy-shell hands to
  // qs ipc for its exact answer. The socket sits in XDG_RUNTIME_DIR, private
  // to the user like qs ipc's own. Like qs ipc, it belongs to one shell: the
  // one running this config on this display. karchy-shell derives the same
  // name from the same two values.
  readonly property string ipcSocketPath: Quickshell.env("XDG_RUNTIME_DIR") + "/karchy-shell-"
    + Qt.md5(shell.karchyPath + "/shell\n" + Quickshell.env("WAYLAND_DISPLAY")).slice(0, 16) + ".sock"

  SocketServer {
    active: shell.karchyPath !== ""
    path: shell.ipcSocketPath

    handler: Socket {
      id: connection

      parser: SplitParser {
        splitMarker: "\u001e"
        onRead: function(data) {
          var fields = String(data).split("\u001f")
          var result = fields.length >= 2 ? IpcRegistry.call(fields[0], fields[1], fields.slice(2)) : { ran: false }
          connection.write(result.ran ? "OK\u001f" + result.output + "\u001e" : "SKIP\u001e")
          connection.flush()
          connection.connected = false
        }
      }
    }
  }

  // --------------------------------------------------- image selector IPC

  function imagePickerItem() {
    var loader = panelLoaders["karchy.image-picker"]
    return loader && loader.item ? loader.item : null
  }

  ShellIpc {
    target: "image-selector"

    function open(imageDirs: string,
                  imageRowsB64: string,
                  selectedImage: string,
                  selectionFile: string,
                  doneFile: string,
                  showLabels: string,
                  filterable: string): string {
      var payload = JSON.stringify({
        imageDirs: imageDirs,
        imageRows: Util.decodeBase64(imageRowsB64),
        selectedImage: selectedImage,
        selectionFile: selectionFile,
        doneFile: doneFile,
        showLabels: showLabels,
        filterable: filterable
      })
      return shell.summon("karchy.image-picker", payload) ? "ok" : "unknown"
    }

    function preload(imageRowsB64: string,
                     selectedImage: string,
                     showLabels: string,
                     filterable: string): string {
      var picker = shell.imagePickerItem()
      if (picker && typeof picker.preloadRows === "function") {
        picker.preloadRows(Util.decodeBase64(imageRowsB64), selectedImage,
                           showLabels, filterable)
      }
      return "ok"
    }

    function cancel(doneFile: string): string {
      var picker = shell.imagePickerItem()
      if (picker && typeof picker.closeSelector === "function") {
        picker.closeSelector(doneFile || "")
      } else {
        shell.hide("karchy.image-picker")
      }
      return "ok"
    }

    function ping(): string {
      return "ok"
    }

  }

  // ---------------------------------------------------------- shell IPC

  ShellIpc {
    target: "shell"

    function prepareThemeIntro(fromPath: string, token: string, colorsB64: string, shellB64: string): void {
      shell.bootIntro.prepareTheme(fromPath, token, colorsB64, shellB64)
    }

    function finishThemeIntro(token: string): void {
      shell.bootIntro.finishTheme(token)
    }

    function themeIntroStatus(token: string): string {
      return shell.bootIntro.themeStatus(token)
    }

    function themeIntroCoverStatus(token: string): string {
      return shell.bootIntro.themeCoverStatus(token)
    }

    function ping(): string {
      return "ok"
    }

    function applyTheme(colorsB64: string, shellB64: string): string {
      if (shell.bootIntro) shell.bootIntro.cancelTheme()
      var background = shell.serviceFor("karchy.background")
      if (background && typeof background.setPendingTheme === "function" && typeof background.applyPendingTheme === "function") {
        background.setPendingTheme(colorsB64, shellB64)
        background.applyPendingTheme()
        return "ok"
      }
      var colorsRaw = ""
      var shellRaw = ""
      try { colorsRaw = Qt.atob(String(colorsB64 || "")) } catch (e) { colorsRaw = "" }
      try { shellRaw = Qt.atob(String(shellB64 || "")) } catch (e2) { shellRaw = "" }
      Commons.Color.loadColors(colorsRaw)
      Commons.Color.loadShell(shellRaw)
      Style.scheduleRefresh()
      return "ok"
    }

    function rescanPlugins(): void {
      shell.reloadPlugins()
    }

    function reloadConfig(): string {
      userConfigFile.reload()
      return "ok"
    }

    // Named for the two-state toggle it once was; it now cycles the bar
    // background from clear to glassy to opaque and around.
    function toggleBarTransparency(): string {
      if (shell.bar && typeof shell.bar.cycleBackground === "function") {
        shell.bar.cycleBackground()
        return "ok"
      }
      return "no-bar"
    }

    function setPluginEnabled(id: string, enabled: string): string {
      if (shell.pluginRegistry.setEnabled(id, enabled === "true")) return "ok"
      return shell.pluginRegistry.lastEnableError || "unknown"
    }

    function enablePlugin(id: string, placementJson: string): string {
      try {
        var placement = JSON.parse(placementJson || "{}")
        if (shell.pluginRegistry.setEnabled(id, true, placement)) return "ok"
        return shell.pluginRegistry.lastEnableError || "unknown"
      } catch (e) {
        return "invalid placement: " + e
      }
    }

    // Enable, but only where the widget is not on the bar already, so a caller
    // that cannot know whether it ran before leaves a placed widget alone.
    function putBarWidget(id: string, placementJson: string): string {
      try {
        var error = shell.pluginRegistry.putBarWidget(id, JSON.parse(placementJson || "{}"))
        return error ? error : "ok"
      } catch (e) {
        return "invalid placement: " + e
      }
    }

    function moveBarWidget(id: string, placementJson: string): string {
      try {
        var error = shell.pluginRegistry.moveBarWidget(id, JSON.parse(placementJson || "{}"))
        return error ? error : "ok"
      } catch (e) {
        return "invalid placement: " + e
      }
    }

    function setBarWidget(id: string, key: string, valueJson: string, selectorJson: string): string {
      try {
        var value = JSON.parse(valueJson)
        var selector = JSON.parse(selectorJson || "{}")
        var error = shell.pluginRegistry.setBarWidget(id, key, value, selector)
        return error ? error : "ok"
      } catch (e) {
        return "invalid widget setting: " + e
      }
    }

    function listPlugins(): string {
      var out = []
      var plugins = shell.pluginRegistry.installedPlugins
      for (var id in plugins) {
        var kinds = plugins[id].kinds || []
        var isBar = Array.isArray(kinds) && kinds.indexOf("bar") !== -1
        var isBarWidget = Array.isArray(kinds) && kinds.indexOf("bar-widget") !== -1
        out.push({
          id: id,
          name: plugins[id].name,
          kinds: kinds,
          // What `karchy plugin enable/disable` toggles: for a widget that is
          // its place in the bar, not whether its component is loadable.
          enabled: isBarWidget ? shell.pluginRegistry.inBar(id) : shell.pluginRegistry.isEnabled(id),
          // The bar itself has no off. Said here so that a caller offering
          // the verbs does not have to read kinds and work it out again.
          canDisable: !isBar
        })
      }
      // Consumers should not each invent their own presentation order.
      out.sort(function(left, right) {
        var leftName = String(left.name || left.id)
        var rightName = String(right.name || right.id)
        if (leftName < rightName) return -1
        if (leftName > rightName) return 1
        return String(left.id).localeCompare(String(right.id))
      })
      return JSON.stringify(out)
    }

    // Returns the effective shell.json content as JSON. Useful for debugging
    // and for CLI tools that want to inspect the merged state without
    // re-implementing the load logic.
    function listShellConfig(): string {
      return JSON.stringify(shell.shellConfig || {})
    }

    function debugBarGeometry(): string {
      return JSON.stringify(shell.bar && shell.bar.debugBarGeometry ? shell.bar.debugBarGeometry() : [])
    }

    function summon(id: string, payloadJson: string): string {
      return shell.summon(id, payloadJson) ? "ok" : "unknown"
    }

    // The windows open now (Settings, Updates, Quick install…), each with
    // what opens it at the same place (a plugin's reopenPayload(), else
    // "{}"): karchy-restart-shell opens them again after a restart. A
    // reopenPayload() of null leaves the window out: there is nothing to
    // bring back (Files open only as another app's Open dialog, whose app
    // was told it was canceled).
    function openWindows(): string {
      var out = []
      for (var id in shell.panelLoaders) {
        var item = shell.panelLoaders[id] ? shell.panelLoaders[id].item : null
        if (!item || !item.windowTitle || !shell.isPluginOpen(id)) continue
        var payload = "{}"
        if (typeof item.reopenPayload === "function") {
          var reopen = {}
          try { reopen = item.reopenPayload() } catch (e) { reopen = {} }
          if (reopen === null) continue
          payload = JSON.stringify(reopen || {})
        }
        out.push({ id: id, payload: payload })
      }
      return JSON.stringify(out)
    }

    function hide(id: string): void {
      shell.hide(id)
    }

    function toggle(id: string, payloadJson: string): void {
      shell.toggle(id, payloadJson)
    }

    // A bar section's panels answer to their position as well as their id, so a
    // hotkey can mean "the third panel in the right section" and keep meaning
    // it after the bar is rearranged. Returns the id it acted on, or "unknown"
    // when the section holds no panel at that position.
    function togglePanelAt(section: string, index: string): string {
      var id = shell.bar && typeof shell.bar.panelWidgetIdAt === "function"
        ? shell.bar.panelWidgetIdAt(section, index)
        : ""
      if (!id) return "unknown"
      shell.toggle(id, "{}")
      return id
    }

    function call(id: string, method: string, arg: string): string {
      return shell.callIfLoaded(id, method, arg)
    }
  }
}
