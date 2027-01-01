#pragma once

#include "keyedrows.h"
#include "snapshot.h"

#include <QSet>
#include <QtQml/qqmlregistration.h>

struct UnitRow {
  QString rowType, key, kind, name, icon, appId, unit, vmName, containerId;
  int count = 0;
  double cpu = -1, memory = -1, diskRead = -1, diskWrite = -1, netDown = -1, netUp = -1, gpu = -1;
  bool expanded = false, hasWindow = false, mine = false, frozen = false, stuck = false, isSelf = false, critical = false;
  int depth = 0;
  QList<int> pids;
  int mainPid = 0;
  bool operator==(const UnitRow &) const = default;
};

// Processes, as the window lists them: a row per systemd unit (an app, a
// VM, a container, a service), under a heading per kind, with a unit's
// processes under it when it is opened. Sorting, the filter and the narrow
// flat list are done here, on each reading, as row changes rather than a
// reset, so the table keeps its place and selection.
class UnitModel : public KeyedRows<UnitRow> {
  Q_OBJECT
  QML_ELEMENT
  QML_UNCREATABLE("The sampler's units")

  // "name", "cpu", "memory", "disk", "network", "gpu".
  Q_PROPERTY(QString sortKey READ sortKey WRITE setSortKey NOTIFY arrangeChanged)
  // Highest first; for "name", Z to A.
  Q_PROPERTY(bool descending READ descending WRITE setDescending NOTIFY arrangeChanged)
  // Words that must all be found in a unit's name, app id, unit, windows
  // or one of its processes' names.
  Q_PROPERTY(QString filter READ filter WRITE setFilter NOTIFY arrangeChanged)
  // No headings and no processes: every unit in one list (narrow window).
  Q_PROPERTY(bool flat READ flat WRITE setFlat NOTIFY arrangeChanged)
  // Headings per kind over the rows; off, one list sorted as a whole.
  Q_PROPERTY(bool grouped READ grouped WRITE setGrouped NOTIFY arrangeChanged)
  // Units with their processes under them; off, every process is a row of
  // its own (the kernel's threads stay one row).
  Q_PROPERTY(bool tree READ tree WRITE setTree NOTIFY arrangeChanged)
  // Whether containers are listed. The totals and top() count them either way.
  Q_PROPERTY(bool containers READ containers WRITE setContainers NOTIFY arrangeChanged)
  // Containers the filter finds that aren't listed because of `containers`.
  Q_PROPERTY(int hiddenMatches READ hiddenMatches NOTIFY hiddenMatchesChanged)
  // The order stays while the pointer is over the rows; figures still
  // change, new units go to their group's end, ended ones leave.
  Q_PROPERTY(bool holdOrder READ holdOrder WRITE setHoldOrder NOTIFY arrangeChanged)
  Q_PROPERTY(int count READ rowCount NOTIFY countChanged)

public:
  enum Role {
    RowTypeRole = Qt::UserRole + 1, KeyRole, KindRole, NameRole, IconRole, AppIdRole, UnitRole, VmNameRole,
    ContainerIdRole, CountRole, CpuRole, MemoryRole, DiskReadRole, DiskWriteRole, NetDownRole, NetUpRole, GpuRole,
    ExpandedRole, DepthRole, HasWindowRole, MineRole, FrozenRole, StuckRole, PidsRole, MainPidRole, IsSelfRole,
    CriticalRole
  };

  explicit UnitModel(QObject *parent = nullptr);

  QVariant data(const QModelIndex &index, int role) const override;
  QHash<int, QByteArray> roleNames() const override;

  QString sortKey() const { return m_sortKey; }
  void setSortKey(const QString &v);
  bool descending() const { return m_descending; }
  void setDescending(bool v);
  QString filter() const { return m_filter; }
  void setFilter(const QString &v);
  bool flat() const { return m_flat; }
  void setFlat(bool v);
  bool grouped() const { return m_grouped; }
  void setGrouped(bool v);
  bool tree() const { return m_tree; }
  void setTree(bool v);
  bool containers() const { return m_containers; }
  void setContainers(bool v);
  int hiddenMatches() const { return m_hiddenMatches; }
  bool holdOrder() const { return m_holdOrder; }
  void setHoldOrder(bool v);

  // Opens or closes a unit's processes.
  Q_INVOKABLE void toggle(const QString &key);
  // The row's roles as a map, {} when the key is gone.
  Q_INVOKABLE QVariantMap get(const QString &key) const;
  // A unit's key: by VM name for "vm", by container id (a prefix) for
  // "container", by unit name otherwise; "" when there is none.
  Q_INVOKABLE QString keyFor(const QString &kind, const QString &name) const;
  // The listed row that stands for `key`: its own, else a unit's main process
  // or a process's unit; "" when none is listed.
  Q_INVOKABLE QString rowFor(const QString &key) const;
  // The unit using the most "memory", "disk" or "cpu"; a process row, with
  // parentName, when one process uses more than any unit reads; {} when
  // nothing is known.
  Q_INVOKABLE QVariantMap top(const QString &column) const;

  void setSnapshot(const SnapshotPtr &snapshot);
  void applyMemory(const MemoryPatch &patch);

Q_SIGNALS:
  void arrangeChanged();
  void countChanged();
  void hiddenMatchesChanged();
  // The units whose processes are shown, for the sampler to read their
  // memory.
  void detailChanged(const QStringList &unitKeys);

private:
  // `keepHeld` false: sorted afresh though the order is held, for a change of
  // what is listed.
  void rebuild(bool keepHeld = true);
  double value(const UnitRow &r) const;
  UnitRow unitRow(const UnitData &u, bool expanded) const;
  UnitRow procRow(const UnitData &u, const ProcData &d) const;
  QVariantMap rowMap(const UnitRow &r) const;

  SnapshotPtr m_snapshot;
  MemoryPatch m_memory;
  QString m_sortKey = QStringLiteral("cpu");
  bool m_descending = true;
  QString m_filter;
  bool m_flat = false, m_holdOrder = false, m_grouped = true, m_tree = true, m_containers = true;
  int m_hiddenMatches = 0;
  QSet<QString> m_expanded;
  QStringList m_detail;
  int m_self = 0;
};
