#include "unitmodel.h"

#include <QRegularExpression>
#include <algorithm>
#include <unistd.h>

UnitModel::UnitModel(QObject *parent) : KeyedRows<UnitRow>(parent), m_self(getpid()) {}

QHash<int, QByteArray> UnitModel::roleNames() const {
  return {{RowTypeRole, "rowType"},   {KeyRole, "key"},
          {KindRole, "kind"},         {NameRole, "name"},
          {IconRole, "icon"},         {AppIdRole, "appId"},
          {UnitRole, "unit"},         {VmNameRole, "vmName"},
          {ContainerIdRole, "containerId"}, {CountRole, "count"},
          {CpuRole, "cpu"},           {MemoryRole, "memory"},
          {DiskReadRole, "diskRead"}, {DiskWriteRole, "diskWrite"},
          {NetDownRole, "netDown"},   {NetUpRole, "netUp"},
          {GpuRole, "gpu"},           {ExpandedRole, "expanded"},
          {DepthRole, "depth"},       {HasWindowRole, "hasWindow"},
          {MineRole, "mine"},         {FrozenRole, "frozen"},
          {StuckRole, "stuck"},       {PidsRole, "pids"},
          {MainPidRole, "mainPid"},   {IsSelfRole, "isSelf"},
          {CriticalRole, "critical"}};
}

QVariant UnitModel::data(const QModelIndex &index, int role) const {
  if (!index.isValid() || index.row() >= m_rows.size()) return {};
  const UnitRow &r = m_rows[index.row()];
  switch (role) {
  case RowTypeRole: return r.rowType;
  case KeyRole: return r.key;
  case KindRole: return r.kind;
  case NameRole: return r.name;
  case IconRole: return r.icon;
  case AppIdRole: return r.appId;
  case UnitRole: return r.unit;
  case VmNameRole: return r.vmName;
  case ContainerIdRole: return r.containerId;
  case CountRole: return r.count;
  case CpuRole: return r.cpu;
  case MemoryRole: return r.memory;
  case DiskReadRole: return r.diskRead;
  case DiskWriteRole: return r.diskWrite;
  case NetDownRole: return r.netDown;
  case NetUpRole: return r.netUp;
  case GpuRole: return r.gpu;
  case ExpandedRole: return r.expanded;
  case DepthRole: return r.depth;
  case HasWindowRole: return r.hasWindow;
  case MineRole: return r.mine;
  case FrozenRole: return r.frozen;
  case StuckRole: return r.stuck;
  case PidsRole: return QVariant::fromValue(QVariantList(r.pids.cbegin(), r.pids.cend()));
  case MainPidRole: return r.mainPid;
  case IsSelfRole: return r.isSelf;
  case CriticalRole: return r.critical;
  }
  return {};
}

QVariantMap UnitModel::rowMap(const UnitRow &r) const {
  QVariantMap m;
  const auto names = roleNames();
  m.insert(QStringLiteral("rowType"), r.rowType);
  m.insert(QStringLiteral("key"), r.key);
  m.insert(QStringLiteral("kind"), r.kind);
  m.insert(QStringLiteral("name"), r.name);
  m.insert(QStringLiteral("icon"), r.icon);
  m.insert(QStringLiteral("appId"), r.appId);
  m.insert(QStringLiteral("unit"), r.unit);
  m.insert(QStringLiteral("vmName"), r.vmName);
  m.insert(QStringLiteral("containerId"), r.containerId);
  m.insert(QStringLiteral("count"), r.count);
  m.insert(QStringLiteral("cpu"), r.cpu);
  m.insert(QStringLiteral("memory"), r.memory);
  m.insert(QStringLiteral("diskRead"), r.diskRead);
  m.insert(QStringLiteral("diskWrite"), r.diskWrite);
  m.insert(QStringLiteral("netDown"), r.netDown);
  m.insert(QStringLiteral("netUp"), r.netUp);
  m.insert(QStringLiteral("gpu"), r.gpu);
  m.insert(QStringLiteral("expanded"), r.expanded);
  m.insert(QStringLiteral("depth"), r.depth);
  m.insert(QStringLiteral("hasWindow"), r.hasWindow);
  m.insert(QStringLiteral("mine"), r.mine);
  m.insert(QStringLiteral("frozen"), r.frozen);
  m.insert(QStringLiteral("stuck"), r.stuck);
  m.insert(QStringLiteral("pids"), QVariantList(r.pids.cbegin(), r.pids.cend()));
  m.insert(QStringLiteral("mainPid"), r.mainPid);
  m.insert(QStringLiteral("isSelf"), r.isSelf);
  m.insert(QStringLiteral("critical"), r.critical);
  Q_UNUSED(names);
  return m;
}

void UnitModel::setSortKey(const QString &v) {
  if (m_sortKey == v) return;
  m_sortKey = v;
  Q_EMIT arrangeChanged();
  rebuild();
}

void UnitModel::setDescending(bool v) {
  if (m_descending == v) return;
  m_descending = v;
  Q_EMIT arrangeChanged();
  rebuild();
}

void UnitModel::setFilter(const QString &v) {
  if (m_filter == v) return;
  m_filter = v;
  Q_EMIT arrangeChanged();
  rebuild();
}

void UnitModel::setFlat(bool v) {
  if (m_flat == v) return;
  m_flat = v;
  Q_EMIT arrangeChanged();
  rebuild();
}

void UnitModel::setGrouped(bool v) {
  if (m_grouped == v) return;
  m_grouped = v;
  Q_EMIT arrangeChanged();
  rebuild(false);
}

void UnitModel::setTree(bool v) {
  if (m_tree == v) return;
  m_tree = v;
  Q_EMIT arrangeChanged();
  rebuild(false);
}

void UnitModel::setContainers(bool v) {
  if (m_containers == v) return;
  m_containers = v;
  Q_EMIT arrangeChanged();
  rebuild(false);
}

void UnitModel::setHoldOrder(bool v) {
  if (m_holdOrder == v) return;
  m_holdOrder = v;
  Q_EMIT arrangeChanged();
  // Letting go of the order sorts again at once.
  if (!v) rebuild();
}

void UnitModel::toggle(const QString &key) {
  if (!m_expanded.remove(key)) m_expanded.insert(key);
  rebuild();
}

void UnitModel::setSnapshot(const SnapshotPtr &snapshot) {
  m_snapshot = snapshot;
  m_memory.clear();
  // Units that ended can't be open any more.
  QSet<QString> live;
  for (const UnitData &u : snapshot->units) live.insert(u.key);
  m_expanded.intersect(live);
  rebuild();
}

void UnitModel::applyMemory(const MemoryPatch &patch) {
  for (auto it = patch.cbegin(); it != patch.cend(); ++it) m_memory.insert(it.key(), it.value());
  rebuild();
}

double UnitModel::value(const UnitRow &r) const {
  const auto sum = [](double a, double b) { return a < 0 && b < 0 ? -1.0 : std::max(a, 0.0) + std::max(b, 0.0); };
  if (m_sortKey == QLatin1String("memory")) return r.memory;
  if (m_sortKey == QLatin1String("disk")) return sum(r.diskRead, r.diskWrite);
  if (m_sortKey == QLatin1String("network")) return sum(r.netDown, r.netUp);
  if (m_sortKey == QLatin1String("gpu")) return r.gpu;
  return r.cpu;
}

UnitRow UnitModel::unitRow(const UnitData &u, bool expanded) const {
  UnitRow r;
  r.rowType = QStringLiteral("unit");
  r.key = u.key;
  r.kind = kindName(u.kind);
  r.name = u.name;
  r.icon = u.icon;
  r.appId = u.appId;
  r.unit = u.unit;
  r.vmName = u.vmName;
  r.containerId = u.containerId;
  r.count = u.count;
  r.cpu = u.cpu;
  r.memory = double(u.memory);
  r.diskRead = u.diskRead;
  r.diskWrite = u.diskWrite;
  r.netDown = u.netDown;
  r.netUp = u.netUp;
  r.gpu = u.gpu;
  r.expanded = expanded;
  r.depth = 1;
  r.hasWindow = u.hasWindow;
  r.mine = u.mine;
  r.frozen = u.frozen;
  r.stuck = u.stuck;
  r.pids = u.pids;
  r.mainPid = u.mainPid;
  r.isSelf = u.isSelf;
  r.critical = u.critical;
  return r;
}

UnitRow UnitModel::procRow(const UnitData &u, const ProcData &d) const {
  UnitRow r;
  r.rowType = QStringLiteral("process");
  r.key = QStringLiteral("pid:%1").arg(d.pid);
  r.kind = kindName(u.kind);
  r.name = d.name;
  r.appId = u.appId;
  r.unit = u.unit;
  r.vmName = u.vmName;
  r.containerId = u.containerId;
  r.count = 1;
  r.cpu = d.cpu;
  r.memory = d.memory >= 0 ? double(d.memory) : double(m_memory.value(d.pid, -1));
  r.diskRead = d.diskRead;
  r.diskWrite = d.diskWrite;
  r.netDown = d.netDown;
  r.netUp = d.netUp;
  r.gpu = d.gpu;
  r.depth = 2;
  r.mine = d.mine;
  r.frozen = u.frozen;
  r.stuck = d.stuck;
  r.pids = {d.pid};
  r.mainPid = d.pid;
  r.isSelf = d.pid == m_self;
  // Ending a critical unit's main process ends the unit.
  r.critical = u.critical && (d.pid == u.mainPid || r.isSelf);
  return r;
}

void UnitModel::rebuild(bool keepHeld) {
  if (!m_snapshot) return;
  static const QRegularExpression space(QStringLiteral("\\s+"));
  const QStringList words = m_filter.toLower().split(space, Qt::SkipEmptyParts);

  // Where each row stands now, for holding the order.
  const bool hold = m_holdOrder && keepHeld;
  QHash<QString, int> held;
  if (hold)
    for (int i = 0; i < m_rows.size(); i++) held.insert(m_rows[i].key, i);

  const bool byName = m_sortKey == QLatin1String("name");
  const auto before = [&](const UnitRow &a, const UnitRow &b) {
    if (hold) {
      const int ha = held.value(a.key, INT_MAX), hb = held.value(b.key, INT_MAX);
      if (ha != hb) return ha < hb;
    }
    if (!byName) {
      const double va = value(a), vb = value(b);
      if (va != vb) return m_descending ? va > vb : va < vb;
    }
    const int c = a.name.compare(b.name, Qt::CaseInsensitive);
    if (c != 0) return byName && m_descending ? c > 0 : c < 0;
    return a.key < b.key;
  };

  struct Shown {
    UnitRow row;
    QVector<UnitRow> procs;
  };
  QVector<Shown> kinds[5];
  // The units behind each heading, whose figures it adds up.
  QVector<UnitRow> sums[5];
  QStringList detail;
  const bool grouped = m_grouped && !m_flat, tree = m_tree || m_flat;
  int hiddenMatches = 0;
  for (const UnitData &u : m_snapshot->units) {
    QVector<const ProcData *> forced;
    if (!words.isEmpty()) {
      bool all = true;
      QStringList viaProcs;
      for (const QString &w : words) {
        if (u.search.contains(w)) continue;
        bool found = false;
        for (const ProcData &d : u.procs)
          if (d.name.contains(w, Qt::CaseInsensitive)) found = true;
        if (!found) {
          all = false;
          break;
        }
        viaProcs << w;
      }
      if (!all) continue;
      // Matched only through some processes: those are shown open.
      if (!viaProcs.isEmpty())
        for (const ProcData &d : u.procs)
          for (const QString &w : std::as_const(viaProcs))
            if (d.name.contains(w, Qt::CaseInsensitive)) {
              forced << &d;
              break;
            }
    }
    if (u.kind == Kind::Container && !m_containers) {
      hiddenMatches++;
      continue;
    }
    if (!tree && !u.procs.isEmpty() && u.key != QLatin1String("kernel")) {
      detail << u.key;
      sums[int(u.kind)] << unitRow(u, false);
      const auto add = [&](const ProcData &d) {
        UnitRow r = procRow(u, d);
        r.depth = 1;
        r.icon = u.icon;
        kinds[int(u.kind)] << Shown{r, {}};
      };
      if (forced.isEmpty())
        for (const ProcData &d : u.procs) add(d);
      else
        for (const ProcData *d : std::as_const(forced)) add(*d);
      continue;
    }
    const bool open = tree && !m_flat && (m_expanded.contains(u.key) || !forced.isEmpty());
    Shown s{unitRow(u, open), {}};
    if (open) {
      detail << u.key;
      if (forced.isEmpty())
        for (const ProcData &d : u.procs) s.procs << procRow(u, d);
      else
        for (const ProcData *d : std::as_const(forced)) s.procs << procRow(u, *d);
      std::sort(s.procs.begin(), s.procs.end(), before);
    }
    sums[int(u.kind)] << s.row;
    kinds[int(u.kind)] << s;
  }

  QVector<UnitRow> next;
  if (!grouped) {
    QVector<Shown> all;
    for (const auto &list : kinds) all << list;
    std::sort(all.begin(), all.end(), [&](const Shown &a, const Shown &b) { return before(a.row, b.row); });
    for (const Shown &s : std::as_const(all)) {
      next << s.row;
      next << s.procs;
    }
  } else {
    for (int k = 0; k < 5; k++) {
      QVector<Shown> &list = kinds[k];
      if (list.isEmpty()) continue;
      std::sort(list.begin(), list.end(), [&](const Shown &a, const Shown &b) { return before(a.row, b.row); });
      UnitRow g;
      g.rowType = QStringLiteral("group");
      g.kind = kindName(Kind(k));
      g.key = QStringLiteral("group:") + g.kind;
      g.expanded = true;
      g.count = int(list.size());
      const auto add = [](double &sum, double v) {
        if (v >= 0) sum = std::max(sum, 0.0) + v;
      };
      for (const UnitRow &u : std::as_const(sums[k])) {
        add(g.cpu, u.cpu);
        add(g.memory, u.memory);
        add(g.diskRead, u.diskRead);
        add(g.diskWrite, u.diskWrite);
        add(g.netDown, u.netDown);
        add(g.netUp, u.netUp);
        add(g.gpu, u.gpu);
      }
      g.cpu = g.cpu >= 0 ? std::min(100.0, g.cpu) : -1;
      g.gpu = g.gpu >= 0 ? std::min(100.0, g.gpu) : -1;
      next << g;
      for (const Shown &s : std::as_const(list)) {
        next << s.row;
        next << s.procs;
      }
    }
  }

  const int before_ = int(m_rows.size());
  apply(next);
  if (m_rows.size() != before_) Q_EMIT countChanged();
  if (hiddenMatches != m_hiddenMatches) {
    m_hiddenMatches = hiddenMatches;
    Q_EMIT hiddenMatchesChanged();
  }
  if (detail != m_detail) {
    m_detail = detail;
    Q_EMIT detailChanged(detail);
  }
}

QVariantMap UnitModel::get(const QString &key) const {
  for (const UnitRow &r : m_rows)
    if (r.key == key) return rowMap(r);
  if (!m_snapshot) return {};
  // A unit hidden by the filter, or a process of a closed unit.
  const bool pid = key.startsWith(QLatin1String("pid:"));
  const int wanted = pid ? key.mid(4).toInt() : 0;
  for (const UnitData &u : m_snapshot->units) {
    if (!pid && u.key == key) return rowMap(unitRow(u, m_expanded.contains(key)));
    if (pid)
      for (const ProcData &d : u.procs)
        if (d.pid == wanted) return rowMap(procRow(u, d));
  }
  return {};
}

QString UnitModel::keyFor(const QString &kind, const QString &name) const {
  if (!m_snapshot || name.isEmpty()) return {};
  for (const UnitData &u : m_snapshot->units) {
    if (kind == QLatin1String("vm")) {
      if (u.kind == Kind::Vm && u.vmName == name) return u.key;
    } else if (kind == QLatin1String("container")) {
      // The unit's name carries the full id; the row shows 12 characters.
      if (u.kind == Kind::Container && u.unit.mid(u.unit.indexOf(u'-') + 1).startsWith(name)) return u.key;
    } else if (u.unit == name) {
      return u.key;
    }
  }
  return {};
}

QString UnitModel::rowFor(const QString &key) const {
  const auto listed = [&](const QString &k) {
    return std::any_of(m_rows.cbegin(), m_rows.cend(), [&](const UnitRow &r) { return r.key == k; });
  };
  if (key.isEmpty() || listed(key)) return key;
  if (!m_snapshot) return {};
  const bool pid = key.startsWith(QLatin1String("pid:"));
  const int wanted = pid ? key.mid(4).toInt() : 0;
  for (const UnitData &u : m_snapshot->units) {
    const QString other = pid ? (u.pids.contains(wanted) ? u.key : QString())
                              : (u.key == key ? QStringLiteral("pid:%1").arg(u.mainPid) : QString());
    if (!other.isEmpty()) return listed(other) ? other : QString();
  }
  return {};
}

QVariantMap UnitModel::top(const QString &column) const {
  if (!m_snapshot) return {};
  const auto of = [&](double cpu, double memory, double read, double write) {
    if (column == QLatin1String("memory")) return memory;
    if (column == QLatin1String("disk")) return read < 0 && write < 0 ? -1.0 : std::max(read, 0.0) + std::max(write, 0.0);
    return cpu;
  };
  const UnitData *best = nullptr;
  double most = -1;
  for (const UnitData &u : m_snapshot->units) {
    const double v = of(u.cpu, double(u.memory), u.diskRead, u.diskWrite);
    if (v > most) {
      most = v;
      best = &u;
    }
  }
  // A process can read above its unit (memory: its resident pages against
  // the unit's charge); then it is the one to name.
  const UnitData *parent = nullptr;
  const ProcData *proc = nullptr;
  for (const UnitData &u : m_snapshot->units) {
    // Readings of a process and its unit are moments apart; a process
    // counts only when it is clearly above its own unit.
    const double unitValue = of(u.cpu, double(u.memory), u.diskRead, u.diskWrite);
    for (const ProcData &d : u.procs) {
      const qint64 mem = d.memory >= 0 ? d.memory : m_memory.value(d.pid, -1);
      const double v = of(d.cpu, double(mem), d.diskRead, d.diskWrite);
      if (v > most && v > unitValue * 1.1) {
        most = v;
        proc = &d;
        parent = &u;
      }
    }
  }
  if (proc) {
    QVariantMap m = rowMap(procRow(*parent, *proc));
    m.insert(QStringLiteral("parentName"), parent->name);
    return m;
  }
  if (!best || most < 0) return {};
  return rowMap(unitRow(*best, m_expanded.contains(best->key)));
}
